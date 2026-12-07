;;;; page.lisp - Convert a web page's main content to org (in the spirit of
;;;; org-web-tools), and hold page drafts sent by the browser extension.

(in-package #:org-capture-web)

(defparameter +skip-tags+
  '("script" "style" "noscript" "nav" "footer" "aside" "form" "button" "svg"
    "iframe" "template" "select" "textarea" "canvas" "video" "audio" "head"
    "title" "meta" "link" "object" "dialog"))

(defparameter +block-tags+
  '("p" "div" "section" "article" "main" "header" "figure" "figcaption"
    "h1" "h2" "h3" "h4" "h5" "h6" "ul" "ol" "pre" "blockquote" "table" "hr"
    "dl" "details" "summary" "address" "body" "html"))

(defvar *base-url* nil)
(defvar *heading-offset* 1)

(defun tag (node)
  (and (plump:element-p node) (string-downcase (plump:tag-name node))))

(defun element-children (node)
  (remove-if-not #'plump:element-p (coerce (plump:children node) 'list)))

(defun hidden-p (node)
  (or (member (tag node) +skip-tags+ :test #'string=)
      (plump:attribute node "hidden")
      (equal (plump:attribute node "aria-hidden") "true")
      (let ((style (plump:attribute node "style")))
        (and style (cl-ppcre:scan "display\\s*:\\s*none" style)))))

(defun collapse (text)
  (cl-ppcre:regex-replace-all "\\s+" text " "))

(defun absolute-url (href)
  (handler-case
      (if *base-url*
          (puri:render-uri (puri:merge-uris (puri:parse-uri href)
                                            (puri:parse-uri *base-url*))
                           nil)
          href)
    (error () href)))

(defun link-safe (text)
  (substitute #\) #\] (substitute #\( #\[ text)))

(defun wrap-mark (mark inner)
  (let ((trimmed (string-trim " " inner)))
    (if (or (zerop (length trimmed)) (find #\Newline trimmed))
        inner
        (format nil "~a~a~a~a~a"
                (if (char= (char inner 0) #\Space) " " "")
                mark trimmed mark
                (if (char= (char inner (1- (length inner))) #\Space) " " "")))))

(defun inline-org (node &key skip)
  "Org text for the inline content of NODE. Elements tagged SKIP are left out."
  (with-output-to-string (out)
    (labels ((walk (n)
               (cond
                 ((plump:text-node-p n) (write-string (collapse (plump:text n)) out))
                 ((not (plump:element-p n)))
                 ((or (hidden-p n) (member (tag n) skip :test #'string=)))
                 (t (emit n))))
             (inner (n)
               (inline-org n :skip skip))
             (emit (n)
               (let ((tag (tag n)))
                 (cond
                   ((string= tag "br") (terpri out))
                   ((string= tag "a")
                    (let ((href (plump:attribute n "href"))
                          (text (string-trim " " (inner n))))
                      (if (or (null href) (zerop (length href))
                              (char= (char href 0) #\#)
                              (cl-ppcre:scan "^(?i)javascript:" href))
                          (write-string text out)
                          (let ((url (absolute-url href)))
                            (if (or (zerop (length text)) (string= text url))
                                (format out "[[~a]]" url)
                                (format out "[[~a][~a]]" url (link-safe text)))))))
                   ((string= tag "img")
                    (let ((src (plump:attribute n "src")))
                      (when (and src (plusp (length src))
                                 (not (cl-ppcre:scan "^(?i)data:" src)))
                        (format out "[[~a]]" (absolute-url src)))))
                   ((member tag '("strong" "b") :test #'string=)
                    (write-string (wrap-mark "*" (inner n)) out))
                   ((member tag '("em" "i" "cite") :test #'string=)
                    (write-string (wrap-mark "/" (inner n)) out))
                   ((member tag '("code" "kbd" "samp" "tt") :test #'string=)
                    (let ((text (inner n)))
                      (write-string (wrap-mark (if (find #\= text) "~" "=") text) out)))
                   ((member tag '("del" "s" "strike") :test #'string=)
                    (write-string (wrap-mark "+" (inner n)) out))
                   ((string= tag "input")
                    (when (equal (plump:attribute n "type") "checkbox")
                      (write-string (if (plump:attribute n "checked") "[X] " "[ ] ") out)))
                   ((member tag +block-tags+ :test #'string=)
                    (format out " ~a " (inner n)))
                   (t (loop for c across (plump:children n) do (walk c)))))))
      (loop for c across (plump:children node) do (walk c)))))

(defun clean-lines (text)
  "Trim each line of TEXT and squeeze repeated spaces."
  (format nil "~{~a~^~%~}"
          (remove "" (mapcar (lambda (line) (string-trim " " (cl-ppcre:regex-replace-all "  +" line " ")))
                             (cl-ppcre:split "\\n" text))
                  :test #'string=)))

(defun heading-level (tag)
  (and (= (length tag) 2) (char= (char tag 0) #\h) (digit-char-p (char tag 1))))

(defun list-lines (node)
  "Org lines for the ul/ol NODE, nested lists indented under their item."
  (let ((ordered (string= (tag node) "ol")) (n 0) (lines '()))
    (dolist (li (element-children node))
      (when (and (string= (tag li) "li") (not (hidden-p li)))
        (incf n)
        (let* ((bullet (if ordered (format nil "~d." n) "-"))
               (pad (make-string (1+ (length bullet)) :initial-element #\Space))
               (text (clean-lines (inline-org li :skip '("ul" "ol"))))
               (text-lines (cl-ppcre:split "\\n" text)))
          (push (format nil "~a ~a" bullet (or (first text-lines) "")) lines)
          (dolist (l (rest text-lines)) (push (concatenate 'string pad l) lines))
          (dolist (sub (element-children li))
            (when (member (tag sub) '("ul" "ol") :test #'string=)
              (dolist (l (list-lines sub)) (push (concatenate 'string pad l) lines)))))))
    (nreverse lines)))

(defun code-language (node)
  (let ((classes (format nil "~@[~a~] ~@[~a~]"
                         (plump:attribute node "class")
                         (let ((code (find "code" (element-children node) :key #'tag :test #'equal)))
                           (and code (plump:attribute code "class"))))))
    (cl-ppcre:register-groups-bind (lang) ("(?:^|\\s)(?:language|lang)-([\\w+#-]+)" classes)
      (return-from code-language lang))
    nil))

(defun escape-block-line (line)
  (if (cl-ppcre:scan "^\\s*(\\*|#\\+|,\\*|,#\\+)" line)
      (concatenate 'string "," line)
      line))

(defun pre-block (node)
  (let* ((lang (code-language node))
         (text (string-right-trim '(#\Newline #\Space) (plump:text node)))
         (body (format nil "~{~a~^~%~}" (mapcar #'escape-block-line (cl-ppcre:split "\\n" text)))))
    (if lang
        (format nil "#+begin_src ~a~%~a~%#+end_src" lang body)
        (format nil "#+begin_example~%~a~%#+end_example" body))))

(defun table-block (node)
  (let ((rows '()) (header-p nil))
    (labels ((walk (n)
               (dolist (c (element-children n))
                 (cond ((string= (tag c) "tr")
                        (let ((cells (remove-if-not (lambda (x) (member (tag x) '("td" "th") :test #'string=))
                                                    (element-children c))))
                          (when cells
                            (when (and (null rows) (every (lambda (x) (string= (tag x) "th")) cells))
                              (setf header-p t))
                            (push (mapcar (lambda (x)
                                            (cl-ppcre:regex-replace-all
                                             "\\|"
                                             (substitute #\Space #\Newline (clean-lines (inline-org x)))
                                             "\\vert{}"))
                                          cells)
                                  rows))))
                       ((member (tag c) '("thead" "tbody" "tfoot") :test #'string=) (walk c))))))
      (walk node))
    (setf rows (nreverse rows))
    (when rows
      (format nil "~{~a~^~%~}"
              (loop for row in rows
                    for i from 0
                    collect (format nil "| ~{~a~^ | ~} |" row)
                    when (and header-p (= i 0) (rest rows))
                      collect "|-")))))

(defun blocks (node)
  "Org text blocks (strings) for the block content of NODE."
  (let ((result '()) (para (make-string-output-stream)))
    (labels ((flush ()
               (let ((text (clean-lines (get-output-stream-string para))))
                 (when (plusp (length text)) (push text result))))
             (add (block)
               (flush)
               (when (and block (plusp (length block))) (push block result))))
      (loop for c across (plump:children node)
            do (cond
                 ((plump:text-node-p c) (write-string (collapse (plump:text c)) para))
                 ((not (plump:element-p c)))
                 ((hidden-p c))
                 (t
                  (let* ((tag (tag c)) (level (heading-level tag)))
                    (cond
                      (level
                       (add (format nil "~a ~a"
                                    (make-string (max 1 (+ level *heading-offset*))
                                                 :initial-element #\*)
                                    (substitute #\Space #\Newline (clean-lines (inline-org c))))))
                      ((string= tag "p") (add (clean-lines (inline-org c))))
                      ((member tag '("ul" "ol") :test #'string=)
                       (add (format nil "~{~a~^~%~}" (list-lines c))))
                      ((string= tag "pre") (add (pre-block c)))
                      ((string= tag "blockquote")
                       (add (format nil "#+begin_quote~%~{~a~^~%~%~}~%#+end_quote" (blocks c))))
                      ((string= tag "table") (add (table-block c)))
                      ((string= tag "hr") (add "-----"))
                      ((string= tag "dl")
                       (add (format nil "~{~a~^~%~}"
                                    (loop for (dt dd) on (element-children c)
                                          when (and (string= (tag dt) "dt") dd (string= (tag dd) "dd"))
                                            collect (format nil "- ~a :: ~a"
                                                            (clean-lines (inline-org dt))
                                                            (substitute #\Space #\Newline
                                                                        (clean-lines (inline-org dd))))))))
                      ((member tag +block-tags+ :test #'string=)
                       (flush)
                       (setf result (append (reverse (blocks c)) result)))
                      (t (write-string (inline-org (plump:make-root (vector c))) para)))))))
      (flush))
    (nreverse result)))

(defun text-length (node)
  (length (string-trim " " (collapse (plump:text node)))))

(defun main-content (root)
  "The element of ROOT most likely to hold the page's main content."
  (flet ((largest (tag)
           (let ((nodes (remove-if #'hidden-p (plump:get-elements-by-tag-name root tag))))
             (and nodes (reduce (lambda (a b) (if (>= (text-length a) (text-length b)) a b)) nodes)))))
    (let ((article (largest "article")))
      (when (and article (> (text-length article) 200))
        (return-from main-content article)))
    (let ((main (or (largest "main")
                    (find "main" (plump:get-elements-by-tag-name root "div")
                          :key (lambda (n) (plump:attribute n "role")) :test #'equal))))
      (when (and main (> (text-length main) 200))
        (return-from main-content main)))
    (let ((scores (make-hash-table :test #'eq)))
      (dolist (p (plump:get-elements-by-tag-name root "p"))
        (let ((parent (plump:parent p)))
          (when (plump:element-p parent)
            (incf (gethash parent scores 0) (text-length p)))))
      (let ((best nil) (best-score 0))
        (maphash (lambda (node score) (when (> score best-score) (setf best node best-score score)))
                 scores)
        (or best
            (first (plump:get-elements-by-tag-name root "body"))
            root)))))

(defun page-title (root)
  (let ((title (first (plump:get-elements-by-tag-name root "title"))))
    (and title (string-trim " " (collapse (plump:text title))))))

(defun html->org (html &key url (base-level 2))
  "Convert the main content of the HTML page to org text. Headings are
shifted so the page's top heading lands at BASE-LEVEL; links and images
are made absolute against URL."
  (let* ((root (plump:parse html))
         (main (main-content root))
         (levels (loop for n in (plump:get-elements-by-tag-name main "*")
                       for level = (heading-level (tag n))
                       when level collect level))
         (*base-url* url)
         (*heading-offset* (- base-level (if levels (reduce #'min levels) 1))))
    (format nil "~{~a~^~%~%~}" (blocks main))))

;;; --- Fetching and drafts ---

(defun fetch-page (url)
  "Download URL and return its HTML as a string."
  (let ((drakma:*text-content-types* '(("text" . nil) ("application" . "xhtml+xml"))))
    (multiple-value-bind (body status)
        (drakma:http-request url :connection-timeout 15
                                 :user-agent "Mozilla/5.0 (org-capture-web)")
      (unless (<= 200 status 299)
        (error "~a returned HTTP ~d" url status))
      (if (stringp body) body (flexi-streams:octets-to-string body :external-format :utf-8)))))

(defvar *drafts* (make-hash-table :test #'equal))
(defvar *drafts-lock* (bt:make-lock "org-capture-drafts"))
(defparameter +max-drafts+ 50)

(defun new-draft-id ()
  (format nil "~36r~36r" (get-universal-time) (random (expt 36 6))))

(defun store-page-draft (&key url title html)
  "Convert HTML to org and keep it for the capture form. Returns its id."
  (let ((draft (list :url url
                     :title (or (and (stringp title) (plusp (length title)) title)
                                (page-title (plump:parse html)))
                     :org (html->org html :url url)
                     :time (get-universal-time)))
        (id (new-draft-id)))
    (bt:with-lock-held (*drafts-lock*)
      (when (>= (hash-table-count *drafts*) +max-drafts+)
        (let ((oldest nil))
          (maphash (lambda (k v) (when (or (null oldest) (< (getf v :time) (getf (gethash oldest *drafts*) :time)))
                                   (setf oldest k)))
                   *drafts*)
          (remhash oldest *drafts*)))
      (setf (gethash id *drafts*) draft))
    id))

(defun find-draft (id)
  (bt:with-lock-held (*drafts-lock*) (gethash id *drafts*)))
