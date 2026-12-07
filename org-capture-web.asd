;;;; org-capture-web.asd

(defsystem "org-capture-web"
  :version "0.2.0"
  :author "Glenn Thompson <glenn@paren.works>"
  :license "MIT"
  :description "Web form for capturing org-mode entries from templates"
  :depends-on ("organon" "hunchentoot" "cl-who" "parenscript" "sqlite"
               "yason" "cl-ppcre" "bordeaux-threads"
               "plump" "drakma" "puri" "flexi-streams")
  :serial t
  :components ((:module "src"
                :serial t
                :components ((:file "package")
                             (:file "templates")
                             (:file "render")
                             (:file "db")
                             (:file "page")
                             (:file "web"))))
  :in-order-to ((test-op (test-op "org-capture-web/test"))))

(defsystem "org-capture-web/test"
  :depends-on ("org-capture-web" "fiveam" "drakma")
  :components ((:module "test" :components ((:file "tests"))))
  :perform (test-op (o s)
             (uiop:symbol-call :org-capture-web-tests :run-tests)))
