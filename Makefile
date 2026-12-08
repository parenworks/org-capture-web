# org-capture-web Makefile

SBCL := sbcl
QL := --eval '(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))' \
      --eval '(push (uiop:getcwd) asdf:*central-registry*)' \
      --eval '(push (merge-pathnames "../organon/" (uiop:getcwd)) asdf:*central-registry*)' \
      --eval '(push (merge-pathnames "../parsector/" (uiop:getcwd)) asdf:*central-registry*)'

.PHONY: run test install-service uninstall-service clean

run:
	$(SBCL) --non-interactive $(QL) \
	  --eval '(ql:quickload :org-capture-web :silent t)' \
	  --eval '(org-capture-web:main)'

test:
	$(SBCL) --non-interactive $(QL) \
	  --eval '(ql:quickload :org-capture-web/test :silent t)' \
	  --eval '(uiop:quit (if (uiop:symbol-call :org-capture-web-tests :run-tests) 0 1))'

# Run at login as a systemd user service on 127.0.0.1:3001.
# make install-service ORG_FILE=~/org/inbox.org also appends each capture there.
ORG_FILE ?=
install-service:
	mkdir -p ~/.config/systemd/user
	sed -e "s|@DIR@|$(CURDIR)|g" -e "s|@ORG_FILE@|$(ORG_FILE)|g" \
	  contrib/org-capture-web.service > ~/.config/systemd/user/org-capture-web.service
	systemctl --user daemon-reload
	systemctl --user enable --now org-capture-web

uninstall-service:
	-systemctl --user disable --now org-capture-web
	rm -f ~/.config/systemd/user/org-capture-web.service
	systemctl --user daemon-reload

clean:
	find ~/.cache/common-lisp -type d -name "org-capture-web*" -exec rm -rf {} + 2>/dev/null; true
