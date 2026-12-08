;;;; templates.lisp - Built-in capture templates
;;;; Placeholders: {{field}}, {{timestamp}}, {{recur_unit_short}},
;;;; and {{#recur}}...{{/recur}} (kept only for recurring entries).

(in-package #:org-capture-web)

(defparameter *builtin-templates*
  '(
    (:key "inbox"
     :label "Inbox (GTD)"
     :category "gtd"
     :description "Quick capture to GTD inbox"
     :fields (
              (:name "title" :label "Title" :type "text" :required t))
     :org-template "* TODO {{title}}
:PROPERTIES:
:CAPTURED: {{timestamp}}
:END:
")
    (:key "todo"
     :label "TODO"
     :category "general"
     :description "General TODO item"
     :fields (
              (:name "title" :label "Title" :type "text" :required t))
     :org-template "* TODO {{title}}
:PROPERTIES:
:CAPTURED: {{timestamp}}
:END:
")
    (:key "note"
     :label "Note"
     :category "general"
     :description "General note"
     :fields (
              (:name "title" :label "Title" :type "text" :required t)
              (:name "body" :label "Body" :type "textarea"))
     :org-template "* {{title}}
:PROPERTIES:
:CAPTURED: {{timestamp}}
:END:
{{body}}
")
    (:key "web-link"
     :label "Web Link"
     :category "general"
     :description "Capture a web link"
     :fields (
              (:name "title" :label "Description" :type "text" :required t)
              (:name "url" :label "URL" :type "url" :required t)
              (:name "annotation" :label "Annotation" :type "textarea"))
     :org-template "* TODO {{title}} :web:
:PROPERTIES:
:CAPTURED: {{timestamp}}
:URL: {{url}}
:END:
{{annotation}}
")
    (:key "journal"
     :label "Journal Entry"
     :category "general"
     :description "Daily journal entry"
     :fields (
              (:name "title" :label "Entry Title" :type "text" :required t)
              (:name "mood" :label "Mood" :type "select" :options ("great" "good" "okay" "low" "bad"))
              (:name "body" :label "Entry" :type "textarea" :required t))
     :org-template "* {{title}} :journal:
:PROPERTIES:
:CAPTURED: {{timestamp}}
:MOOD: {{mood}}
:END:
{{body}}
")
    (:key "book-note"
     :label "Book Note"
     :category "general"
     :description "Capture notes from a book"
     :fields (
              (:name "title" :label "Book Title" :type "text" :required t)
              (:name "author" :label "Author" :type "text")
              (:name "page" :label "Page Number" :type "text")
              (:name "note" :label "Note" :type "textarea" :required t))
     :org-template "* {{title}} :book:note:
:PROPERTIES:
:CAPTURED: {{timestamp}}
:AUTHOR: {{author}}
:PAGE: {{page}}
:END:
{{note}}
")
    (:key "code-snippet"
     :label "Code Snippet"
     :category "general"
     :description "Save a useful code snippet"
     :fields (
              (:name "title" :label "Snippet Title" :type "text" :required t)
              (:name "language" :label "Language" :type "select" :options ("python" "javascript" "lisp" "bash" "sql" "go" "rust" "other"))
              (:name "code" :label "Code" :type "textarea" :required t)
              (:name "notes" :label "Notes" :type "textarea"))
     :org-template "* {{title}} :code:{{language}}:
:PROPERTIES:
:CAPTURED: {{timestamp}}
:LANGUAGE: {{language}}
:END:
#+begin_src {{language}}
{{code}}
#+end_src

** Notes
{{notes}}
")
    (:key "recurring-task"
     :label "Recurring Task"
     :category "general"
     :description "A task that repeats on a schedule"
     :fields (
              (:name "title" :label "Task Title" :type "text" :required t)
              (:name "project" :label "Project" :type "text")
              (:name "priority" :label "Priority" :type "select" :options ("A" "B" "C"))
              (:name "scheduled" :label "First Occurrence" :type "datetime-local" :required t)
              (:name "recur_interval" :label "Repeat every" :type "text" :required t)
              (:name "recur_unit" :label "Unit" :type "select" :required t :options ("days" "weeks" "months"))
              (:name "description" :label "Description" :type "textarea"))
     :org-template "* TODO [#{{priority}}] {{title}} :recurring:{{project}}:
SCHEDULED: {{scheduled}} +{{recur_interval}}{{recur_unit_short}}
:PROPERTIES:
:CAPTURED: {{timestamp}}
:PROJECT: {{project}}
:RECUR: +{{recur_interval}}{{recur_unit_short}}
:END:
{{description}}
")
    (:key "project-task"
     :label "Project Task"
     :category "general"
     :description "A task for a specific project"
     :fields (
              (:name "title" :label "Task Title" :type "text" :required t)
              (:name "project" :label "Project" :type "text" :required t)
              (:name "priority" :label "Priority" :type "select" :options ("A" "B" "C"))
              (:name "deadline" :label "Deadline" :type "datetime-local")
              (:name "is_recurring" :label "Recurring?" :type "checkbox")
              (:name "recur_interval" :label "Repeat every" :type "text")
              (:name "recur_unit" :label "Unit" :type "select" :options ("" "days" "weeks" "months"))
              (:name "description" :label "Description" :type "textarea"))
     :org-template "* TODO [#{{priority}}] {{title}} :project:{{project}}:
DEADLINE: {{deadline}}{{#recur}} +{{recur_interval}}{{recur_unit_short}}{{/recur}}
:PROPERTIES:
:CAPTURED: {{timestamp}}
:PROJECT: {{project}}
:END:
{{description}}
")
    (:key "habit"
     :label "Habit Tracker"
     :category "general"
     :description "Track a daily habit"
     :fields (
              (:name "title" :label "Habit" :type "text" :required t)
              (:name "frequency" :label "Frequency" :type "select" :options ("daily" "weekly" "weekdays" "custom"))
              (:name "goal" :label "Goal" :type "text"))
     :org-template "* TODO {{title}} :habit:
:PROPERTIES:
:CAPTURED: {{timestamp}}
:STYLE: habit
:FREQUENCY: {{frequency}}
:GOAL: {{goal}}
:END:
")
    (:key "recipe"
     :label "Recipe"
     :category "general"
     :description "Save a recipe"
     :fields (
              (:name "title" :label "Recipe Name" :type "text" :required t)
              (:name "source" :label "Source" :type "text")
              (:name "ingredients" :label "Ingredients" :type "textarea" :required t)
              (:name "instructions" :label "Instructions" :type "textarea" :required t))
     :org-template "* {{title}} :recipe:
:PROPERTIES:
:CAPTURED: {{timestamp}}
:SOURCE: {{source}}
:END:
** Ingredients
{{ingredients}}
** Instructions
{{instructions}}
")
    (:key "bookmark"
     :label "Bookmark"
     :category "general"
     :description "Save a bookmark with tags"
     :fields (
              (:name "title" :label "Title" :type "text" :required t)
              (:name "url" :label "URL" :type "url" :required t)
              (:name "tags" :label "Tags (space separated)" :type "text")
              (:name "notes" :label "Notes" :type "textarea"))
     :org-template "* {{title}} :bookmark:{{tags}}:
:PROPERTIES:
:CAPTURED: {{timestamp}}
:URL: {{url}}
:END:
{{notes}}
")
    (:key "journal-meeting"
     :label "Journal Meeting"
     :category "general"
     :description "Meeting entry in the journal datetree"
     :fields (
              (:name "time" :label "Time (e.g. 10:30 AM)" :type "text")
              (:name "subject" :label "Subject / Link" :type "text" :required t)
              (:name "notes" :label "Notes" :type "textarea" :required t))
     :org-template "* {{time}} - {{subject}} :meetings:

{{notes}}
")
    (:key "web-page"
     :label "Web Page (full content)"
     :category "general"
     :description "Capture a whole web page as org, like org-web-tools"
     :fields ((:name "title" :label "Title" :type "text" :required t)
              (:name "url" :label "URL" :type "url" :required t)
              (:name "notes" :label "Notes" :type "textarea")
              (:name "content" :label "Page content (org)" :type "textarea"))
     :org-template "* {{title}} :web:
:PROPERTIES:
:URL: {{url}}
:CAPTURED: {{timestamp}}
:END:
{{notes}}

{{content}}
")))

;;; --- Private templates ---

(defparameter +builtin-category-labels+ '(("gtd" . "GTD") ("general" . "General")))

(defvar *category-labels* +builtin-category-labels+
  "Category key to display label, including those from the templates file.")

(defvar *templates-file* nil
  "Private templates file. NIL means $TEMPLATES_FILE, or else
~/.config/org-capture-web/templates.lisp.")

(defun expand-user-path (file)
  "FILE as a pathname; a leading ~/ means the home directory."
  (if (uiop:string-prefix-p "~/" file)
      (merge-pathnames (uiop:parse-native-namestring (subseq file 2))
                       (user-homedir-pathname))
      (uiop:parse-native-namestring file)))

(defun templates-file ()
  (let ((file (or *templates-file* (uiop:getenv "TEMPLATES_FILE"))))
    (if (and file (plusp (length file)))
        (expand-user-path file)
        (uiop:xdg-config-home "org-capture-web/templates.lisp"))))

(defun read-templates-file (file)
  "Read FILE: (:category KEY LABEL) forms and template plists like those in
*BUILTIN-TEMPLATES*. Returns the templates and the category labels."
  (let ((*read-eval* nil)
        (*package* (find-package '#:org-capture-web))
        (templates '())
        (category-labels '()))
    (with-open-file (in file :external-format :utf-8)
      (loop for form = (read in nil in)
            until (eq form in)
            do (cond ((and (consp form) (eq (first form) :category))
                      (destructuring-bind (key label) (rest form)
                        (push (cons key label) category-labels)))
                     ((and (consp form) (stringp (getf form :key))
                           (stringp (getf form :org-template)))
                      (push (list* :category (or (getf form :category) "general")
                                   :description (or (getf form :description) "")
                                   form)
                            templates))
                     (t (error "not a template or category: ~s" form)))))
    (values (nreverse templates) (nreverse category-labels))))

(defun template-definitions ()
  "The built-in templates plus those in the private templates file, which
replace built-ins with the same key. The second value is the category labels."
  (let ((file (templates-file))
        (private '())
        (category-labels '()))
    (when (probe-file file)
      (handler-case
          (multiple-value-setq (private category-labels) (read-templates-file file))
        (error (e)
          (format *error-output* "~&Ignoring templates file ~a: ~a~%" file e))))
    (values (append (remove-if (lambda (tpl)
                                 (find (getf tpl :key) private
                                       :key (lambda (p) (getf p :key)) :test #'string=))
                               *builtin-templates*)
                    private)
            (append category-labels +builtin-category-labels+))))
