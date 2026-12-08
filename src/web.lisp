;;;; web.lisp - Hunchentoot server: HTML pages and the JSON API

(in-package #:org-capture-web)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (setf (cl-who:html-mode) :html5))

(defparameter +category-labels+
  '(("gtd" . "GTD") ("general" . "General")))

(defun category-label (category)
  (or (cdr (assoc category +category-labels+ :test #'string=)) category))

;;; --- Form fields ---

(defun form-fields (template)
  "Read TEMPLATE's fields from the current POST request as an alist."
  (loop for def in (getf template :fields)
        for name = (getf def :name)
        for raw = (hunchentoot:post-parameter name)
        collect (cons name (if (equal (getf def :type) "checkbox")
                               (truthy raw)
                               (or raw "")))))

(defun missing-required (template fields)
  (loop for def in (getf template :fields)
        when (and (getf def :required)
                  (not (truthy (field-value fields (getf def :name)))))
          collect (getf def :label)))

(defun submission-body (fields)
  (or (some (lambda (name)
              (let ((v (field-value fields name))) (and (stringp v) (plusp (length v)) v)))
            '("body" "description" "notes" "content"))
      ""))

(defun fields->json (fields)
  (let ((table (make-hash-table :test #'equal)))
    (loop for (name . value) in fields
          do (setf (gethash name table)
                   (cond ((eq value t) 'yason:true)
                         ((null value) 'yason:false)
                         (t value))))
    (to-json table)))

;;; --- Org file ---

(defvar *org-file* nil
  "When set, each saved submission's org text is appended to this file.")

(defvar *org-file-lock* (bt:make-lock "org-capture-file"))

(defun org-file-path (file)
  "FILE as a pathname; a leading ~/ means the home directory."
  (if (uiop:string-prefix-p "~/" file)
      (merge-pathnames (uiop:parse-native-namestring (subseq file 2))
                       (user-homedir-pathname))
      (uiop:parse-native-namestring file)))

(defun ends-with-newline-p (path)
  (with-open-file (in path :element-type '(unsigned-byte 8) :if-does-not-exist nil)
    (or (null in)
        (zerop (file-length in))
        (progn (file-position in (1- (file-length in)))
               (= (read-byte in) 10)))))

(defun append-to-org-file (org-text &optional (file *org-file*))
  "Append ORG-TEXT to FILE, creating it if needed, and return its path.
Does nothing when FILE or ORG-TEXT is empty."
  (when (and (truthy file) (truthy org-text))
    (let ((path (org-file-path file)))
      (bt:with-lock-held (*org-file-lock*)
        (ensure-directories-exist path)
        (let ((newline-first (not (ends-with-newline-p path))))
          (with-open-file (out path :direction :output :if-exists :append
                                    :if-does-not-exist :create :external-format :utf-8)
            (when newline-first (terpri out))
            (write-string org-text out)
            (unless (char= (char org-text (1- (length org-text))) #\Newline)
              (terpri out)))))
      path)))

(defun file-org-text (org-text)
  "Append ORG-TEXT to *ORG-FILE*, logging rather than failing on errors so
the submission is still saved."
  (handler-case (append-to-org-file org-text)
    (error (e)
      (format *error-output* "~&Could not append to ~a: ~a~%" *org-file* e)
      nil)))

(defun store-submission (template fields)
  (let ((org-text (render-org template fields)))
    (prog1 (save-submission :template-type (getf template :key)
                            :title (let ((title (field-value fields "title")))
                                     (if (truthy title) title (getf template :label)))
                            :properties (fields->json fields)
                            :body (submission-body fields)
                            :org-text org-text)
      (file-org-text org-text))))

(defun popup-p ()
  (truthy (hunchentoot:parameter "popup")))

(defun first-empty-field (template fields test)
  (loop for def in (getf template :fields)
        for cell = (assoc (getf def :name) fields :test #'string=)
        when (and (funcall test def) (not (truthy (cdr cell))))
          return cell))

(defun query-fields (template)
  "Prefill TEMPLATE's fields from the GET query. Parameters named after a
field fill it directly; the generic title, url and selection parameters
(sent by the browser extension) go to the title or subject field, the
first URL field and the first textarea. Without a URL field the link is
added to the textarea as an org link. draft=ID (from POST /api/page) or
fetch=1 (download url) puts the page converted to org into the content
field."
  (let ((fields (loop for def in (getf template :fields)
                      for name = (getf def :name)
                      for raw = (hunchentoot:get-parameter name)
                      collect (cons name (if (equal (getf def :type) "checkbox")
                                             (truthy raw)
                                             raw))))
        (draft (let ((id (hunchentoot:get-parameter "draft"))) (and id (find-draft id))))
        (title (hunchentoot:get-parameter "title"))
        (url (hunchentoot:get-parameter "url"))
        (selection (hunchentoot:get-parameter "selection"))
        (page-org nil))
    (when draft
      (setf title (or title (getf draft :title))
            url (or url (getf draft :url))
            page-org (getf draft :org)))
    (when (and (null page-org) (truthy (hunchentoot:get-parameter "fetch")) (truthy url))
      (handler-case
          (let ((html (fetch-page url)))
            (setf page-org (html->org html :url url)
                  title (or title (page-title (plump:parse html)))))
        (error (e)
          (setf page-org (format nil "# Could not fetch ~a: ~a" url e)))))
    (flet ((put (test value)
             (let ((cell (and (truthy value) (first-empty-field template fields test))))
               (when cell (setf (cdr cell) value)))))
      (unless (find title fields :key #'cdr :test #'equal)
        (put (lambda (def) (member (getf def :name) '("title" "subject") :test #'string=))
             title))
      (unless (or (not (truthy url))
                  (find url fields :key #'cdr :test #'equal)
                  (put (lambda (def) (equal (getf def :type) "url")) url))
        (setf selection (format nil "~@[~a~%~%~][[~a]~@[[~a]~]]"
                                (and (truthy selection) selection)
                                url (and (truthy title) title))))
      (unless (find selection fields :key #'cdr :test #'equal)
        (put (lambda (def) (equal (getf def :type) "textarea")) selection))
      (when page-org
        (or (put (lambda (def) (equal (getf def :name) "content")) page-org)
            (put (lambda (def) (equal (getf def :type) "textarea")) page-org))))
    fields))

(defun stylesheet-url ()
  "Link to style.css with its modification time, so browsers reload it
after it changes."
  (let ((file (asdf:system-relative-pathname "org-capture-web" "static/style.css")))
    (format nil "/style.css?v=~d" (or (ignore-errors (file-write-date file)) 0))))

;;; --- HTML ---

(defmacro page ((s &key title active template error popup) &body body)
  `(cl-who:with-html-output-to-string (,s nil :prologue t)
     (:html :lang "en"
      (:head (:meta :charset "utf-8")
             (:meta :name "viewport" :content "width=device-width, initial-scale=1.0")
             (:title (cl-who:esc (format nil "~@[~a - ~]Org Capture" ,title)))
             (:link :rel "stylesheet" :href (stylesheet-url)))
      (:body
       (:div :class "app"
        (unless ,popup
         (cl-who:htm
        (:aside :class "sidebar"
         (:div :class "sidebar-header"
          (:h1 "Org Capture")
          (:p :class "sidebar-subtitle" "Template Manager"))
         (:nav :class "nav"
          (:a :class (if (eq ,active :templates) "nav-item active" "nav-item")
              :href "/" "📋 Templates")
          (:a :class (if (eq ,active :submissions) "nav-item active" "nav-item")
              :href "/submissions" "📁 Submissions"))
         (let ((tpl ,template))
           (when tpl
             (cl-who:htm
              (:div :class "sidebar-info"
               (:p :class "info-label" "Current Template")
               (:p :class "info-value" (cl-who:esc (getf tpl :label))))))))))
        (:main :class "main"
         (let ((err ,error))
           (when err
             (cl-who:htm (:div :class "error-banner" (:span (cl-who:esc err))))))
         ,@body))
       (:script :src "/app.js")))))

(defun page-templates ()
  (let* ((templates (all-templates))
         (categories (sort (remove-duplicates (mapcar (lambda (tpl) (getf tpl :category)) templates)
                                              :test #'string=)
                           #'string<)))
    (page (s :title "Templates" :active :templates)
      (:div :class "content"
       (:h2 :class "content-title" "Capture Templates")
       (:div :class "template-grid"
        (dolist (category categories)
          (cl-who:htm
           (:div :class "template-category"
            (:h3 :class "category-title" (cl-who:esc (category-label category)))
            (:div :class "category-items"
             (dolist (tpl templates)
               (when (string= (getf tpl :category) category)
                 (cl-who:htm
                  (:a :class "template-card"
                      :href (format nil "/capture/~a" (hunchentoot:url-encode (getf tpl :key)))
                      (:div :class "template-card-title" (cl-who:esc (getf tpl :label)))
                      (:div :class "template-card-desc" (cl-who:esc (getf tpl :description)))
                      (:div :class "template-card-fields"
                            (cl-who:fmt "~d fields" (length (getf tpl :fields)))))))))))))))))

(defun field-html (s def value)
  (let ((name (getf def :name))
        (type (getf def :type))
        (text (if (stringp value) value "")))
    (cl-who:with-html-output (s)
      (:div :class "form-field"
       (:label :for name (cl-who:esc (getf def :label))
               (when (getf def :required)
                 (cl-who:htm (:span :class "required" " *"))))
       (cond
         ((string= type "textarea")
          (cl-who:htm (:textarea :id name :name name :class "form-input form-textarea"
                                 :rows 6 (cl-who:esc text))))
         ((string= type "select")
          (cl-who:htm
           (:select :id name :name name :class "form-input"
             (:option :value "" "— Select —")
             (dolist (option (getf def :options))
               (when (plusp (length option))
                 (cl-who:htm
                  (:option :value option :selected (equal option text)
                           (cl-who:esc option))))))))
         ((string= type "checkbox")
          (cl-who:htm (:input :type "checkbox" :id name :name name :class "form-checkbox"
                              :checked (and (truthy value) t))))
         (t
          (cl-who:htm (:input :type (if (member type '("url" "datetime-local") :test #'string=)
                                        type "text")
                              :id name :name name :class "form-input"
                              :value (cl-who:escape-string text)))))))))

(defun page-capture (template &key fields error)
  (let ((fields (or fields
                    (mapcar (lambda (def) (cons (getf def :name) nil))
                            (getf template :fields))))
        (key (getf template :key)))
    (page (s :title (getf template :label) :active :templates :template template :error error
             :popup (popup-p))
      (:form :class "content form-view" :id "capture-form" :method "post"
             :action (format nil "/capture/~a" (hunchentoot:url-encode key))
       (when (popup-p)
         (cl-who:htm (:input :type "hidden" :name "popup" :value "1")))
       (:div :class "form-header"
        (:h2 :class "content-title" (cl-who:esc (getf template :label)))
        (if (popup-p)
            (cl-who:htm (:button :class "btn btn-secondary" :type "button"
                                 :onclick +close-popup-js+ "Cancel"))
            (cl-who:htm (:a :class "btn btn-secondary" :href "/" "← Back"))))
       (:p :class "form-description" (cl-who:esc (getf template :description)))
       (:div :class "form-body"
        (:div :class "form-fields"
         (dolist (def (getf template :fields))
           (field-html s def (field-value fields (getf def :name)))))
        (:div :class "form-preview"
         (:h3 "Org Preview")
         (:pre :class "org-preview" :id "org-preview"
               (cl-who:esc (render-org template fields)))))
       (:div :class "form-footer"
        (when (popup-p)
          (cl-who:htm (:button :class "btn btn-secondary" :type "button"
                               :onclick +close-popup-js+ "Cancel")
                      " "))
        (:button :class "btn btn-secondary" :type "submit" :name "action" :value "preview"
                 "Preview")
        " "
        (:button :class "btn btn-primary" :type "submit" :name "action" :value "save"
                 "Save Submission"))))))

(defun page-submissions ()
  (let ((subs (list-submissions)))
    (page (s :title "Submissions" :active :submissions)
      (:div :class "content"
       (:h2 :class "content-title" "Submissions")
       (if (null subs)
           (cl-who:htm (:p :class "empty-state"
                           "No submissions yet. Create one from a template."))
           (cl-who:htm
            (:table :class "submission-table"
             (:thead (:tr (:th "ID") (:th "Template") (:th "Title") (:th "Created") (:th "")))
             (:tbody
              (dolist (sub subs)
                (let ((href (format nil "/submissions/~d" (getf sub :id))))
                  (cl-who:htm
                   (:tr (:td (:a :href href (cl-who:str (getf sub :id))))
                        (:td (cl-who:esc (getf sub :template-type)))
                        (:td (:a :href href (cl-who:esc (getf sub :title))))
                        (:td (cl-who:esc (getf sub :created-at)))
                        (:td (:form :method "post" :action (format nil "~a/delete" href)
                                    (:button :class "btn btn-small btn-danger" :type "submit"
                                             "Delete")))))))))))))))

(defun page-submission (sub)
  (let ((href (format nil "/submissions/~d" (getf sub :id))))
    (page (s :title (format nil "Submission #~d" (getf sub :id)) :active :submissions
             :popup (popup-p))
      (:div :class "content"
       (:div :class "form-header"
        (:h2 :class "content-title" (cl-who:fmt "Submission #~d" (getf sub :id)))
        (:a :class "btn btn-secondary" :href "/submissions" "← Back"))
       (:p :class "form-description"
           (cl-who:esc (format nil "~a · ~a · ~a" (getf sub :template-type)
                               (getf sub :title) (getf sub :created-at))))
       (:pre :class "org-preview" (cl-who:esc (getf sub :org-text)))
       (:div :class "form-footer"
        (when (popup-p)
          (cl-who:htm (:button :class "btn btn-primary" :type "button" :onclick +close-popup-js+
                               "Saved - Close")
                      " "))
        (:a :class "btn btn-secondary" :href (format nil "~a.org" href) "Download .org")
        " "
        (:form :method "post" :action (format nil "~a/delete" href) :style "display:inline"
               (:button :class "btn btn-danger" :type "submit" "Delete")))))))

;;; --- Client script (live preview) ---

(defparameter *app-js*
  (ps:ps
    (let ((form (ps:chain document (get-element-by-id "capture-form")))
          (preview (ps:chain document (get-element-by-id "org-preview")))
          (timer nil))
      (when (and form preview)
        (let ((refresh
                (lambda ()
                  ;; form.action would be the submit buttons named "action".
                  (ps:chain (fetch (+ (ps:chain form (get-attribute "action")) "/preview")
                                   (ps:create method "POST" body (ps:new (-form-data form))))
                            (then (lambda (response)
                                    (when (ps:@ response ok)
                                      (ps:chain response (text)
                                                (then (lambda (text)
                                                        (setf (ps:@ preview text-content)
                                                              text)))))))))))
          (ps:chain form (add-event-listener
                          "input" (lambda ()
                                    (clear-timeout timer)
                                    (setf timer (set-timeout refresh 250)))))
          (ps:chain form (add-event-listener "change" refresh)))))))

;;; --- JSON API ---

(defun template->json (tpl)
  (obj "key" (getf tpl :key) "label" (getf tpl :label)
       "category" (getf tpl :category) "description" (getf tpl :description)
       "fields" (map 'vector #'field-def->json (getf tpl :fields))
       "org_template" (getf tpl :org-template)))

(defun submission->json (sub)
  (let ((table (obj "id" (getf sub :id) "template_type" (getf sub :template-type)
                    "title" (getf sub :title) "created_at" (getf sub :created-at))))
    (when (getf sub :org-text)
      (setf (gethash "properties" table)
            (handler-case (yason:parse (getf sub :properties))
              (error () (getf sub :properties)))
            (gethash "body" table) (getf sub :body)
            (gethash "org_text" table) (getf sub :org-text)
            (gethash "updated_at" table) (getf sub :updated-at)))
    table))

(defun request-json ()
  (let ((raw (hunchentoot:raw-post-data :force-text t)))
    (if (plusp (length raw)) (yason:parse raw) (make-hash-table :test #'equal))))

(defun json-reply (data &optional (status 200))
  (setf (hunchentoot:return-code*) status
        (hunchentoot:content-type*) "application/json; charset=utf-8")
  (to-json data))

(defun text-reply (text &optional (type "text/plain"))
  (setf (hunchentoot:content-type*) (format nil "~a; charset=utf-8" type))
  text)

(defun json-fields (table)
  (when (hash-table-p table)
    (let ((alist '()))
      (maphash (lambda (k v)
                 (push (cons k (cond ((eq v t) t)
                                     ((null v) nil)
                                     ((stringp v) v)
                                     (t (princ-to-string v))))
                       alist))
               table)
      (nreverse alist))))

(defun not-found ()
  (setf (hunchentoot:return-code*) hunchentoot:+http-not-found+)
  (page (s :title "Not found")
    (:div :class "content" (:p :class "empty-state" "Not found."))))

(defparameter +close-popup-js+
  "window.close(); setTimeout(function () { location.href = \"/close\"; }, 150);"
  "Close a capture popup. Firefox won't let a page close a window the
extension opened, so it falls back to /close, which the extension closes.")

;;; --- Routing ---

(defun route (method path)
  "Handle METHOD and PATH, returning the response body or NIL."
  (macrolet ((on (m regex (&rest vars) &body body)
               `(when (eq method ,m)
                  (cl-ppcre:register-groups-bind ,vars (,regex path)
                    (return-from route (progn ,@body))))))
    (on :get "^/$" () (page-templates))
    (on :get "^/close$" ()
      (text-reply "<!doctype html><title>Closed</title><p>You can close this window.</p>"
                  "text/html"))
    (on :get "^/app\\.js$" () (text-reply *app-js* "text/javascript"))
    (on :get "^/capture/([^/]+)$" (key)
      (let ((tpl (find-template key)))
        (if tpl (page-capture tpl :fields (query-fields tpl)) (not-found))))
    (on :post "^/capture/([^/]+)/preview$" (key)
      (let ((tpl (find-template key)))
        (if tpl (text-reply (render-org tpl (form-fields tpl))) (not-found))))
    (on :post "^/capture/([^/]+)$" (key)
      (let ((tpl (find-template key)))
        (if (null tpl)
            (not-found)
            (let* ((fields (form-fields tpl))
                   (missing (and (equal (hunchentoot:post-parameter "action") "save")
                                 (missing-required tpl fields))))
              (cond (missing
                     (page-capture tpl :fields fields
                                       :error (format nil "Required: ~{~a~^, ~}" missing)))
                    ((equal (hunchentoot:post-parameter "action") "save")
                     (hunchentoot:redirect
                      (format nil "/submissions/~d~:[~;?popup=1~]"
                              (store-submission tpl fields) (popup-p))
                      :code hunchentoot:+http-see-other+))
                    (t (page-capture tpl :fields fields)))))))
    (on :get "^/submissions$" () (page-submissions))
    (on :get "^/submissions/(\\d+)\\.org$" ((#'parse-integer id))
      (let ((sub (get-submission id)))
        (cond ((null sub) (not-found))
              (t (setf (hunchentoot:header-out :content-disposition)
                       (format nil "inline; filename=\"submission-~d.org\"" id))
                 (text-reply (getf sub :org-text))))))
    (on :get "^/submissions/(\\d+)$" ((#'parse-integer id))
      (let ((sub (get-submission id)))
        (if sub (page-submission sub) (not-found))))
    (on :post "^/submissions/(\\d+)/delete$" ((#'parse-integer id))
      (delete-submission id)
      (hunchentoot:redirect "/submissions" :code hunchentoot:+http-see-other+))
    ;; JSON API, compatible with the original Node backend
    (on :get "^/api/templates$" ()
      (json-reply (map 'vector #'template->json (all-templates))))
    (on :get "^/api/templates/([^/]+)$" (key)
      (let ((tpl (find-template key)))
        (if tpl
            (json-reply (template->json tpl))
            (json-reply (obj "error" "Template not found") 404))))
    (on :get "^/api/submissions$" ()
      (json-reply (map 'vector #'submission->json (list-submissions))))
    (on :get "^/api/submissions/(\\d+)$" ((#'parse-integer id))
      (let ((sub (get-submission id)))
        (if sub
            (json-reply (submission->json sub))
            (json-reply (obj "error" "Submission not found") 404))))
    (on :post "^/api/submissions$" ()
      (let* ((in (request-json))
             (template-type (gethash "template_type" in)))
        (if (not (stringp template-type))
            (json-reply (obj "error" "template_type required") 400)
            (json-reply
             (obj "id" (prog1 (save-submission
                               :template-type template-type
                               :title (gethash "title" in)
                               :properties (to-json (or (gethash "properties" in)
                                                        (make-hash-table)))
                               :body (gethash "body" in)
                               :org-text (gethash "org_text" in))
                         (let ((org-text (gethash "org_text" in)))
                           (when (stringp org-text) (file-org-text org-text)))))))))
    (on :delete "^/api/submissions/(\\d+)$" ((#'parse-integer id))
      (delete-submission id)
      (json-reply (obj "ok" 'yason:true)))
    (on :post "^/api/page$" ()
      (let* ((in (request-json))
             (html (gethash "html" in)))
        (if (not (stringp html))
            (json-reply (obj "error" "html required") 400)
            (let ((id (store-page-draft :url (gethash "url" in)
                                        :title (gethash "title" in)
                                        :html html)))
              (json-reply (obj "draft" id
                               "capture_url" (format nil "/capture/~a?draft=~a"
                                                     (gethash "template" in "web-page") id)))))))
    (on :post "^/api/render-org$" ()
      (let* ((in (request-json))
             (tpl (find-template (gethash "template_key" in ""))))
        (if tpl
            (json-reply (obj "org_text" (render-org tpl (json-fields (gethash "fields" in)))))
            (json-reply (obj "error" "Template not found") 404))))
    nil))

(defclass app-acceptor (hunchentoot:easy-acceptor) ())

(defmethod hunchentoot:acceptor-dispatch-request ((acceptor app-acceptor) request)
  (or (route (hunchentoot:request-method request) (hunchentoot:script-name request))
      (call-next-method)))

;;; --- Server ---

(defvar *acceptor* nil)

(defun start (&key (port 3001) (address "127.0.0.1") (db "org-capture.db") org-file)
  "Open DB and serve on ADDRESS:PORT. Use :address nil for all interfaces.
With ORG-FILE, each saved submission is also appended to that org file."
  (stop)
  (open-db db)
  (setf *org-file* (and (truthy org-file) org-file))
  (setf *acceptor*
        (make-instance 'app-acceptor
                       :port port :address address
                       :document-root (asdf:system-relative-pathname "org-capture-web" "static/")
                       :access-log-destination nil))
  (hunchentoot:start *acceptor*)
  (format t "~&org-capture-web running on http://~a:~d/~%" (or address "0.0.0.0") port)
  (when *org-file*
    (format t "~&Appending captures to ~a~%" (org-file-path *org-file*)))
  *acceptor*)

(defun stop ()
  (when *acceptor*
    (hunchentoot:stop *acceptor*)
    (setf *acceptor* nil))
  (close-db))

(defun main ()
  "Start from the command line. Reads PORT, ADDRESS, DB and ORG_FILE from the
environment."
  (let ((port (uiop:getenv "PORT"))
        (address (uiop:getenv "ADDRESS"))
        (db (uiop:getenv "DB"))
        (org-file (uiop:getenv "ORG_FILE")))
    (start :port (if port (parse-integer port) 3001)
           :address (cond ((null address) "127.0.0.1")
                          ((string= address "") nil)
                          (t address))
           :db (or db "org-capture.db")
           :org-file org-file)
    (handler-case (loop (sleep 3600))
      (sb-sys:interactive-interrupt () (stop) (uiop:quit 0)))))
