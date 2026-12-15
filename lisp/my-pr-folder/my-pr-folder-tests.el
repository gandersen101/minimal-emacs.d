;;; my-pr-folder-tests.el --- Tests for my-pr-folder -*- lexical-binding: t; -*-

;;; Commentary:
;; Run from the root of this configuration:
;;
;;   emacs --batch -Q --init-directory="$(mktemp -d)" -L lisp/my-pr-folder \
;;     -l my-pr-folder-tests -f ert-run-tests-batch-and-exit
;;
;; The tests of the command make git repositories and vaults in a new
;; directory under `temporary-file-directory', and delete it after each test.
;; Git reads no global or system config, so a commit hook or a commit
;; signature does not apply.

;;; Code:

(require 'ert)
(require 'my-pr-folder)

(ert-deftest my/pr-folder-branch-name-plain ()
  (should (equal (my/pr-folder-branch-name "review-json-for-branch")
                 "review-json-for-branch"))
  (should (equal (my/pr-folder-branch-name "fix-uv-0.13") "fix-uv-0.13")))

(ert-deftest my/pr-folder-branch-name-slash ()
  (should (equal (my/pr-folder-branch-name "grant/ud-switch") "grant~ud-switch"))
  (should (equal (my/pr-folder-branch-name "fix/uv-0.13-check-pub-python")
                 "fix~uv-0.13-check-pub-python")))

(ert-deftest my/pr-folder-branch-name-hash ()
  (should (equal (my/pr-folder-branch-name "ud/bugfix/save-drops-timed-out-edits#5566")
                 "ud~bugfix~save-drops-timed-out-edits-5566")))

(ert-deftest my/pr-folder-branch-name-other-characters ()
  (should (equal (my/pr-folder-branch-name "a|b<c>d\"e]f") "a-b-c-d-e-f")))

(ert-deftest my/pr-folder-remote-repo ()
  (should (equal (my/pr-folder-remote-repo "git@github.com:TrilliantHealth/ds-monorepo.git")
                 '("TrilliantHealth" . "ds-monorepo")))
  (should (equal (my/pr-folder-remote-repo "https://github.com/owner/minimal-emacs.d")
                 '("owner" . "minimal-emacs.d")))
  (should (equal (my/pr-folder-remote-repo "ssh://git@github.com/owner/name.git/")
                 '("owner" . "name")))
  (should-not (my/pr-folder-remote-repo "")))

(ert-deftest my/pr-folder-repo-names ()
  (should (equal (my/pr-folder-repo-names
                  '("git@github.com:upstream/minimal-emacs.d.git"
                    "git@github.com:me/minimal-emacs.d.git")
                  "/home/me/.emacs.d/.git")
                 '("minimal-emacs.d" "emacs.d")))
  (should (equal (my/pr-folder-repo-names '("git@github.com:o/ds-monorepo.git")
                                          "/home/me/work/ds-monorepo/.bare/")
                 '("ds-monorepo")))
  (should (equal (my/pr-folder-repo-names nil "/home/me/work/notes/.git")
                 '("notes"))))

(ert-deftest my/pr-folder-review-json ()
  (should (equal (my/pr-folder-review-json "/vaults/main/" "emacs.d" "grant/x#1")
                 "/vaults/main/lemons/emacs.d/prs/grant~x-1/z-attachments/grant~x-1.json")))

;;;; The command

(defun my/pr-folder-tests--git (directory &rest args)
  "Run git with ARGS in DIRECTORY, and signal an error when git fails."
  (let ((default-directory (file-name-as-directory directory)))
    (with-temp-buffer
      (unless (zerop (apply #'process-file "git" nil t nil args))
        (error "Git %s failed: %s" (string-join args " ") (buffer-string))))))

(defun my/pr-folder-tests--write-review (file root)
  "Write a review FILE that names ROOT, or no root when ROOT is nil."
  (make-directory (file-name-directory file) t)
  (with-temp-file file
    (insert (json-serialize `((format . "diff-review/1")
                              ,@(and root `((root . ,root)))
                              (viewed . ,(make-hash-table)))))))

(defun my/pr-folder-tests--with-tree (test)
  "Call TEST with a new directory, and with test vaults in it.
The vaults are vaults/main/ and vaults/work/ in the directory.  Delete
the directory and kill the buffers of its files after TEST."
  (let* ((tmp (file-name-as-directory (file-truename (make-temp-file "my-pr-folder-" t))))
         (my/pr-folder-main-vault (expand-file-name "vaults/main/" tmp))
         (my/pr-folder-work-vault (expand-file-name "vaults/work/" tmp))
         (process-environment
          `("GIT_CONFIG_GLOBAL=/dev/null" "GIT_CONFIG_NOSYSTEM=1"
            "GIT_AUTHOR_NAME=Test" "GIT_AUTHOR_EMAIL=test@example.invalid"
            "GIT_COMMITTER_NAME=Test" "GIT_COMMITTER_EMAIL=test@example.invalid"
            ,@process-environment)))
    (unwind-protect
        (funcall test tmp)
      (dolist (buffer (buffer-list))
        (when (string-prefix-p tmp (or (buffer-file-name buffer) ""))
          (kill-buffer buffer)))
      (delete-directory tmp t))))

(defun my/pr-folder-tests--visited-p (file)
  "Return non-nil when a buffer visits FILE."
  (seq-some (lambda (buffer)
              (equal (and (buffer-file-name buffer) (file-truename (buffer-file-name buffer)))
                     (file-truename file)))
            (buffer-list)))

