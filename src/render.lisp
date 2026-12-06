;;;; render.lisp - Fill a capture template and tidy the result with organon

(in-package #:org-capture-web)

(defparameter +day-names+ #("Mon" "Tue" "Wed" "Thu" "Fri" "Sat" "Sun"))

(defun org-timestamp (year month day &optional hour minute (active t))
  (let ((dow (nth-value 6 (decode-universal-time
                           (encode-universal-time 0 0 12 day month year)))))
    (format nil "~a~4,'0d-~2,'0d-~2,'0d ~a~@[ ~a~]~a"
            (if active "<" "[") year month day (aref +day-names+ dow)
            (and hour (format nil "~2,'0d:~2,'0d" hour minute))
            (if active ">" "]"))))

(defun datetime->org (value)
  "Turn an HTML datetime-local or date VALUE into an active org timestamp.
Anything else is returned unchanged."
  (cl-ppcre:register-groups-bind ((#'parse-integer y mo d) nil (#'parse-integer h mi))
      ("^(\\d{4})-(\\d{2})-(\\d{2})(T(\\d{2}):(\\d{2}))?" value)
    (return-from datetime->org (org-timestamp y mo d h mi)))
  value)

(defun now-timestamp ()
  (multiple-value-bind (s mi h d mo y) (get-decoded-time)
    (declare (ignore s))
    (org-timestamp y mo d h mi nil)))

(defun truthy (value)
  (and value
       (not (member value '("" "false" "off") :test #'equal))
       (not (eq value :false))))

(defun field-value (fields name)
  (cdr (assoc name fields :test #'string=)))

(defun field-type (template name)
  (getf (find name (getf template :fields)
              :key (lambda (f) (getf f :name)) :test #'string=)
        :type))

(defun recur-unit-short (unit)
  (cond ((equal unit "days") "d")
        ((equal unit "weeks") "w")
        ((equal unit "months") "m")
        (t "")))

(defun placeholder-value (template fields name)
  (let ((value (field-value fields name)))
    (cond ((string= name "timestamp") (now-timestamp))
          ((string= name "recur_unit_short")
           (recur-unit-short (field-value fields "recur_unit")))
          ((equal (field-type template name) "checkbox")
           (if (truthy value) "X" " "))
          ((not (truthy value)) "")
          ((equal (field-type template name) "datetime-local")
           (datetime->org (princ-to-string value)))
          (t (princ-to-string value)))))

(defun recurring-p (fields)
  (or (truthy (field-value fields "is_recurring"))
      (and (truthy (field-value fields "recur_unit"))
           (truthy (field-value fields "recur_interval")))))

(defun empty-property-p (pair)
  (zerop (length (string-trim " +" (cdr pair)))))

(defun tidy-org (text)
  "Normalise filled-in template TEXT through organon: drop an empty
priority cookie and empty properties, and move repeaters inside their
timestamps."
  (let* ((text (cl-ppcre:regex-replace-all "\\[#\\] ?" text ""))
         (text (cl-ppcre:regex-replace-all
                "([<\\[]\\d{4}-[^>\\]\\n]*)([>\\]])\\s+(\\+\\d+[hdwmy])" text "\\1 \\3\\2"))
         (doc (organon:parse-org text)))
    (dolist (hl (organon:find-headlines doc))
      (let ((drawer (organon:headline-properties hl)))
        (when drawer
          (let ((props (remove-if #'empty-property-p
                                  (organon:property-drawer-properties drawer))))
            (if props
                (setf (organon:property-drawer-properties drawer) props)
                (setf (organon:headline-properties hl) nil))))))
    (format nil "~a~%" (string-right-trim '(#\Newline #\Space) (organon:emit-org doc)))))

(defun render-org (template fields)
  "Render TEMPLATE (a plist) with FIELDS, an alist of (name . value).
Checkbox values are true/false; other values are strings."
  (let ((text (cl-ppcre:regex-replace-all
               "(?s)\\{\\{#recur\\}\\}(.*?)\\{\\{/recur\\}\\}"
               (getf template :org-template)
               (if (recurring-p fields) "\\1" ""))))
    (tidy-org
     (cl-ppcre:regex-replace-all
      "\\{\\{([A-Za-z0-9_]+)\\}\\}" text
      (lambda (match name)
        (declare (ignore match))
        (placeholder-value template fields name))
      :simple-calls t))))
