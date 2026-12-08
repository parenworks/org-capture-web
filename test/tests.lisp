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

(defparameter *sample-page*
  "<html><head><title>Sample Post</title></head><body>
<nav><a href='/'>Home</a> <a href='/about'>About</a></nav>
<article><h1>Big Title</h1>
<p>Intro with <b>bold</b>, <em>it</em>, <code>x=1</code> and a <a href='/rel/page'>link</a> &amp; &lt;tag&gt;.</p>
<h2>Section</h2><ul><li>One<ul><li>Nested</li></ul></li><li><input type=checkbox checked> Two</li></ul>
<pre><code class='language-lisp'>(defun f ()
* star line
  1)</code></pre>
<blockquote><p>Quoted.</p></blockquote>
<table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2|3</td></tr></table>
<p>Enough filler text to make this article clearly the main content of the page, well over the two hundred character threshold that the extractor uses for articles.</p>
<script>alert(1)</script></article><footer>Footer text</footer></body></html>")

(test html->org
  (let ((org (org-capture-web::html->org *sample-page* :url "https://ex.example/blog/post")))
    (is (search "** Big Title" org))
    (is (search "*** Section" org))
    (is (search "Intro with *bold*, /it/, ~x=1~ and a [[https://ex.example/rel/page][link]] & <tag>." org))
    (is (search (format nil "- One~%  - Nested~%- [X] Two") org))
    (is (search (format nil "#+begin_src lisp~%(defun f ()~%,* star line") org))
    (is (search (format nil "#+begin_quote~%Quoted.~%#+end_quote") org))
    (is (search "| 1 | 2\\vert{}3 |" org))
    (is (null (search "Home" org)))
    (is (null (search "Footer" org)))
    (is (null (search "alert" org)))
    (let ((doc (organon:parse-org org)))
      (is (= 2 (length (organon:find-headlines doc))))
      (is (= 1 (length (organon:find-code-blocks doc)))))))

(test main-content-without-article
  (let ((org (org-capture-web::html->org
              "<body><div id='menu'><p>Menu</p></div><div id='post'><p>First paragraph of the post.</p><p>Second paragraph of the post.</p></div></body>")))
    (is (search "First paragraph" org))
    (is (null (search "Menu" org)))))

(defvar *port* 43117)

(defvar *no-templates* "/nonexistent/org-capture-web/templates.lisp"
  "Keeps tests from reading the user's private templates file.")

(defun url (path) (format nil "http://127.0.0.1:~d~a" *port* path))

(test http-round-trip
  (let ((db (uiop:tmpize-pathname (uiop:merge-pathnames* "ocw-test.db" (uiop:temporary-directory)))))
    (unwind-protect
         (progn
           (org-capture-web:start :port *port* :db db :templates-file *no-templates*)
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
             (is (= (length org-capture-web:*builtin-templates*)
                    (length (yason:parse (flexi-streams:octets-to-string
                                             (drakma:http-request (url "/api/templates"))
                                             :external-format :utf-8)))))
             (drakma:http-request (url (format nil "/submissions/~d/delete" id)) :method :post)
             (is (null (org-capture-web:list-submissions))))
           (is (= 404 (nth-value 1 (drakma:http-request (url "/capture/nope")))))
           ;; Whole-page capture from the extension
           (let* ((reply (yason:parse (flexi-streams:octets-to-string
                                       (drakma:http-request
                                        (url "/api/page") :method :post
                                        :content-type "application/json"
                                        :external-format-out :utf-8
                                        :content (org-capture-web::to-json
                                                  (org-capture-web::obj
                                                   "url" "https://ex.example/blog/post"
                                                   "title" "" "html" *sample-page*)))
                                       :external-format :utf-8)))
                  (html (drakma:http-request (url (format nil "~a&popup=1" (gethash "capture_url" reply))))))
             (is (search "/capture/web-page?draft=" (gethash "capture_url" reply)))
             (is (search "value='Sample Post'" html))
             (is (search "** Big Title" html))
             (is (search "[[https://ex.example/rel/page][link]]" html)))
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

(defun temp-path (name)
  (uiop:tmpize-pathname (uiop:merge-pathnames* name (uiop:temporary-directory))))

(test append-to-org-file
  (let ((file (temp-path "ocw-append.org")))
    (unwind-protect
         (progn
           (uiop:delete-file-if-exists file)
           (is (null (org-capture-web::append-to-org-file "* A" nil)))
           (is (null (org-capture-web::append-to-org-file "" (namestring file))))
           (org-capture-web::append-to-org-file "* A" (namestring file))
           (org-capture-web::append-to-org-file (format nil "* B~%body~%") (namestring file))
           (is (equal (format nil "* A~%* B~%body~%") (uiop:read-file-string file)))
           (with-open-file (out file :direction :output :if-exists :append)
             (write-string "no newline" out))
           (org-capture-web::append-to-org-file "* C" (namestring file))
           (is (search (format nil "no newline~%* C~%") (uiop:read-file-string file))))
      (uiop:delete-file-if-exists file))))

(test expand-user-path
  (is (equal (merge-pathnames "org/inbox.org" (user-homedir-pathname))
             (org-capture-web::expand-user-path "~/org/inbox.org")))
  (is (equal #p"/tmp/x.org" (org-capture-web::expand-user-path "/tmp/x.org"))))

(test saving-appends-to-org-file
  (let ((db (temp-path "ocw-test.db"))
        (file (temp-path "ocw-inbox.org")))
    (unwind-protect
         (progn
           (uiop:delete-file-if-exists file)
           (org-capture-web:start :port *port* :db db :org-file (namestring file)
                                  :templates-file *no-templates*)
           (drakma:http-request (url "/capture/inbox") :method :post
                                :parameters '(("action" . "save") ("title" . "First")))
           (drakma:http-request (url "/capture/inbox") :method :post
                                :parameters '(("action" . "preview") ("title" . "Not saved")))
           (drakma:http-request (url "/api/submissions") :method :post
                                :content-type "application/json"
                                :content "{\"template_type\":\"inbox\",\"org_text\":\"* TODO From API\"}")
           (let ((text (uiop:read-file-string file)))
             (is (search "* TODO First" text))
             (is (null (search "Not saved" text)))
             (is (search (format nil "~%* TODO From API~%") text))))
      (org-capture-web:stop)
      (uiop:delete-file-if-exists db)
      (uiop:delete-file-if-exists file))))

(defun template-named (key templates)
  (find key templates :key (lambda (h) (gethash "key" h)) :test #'equal))

(test private-templates
  (let ((db (temp-path "ocw-test.db"))
        (file (temp-path "ocw-templates.lisp")))
    (unwind-protect
         (progn
           (with-open-file (out file :direction :output :if-exists :supersede)
             (write-string "(:category \"secret\" \"Secret Stuff\")
(:key \"secret-one\" :label \"Secret One\" :category \"secret\"
 :fields ((:name \"title\" :label \"Title\" :type \"text\" :required t))
 :org-template \"* {{title}}\")
(:key \"todo\" :label \"My TODO\"
 :fields ((:name \"title\" :label \"Title\" :type \"text\"))
 :org-template \"* TODO {{title}}\")
" out))
           (org-capture-web:start :port *port* :db db :templates-file (namestring file))
           (let ((templates (yason:parse (flexi-streams:octets-to-string
                                          (drakma:http-request (url "/api/templates"))
                                          :external-format :utf-8))))
             (is (= (1+ (length org-capture-web:*builtin-templates*)) (length templates)))
             (is (equal "Secret Stuff"
                        (gethash "category_label" (template-named "secret-one" templates))))
             (is (equal "My TODO" (gethash "label" (template-named "todo" templates))))
             (is (equal "general" (gethash "category" (template-named "todo" templates)))))
           (is (search "Secret Stuff" (drakma:http-request (url "/"))))
           (org-capture-web:stop)
           (with-open-file (out file :direction :output :if-exists :supersede)
             (write-string "(:key \"broken\"" out))
           (org-capture-web:start :port *port* :db db :templates-file (namestring file))
           (is (= (length org-capture-web:*builtin-templates*)
                  (length (org-capture-web::all-templates)))))
      (org-capture-web:stop)
      (uiop:delete-file-if-exists db)
      (uiop:delete-file-if-exists file))))