(defun my/pr-folder-tests--plain-checkout (tmp)
  "Make a plain checkout of a fork in TMP/demo on branch grant/x.
Its upstream is demo, and its origin is demo-fork.  Return the checkout."
  (let ((checkout (expand-file-name "demo/" tmp)))
    (make-directory checkout t)
    (my/pr-folder-tests--git checkout "init" "-q" "-b" "grant/x")
    (my/pr-folder-tests--git checkout "remote" "add" "origin" "git@github.com:me/demo-fork.git")
    (my/pr-folder-tests--git checkout "remote" "add" "upstream" "git@github.com:them/demo.git")
    checkout))

(defun my/pr-folder-tests--wt-worktree (tmp)
  "Make a `wt' repository at TMP/work/demo/ with origin in the work organization.
Return its worktree for the branch feat/y#2."
  (let ((seed (expand-file-name "seed/" tmp))
        (bare (expand-file-name "work/demo/.bare/" tmp))
        (worktree (expand-file-name "work/demo/feat/y-2/" tmp)))
    (make-directory seed t)
    (my/pr-folder-tests--git seed "init" "-q" "-b" "main")
    (my/pr-folder-tests--git seed "commit" "-q" "--allow-empty" "-m" "seed")
    (my/pr-folder-tests--git tmp "clone" "-q" "--bare" seed bare)
    (my/pr-folder-tests--git bare "remote" "set-url" "origin"
                             "git@github.com:TrilliantHealth/demo.git")
    (my/pr-folder-tests--git bare "worktree" "add" "-q" "-b" "feat/y#2" worktree)
    worktree))

(ert-deftest my/pr-folder-find-review-json-plain-checkout ()
  (my/pr-folder-tests--with-tree
   (lambda (tmp)
     (let ((default-directory (my/pr-folder-tests--plain-checkout tmp))
           (file (expand-file-name
                  "vaults/main/lemons/demo/prs/grant~x/z-attachments/grant~x.json" tmp)))
       (my/pr-folder-tests--write-review file default-directory)
       (my/pr-folder-find-review-json)
       (should (my/pr-folder-tests--visited-p file))))))

(ert-deftest my/pr-folder-find-review-json-wt-worktree ()
  (my/pr-folder-tests--with-tree
   (lambda (tmp)
     (let* ((default-directory (my/pr-folder-tests--wt-worktree tmp))
            (file (expand-file-name
                   "vaults/work/lemons/demo/prs/feat~y-2/z-attachments/feat~y-2.json" tmp)))
       (my/pr-folder-tests--write-review file default-directory)
       (my/pr-folder-find-review-json)
       (should (my/pr-folder-tests--visited-p file))))))

(ert-deftest my/pr-folder-find-review-json-directory-name ()
  "A linked worktree of a hidden checkout, as ~/.emacs.d has, uses its name."
  (my/pr-folder-tests--with-tree
   (lambda (tmp)
     (let* ((checkout (expand-file-name ".dotdemo/" tmp))
            (worktree (expand-file-name "work/dotdemo/grant-z/" tmp))
            (file (expand-file-name
                   "vaults/main/lemons/dotdemo/prs/grant~z/z-attachments/grant~z.json" tmp)))
       (make-directory checkout t)
       (my/pr-folder-tests--git checkout "init" "-q" "-b" "main")
       (my/pr-folder-tests--git checkout "commit" "-q" "--allow-empty" "-m" "seed")
       (my/pr-folder-tests--git checkout "remote" "add" "origin"
                                "git@github.com:me/minimal-dotdemo.git")
       (my/pr-folder-tests--git checkout "worktree" "add" "-q" "-b" "grant/z" worktree)
       (my/pr-folder-tests--write-review file checkout)
       (let ((default-directory worktree))
         (my/pr-folder-find-review-json))
       (should (my/pr-folder-tests--visited-p file))))))

(ert-deftest my/pr-folder-find-review-json-missing ()
  (my/pr-folder-tests--with-tree
   (lambda (tmp)
     (let* ((default-directory (my/pr-folder-tests--plain-checkout tmp))
            (message (cadr (should-error (my/pr-folder-find-review-json)
                                         :type 'user-error))))
       (dolist (repo '("demo" "demo-fork"))
         (should (string-search
                  (abbreviate-file-name
                   (expand-file-name
                    (format "vaults/main/lemons/%s/prs/grant~x/z-attachments/grant~x.json" repo)
                    tmp))
                  message)))))))

(ert-deftest my/pr-folder-find-review-json-no-root ()
  (my/pr-folder-tests--with-tree
   (lambda (tmp)
     (let ((default-directory (my/pr-folder-tests--plain-checkout tmp))
           (file (expand-file-name
                  "vaults/main/lemons/demo/prs/grant~x/z-attachments/grant~x.json" tmp)))
       (my/pr-folder-tests--write-review file nil)
       (should-error (my/pr-folder-find-review-json) :type 'user-error)
       (my/pr-folder-tests--write-review file (expand-file-name "gone/" tmp))
       (should-error (my/pr-folder-find-review-json) :type 'user-error)
       (should-not (my/pr-folder-tests--visited-p file))))))

(ert-deftest my/pr-folder-find-review-json-detached ()
  (my/pr-folder-tests--with-tree
   (lambda (tmp)
     (let ((default-directory (my/pr-folder-tests--wt-worktree tmp)))
       (my/pr-folder-tests--git default-directory "switch" "-q" "--detach")
       (should (equal (cadr (should-error (my/pr-folder-find-review-json)
                                          :type 'user-error))
                      "HEAD is not on a branch"))))))

(provide 'my-pr-folder-tests)
;;; my-pr-folder-tests.el ends here
