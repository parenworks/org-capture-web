;;;; db.lisp - SQLite storage (same schema as the original Node app, so an
;;;; existing org-capture.db keeps its submissions)

(in-package #:org-capture-web)

(defvar *db* nil)
(defvar *db-lock* (bt:make-lock "org-capture-db"))

(defmacro with-db (&body body)
  `(bt:with-lock-held (*db-lock*) ,@body))

(defparameter +schema+
  '("CREATE TABLE IF NOT EXISTS submissions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      template_type TEXT NOT NULL,
      title TEXT NOT NULL DEFAULT '',
      properties TEXT NOT NULL DEFAULT '{}',
      body TEXT NOT NULL DEFAULT '',
      org_text TEXT NOT NULL DEFAULT '',
      created_at TEXT NOT NULL DEFAULT (datetime('now')),
      updated_at TEXT NOT NULL DEFAULT (datetime('now')))"
    "CREATE TABLE IF NOT EXISTS templates (
      key TEXT PRIMARY KEY,
      label TEXT NOT NULL,
      category TEXT NOT NULL DEFAULT 'general',
      description TEXT NOT NULL DEFAULT '',
      fields TEXT NOT NULL DEFAULT '[]',
      org_template TEXT NOT NULL DEFAULT '')"))

(defun to-json (data)
  (with-output-to-string (s) (yason:encode data s)))

(defun obj (&rest pairs)
  (let ((table (make-hash-table :test #'equal)))
    (loop for (key value) on pairs by #'cddr
          do (setf (gethash key table) value))
    table))

(defun field-def->json (def)
  (obj "name" (getf def :name)
       "label" (getf def :label)
       "type" (getf def :type)
       "required" (if (getf def :required) 'yason:true 'yason:false)
       "options" (coerce (getf def :options) 'vector)))

(defun json->field-def (table)
  (list :name (gethash "name" table)
        :label (gethash "label" table)
        :type (gethash "type" table)
        :required (eq (gethash "required" table) t)
        :options (coerce (or (gethash "options" table) #()) 'list)))

(defun open-db (path)
  "Open (creating if needed) the SQLite database at PATH and seed templates."
  (close-db)
  (multiple-value-bind (templates category-labels) (template-definitions)
    (setf *category-labels* category-labels)
    (with-db
      (setf *db* (sqlite:connect (namestring path)))
      (dolist (sql +schema+) (sqlite:execute-non-query *db* sql))
      (sqlite:with-transaction *db*
        (sqlite:execute-non-query *db* "DELETE FROM templates")
        (dolist (tpl templates)
          (sqlite:execute-non-query
           *db* "INSERT INTO templates (key, label, category, description, fields, org_template)
                 VALUES (?, ?, ?, ?, ?, ?)"
           (getf tpl :key) (getf tpl :label) (getf tpl :category)
           (getf tpl :description)
           (to-json (map 'vector #'field-def->json (getf tpl :fields)))
           (getf tpl :org-template))))))
  *db*)

(defun close-db ()
  (with-db
    (when *db*
      (sqlite:disconnect *db*)
      (setf *db* nil))))

(defun row->template (row)
  (destructuring-bind (key label category description fields org-template) row
    (list :key key :label label :category category :description description
          :fields (map 'list #'json->field-def (yason:parse fields))
          :org-template org-template)))

(defun all-templates ()
  (with-db
    (mapcar #'row->template
            (sqlite:execute-to-list
             *db* "SELECT key, label, category, description, fields, org_template
                   FROM templates ORDER BY category, label"))))

(defun find-template (key)
  (with-db
    (let ((row (first (sqlite:execute-to-list
                       *db* "SELECT key, label, category, description, fields, org_template
                             FROM templates WHERE key = ?" key))))
      (and row (row->template row)))))

(defun save-submission (&key template-type title properties body org-text)
  "Store a submission. PROPERTIES is a JSON string. Returns the new id."
  (with-db
    (sqlite:execute-non-query
     *db* "INSERT INTO submissions (template_type, title, properties, body, org_text)
           VALUES (?, ?, ?, ?, ?)"
     template-type (or title "") (or properties "{}") (or body "") (or org-text ""))
    (sqlite:last-insert-rowid *db*)))

(defun list-submissions ()
  "Submissions, newest first, as plists of :id :template-type :title :created-at."
  (with-db
    (loop for (id type title created) in
          (sqlite:execute-to-list
           *db* "SELECT id, template_type, title, created_at FROM submissions
                 ORDER BY id DESC")
          collect (list :id id :template-type type :title title :created-at created))))

(defun get-submission (id)
  (with-db
    (let ((row (first (sqlite:execute-to-list
                       *db* "SELECT id, template_type, title, properties, body, org_text,
                                    created_at, updated_at
                             FROM submissions WHERE id = ?" id))))
      (when row
        (destructuring-bind (id type title properties body org created updated) row
          (list :id id :template-type type :title title :properties properties
                :body body :org-text org :created-at created :updated-at updated))))))

(defun delete-submission (id)
  (with-db
    (sqlite:execute-non-query *db* "DELETE FROM submissions WHERE id = ?" id)))
