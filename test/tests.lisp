;;;; test/tests.lisp

(defpackage #:org-capture-web-tests
  (:use #:cl #:fiveam)
  (:export #:run-tests))

(in-package #:org-capture-web-tests)

(def-suite org-capture-web)
(in-suite org-capture-web)

(defun run-tests () (run! 'org-capture-web))

(defun builtin (key)
  (find key org-capture-web:*builtin-templates*
        :key (lambda (tpl) (getf tpl :key)) :test #'string=))

(defun render (key &rest fields)
  (org-capture-web:render-org
   (builtin key) (loop for (k v) on fields by #'cddr collect (cons k v))))

(test all-templates-render-empty
  (dolist (tpl org-capture-web:*builtin-templates*)
    (is (stringp (org-capture-web:render-org tpl '())))))

(test inbox
  (let ((org (render "inbox" "title" "Buy milk")))
    (is (search "* TODO Buy milk" org))
    (is (cl-ppcre:scan ":CAPTURED: \\[\\d{4}-\\d\\d-\\d\\d \\w{3} \\d\\d:\\d\\d\\]" org))))

(test empty-values-are-dropped
  (let ((org (render "project-task" "title" "Ship it" "project" "")))
    (is (search "* TODO Ship it" org))
    (is (null (search "[#" org)))
    (is (null (search ":PROJECT:" org)))
    (is (null (search "DEADLINE" org)))))

(test datetime-and-repeater
  (let ((org (render "project-task" "title" "Pay rent" "project" "home"
                     "priority" "A" "deadline" "2026-12-10T09:00"
                     "is_recurring" t "recur_interval" "1" "recur_unit" "months")))
    (is (search "* TODO [#A] Pay rent :project:home:" org))
    (is (search "DEADLINE: <2026-12-10 Thu 09:00 +1m>" org))
    (is (search ":PROJECT: home" org))))

(test not-recurring-drops-repeater
  (let ((org (render "project-task" "title" "Once" "project" "p"
                     "deadline" "2026-12-10" "recur_interval" "2")))
    (is (search "DEADLINE: <2026-12-10 Thu>" org))))

(defvar *port* 43117)

(defun url (path) (format nil "http://127.0.0.1:~d~a" *port* path))

(test http-round-trip
  (let ((db (uiop:tmpize-pathname (uiop:merge-pathnames* "ocw-test.db" (uiop:temporary-directory)))))
    (unwind-protect
         (progn
           (org-capture-web:start :port *port* :db db)
           (is (search "Capture Templates" (drakma:http-request (url "/"))))
           (is (eql 0 (search "<!DOCTYPE html>" (drakma:http-request (url "/")))))
           (is (search "org-preview" (drakma:http-request (url "/capture/inbox"))))
           (is (search "getAttribute('action')" (drakma:http-request (url "/app.js"))))
           (is (search "* TODO Hello"
                       (drakma:http-request (url "/capture/inbox/preview") :method :post
                                            :parameters '(("title" . "Hello")))))
           ;; Required field missing
           (is (search "Required: Title"
                       (drakma:http-request (url "/capture/inbox") :method :post
                                            :parameters '(("action" . "save")))))
           (multiple-value-bind (body status)
               (drakma:http-request (url "/capture/inbox") :method :post
                                    :parameters '(("action" . "save") ("title" . "Saved one")))
             (is (= 200 status))
             (is (search "* TODO Saved one" body)))
           (is (= 1 (length (org-capture-web:list-submissions))))
           (let ((id (getf (first (org-capture-web:list-submissions)) :id)))
             (is (search "Saved one" (drakma:http-request (url (format nil "/submissions/~d.org" id)))))
             (let ((json (yason:parse (flexi-streams:octets-to-string
                                       (drakma:http-request (url "/api/render-org") :method :post
                                                            :content-type "application/json"
                                                            :content "{\"template_key\":\"inbox\",\"fields\":{\"title\":\"Api\"}}")
                                       :external-format :utf-8))))
               (is (search "* TODO Api" (gethash "org_text" json))))
             (is (= 41 (length (yason:parse (flexi-streams:octets-to-string
                                             (drakma:http-request (url "/api/templates"))
                                             :external-format :utf-8)))))
             (drakma:http-request (url (format nil "/submissions/~d/delete" id)) :method :post)
             (is (null (org-capture-web:list-submissions))))
           (is (= 404 (nth-value 1 (drakma:http-request (url "/capture/nope")))))
           ;; Prefill from the browser extension's query parameters
           (let ((html (drakma:http-request
                        (url "/capture/web-link?title=PageTitle&url=https%3A%2F%2Fex.example%2Fp&selection=Chosen+words&popup=1")
                        :preserve-uri t)))
             (is (search "PageTitle" html))
             (is (search "https://ex.example/p" html))
             (is (search "Chosen words" html))
             (is (search "name='popup'" html))
             (is (null (search "sidebar" html)))
             (is (search ">Cancel<" html)))
           (let ((html (drakma:http-request
                        (url "/capture/note?title=T1&url=https%3A%2F%2Fex.example%2Fq&selection=Quote")
                        :preserve-uri t)))
             (is (search "[[https://ex.example/q][T1]]" html))
             (is (search "sidebar" html)))
           (multiple-value-bind (body status headers uri)
               (drakma:http-request (url "/capture/inbox") :method :post
                                    :parameters '(("action" . "save") ("title" . "Pop") ("popup" . "1")))
             (declare (ignore status headers))
             (is (search "?popup=1" (puri:render-uri uri nil)))
             (is (search "window.close()" body))))
      (org-capture-web:stop)
      (uiop:delete-file-if-exists db))))
