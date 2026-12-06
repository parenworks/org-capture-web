# org-capture-web Makefile

SBCL := sbcl
QL := --eval '(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))' \
      --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
      --eval '(push (merge-pathnames "../organon/" (uiop:getcwd)) asdf:*central-registry*)'

.PHONY: run test clean

run:
	$(SBCL) --non-interactive $(QL) \
	  --eval '(ql:quickload :org-capture-web :silent t)' \
	  --eval '(org-capture-web:main)'

test:
	$(SBCL) --non-interactive $(QL) \
	  --eval '(ql:quickload :org-capture-web/test :silent t)' \
	  --eval '(uiop:quit (if (uiop:symbol-call :org-capture-web-tests :run-tests) 0 1))'

clean:
	find ~/.cache/common-lisp -type d -name "org-capture-web*" -exec rm -rf {} + 2>/dev/null; true
