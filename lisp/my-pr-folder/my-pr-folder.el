;;; my-pr-folder.el --- Find the vault PR folder of a git branch -*- lexical-binding: t; -*-

;;; Commentary:
;; Lemons keep the docs of each pull request in a PR folder in a vault:
;;
;;   VAULT/lemons/REPO/prs/BRANCH/BRANCH.md                  the summary
;;   VAULT/lemons/REPO/prs/BRANCH/z-attachments/BRANCH.json  the diff-review JSON
;;
;; - VAULT is `my/pr-folder-work-vault' when the origin remote is in the
;;   `my/pr-folder-work-owner' GitHub organization, else
;;   `my/pr-folder-main-vault'.
;; - REPO is the name of the repository without its owner.  A fork and its
;;   upstream share one folder.  See `my/pr-folder-repo-names'.
;; - BRANCH is the branch name, with each "/" replaced by "~", and each "#",
;;   "|", "<", ">", "\"" and "]" replaced by "-".
;;
;; `my/pr-folder-find-review-json' visits the diff-review JSON of the
;; current branch.  The JSON is outside the repository, so the reviewer sets
;; its "root" key to the main worktree of the repository.
;;
;; Run the tests from the root of this configuration:
;;
;;   emacs --batch -Q --init-directory="$(mktemp -d)" -L lisp/my-pr-folder \
;;     -l my-pr-folder-tests -f ert-run-tests-batch-and-exit

;;; Code:

(require 'seq)
(require 'subr-x)

(defgroup my/pr-folder nil
  "Find the vault PR folder of a git branch."
  :group 'tools)

(defcustom my/pr-folder-main-vault "~/vaults/main/"
  "The vault of the PR folders of a repository outside the work organization."
  :type 'directory)

(defcustom my/pr-folder-work-vault "~/vaults/trilliant-health/"
  "The vault of the PR folders of a repository in the work organization."
  :type 'directory)

(defcustom my/pr-folder-work-owner "TrilliantHealth"
  "The GitHub organization of work repositories.
A repository is a work repository when its origin remote is in this
organization."
  :type 'string)

(defun my/pr-folder-branch-name (branch)
  "Return the name of the PR folder of BRANCH.
Each \"/\" becomes \"~\".  Git does not allow \"~\" in a branch name, so
each \"~\" in a folder name was a \"/\".  Each \"#\", \"|\", \"<\", \">\",
\"\\\"\" and \"]\" becomes \"-\": git allows them in a branch name, but
Obsidian does not allow them in a file name or a link."
  (replace-regexp-in-string "[]#|<>\"]" "-" (string-replace "/" "~" branch)))

(defun my/pr-folder-remote-repo (url)
  "Return (OWNER . NAME) of the repository at remote URL, or nil.
URL has a form such as git@HOST:OWNER/NAME.git or https://HOST/OWNER/NAME."
  (when (string-match "\\([^/:]+\\)/\\([^/:]+?\\)\\(?:\\.git\\)?/?\\'" url)
    (cons (match-string 1 url) (match-string 2 url))))

(defun my/pr-folder-repo-names (remote-urls git-common-dir)
  "Return the names that the PR folders of a repository can have, in order.
First come the names of the repositories at REMOTE-URLS, without their
owners.  Last comes the name of the directory that holds GIT-COMMON-DIR,
without a leading \".\": REPO for a `wt' repository at ~/work/REPO/.bare,
and the checkout for a plain repository.  Lemons have used the second
name when the two differ, for example emacs.d for minimal-emacs.d.
Obsidian does not show a folder whose name starts with \".\"."
  (seq-uniq
   `(,@(delq nil (mapcar (lambda (url) (cdr (my/pr-folder-remote-repo url)))
                         remote-urls))
     ,(string-remove-prefix
       "." (file-name-nondirectory
            (directory-file-name
             (file-name-directory (directory-file-name git-common-dir))))))))

(defun my/pr-folder-review-json (vault repo branch)
  "Return the diff-review JSON of BRANCH, in the PR folder of REPO in VAULT."
  (let ((name (my/pr-folder-branch-name branch)))
    (expand-file-name (file-name-concat "lemons" repo "prs" name "z-attachments"
                                        (concat name ".json"))
                      vault)))

(defun my/pr-folder--git (&rest args)
  "Return the trimmed output of git with ARGS, or nil when git fails."
  (with-temp-buffer
    (when (zerop (apply #'process-file "git" nil '(t nil) nil args))
      (string-trim (buffer-string)))))

(defun my/pr-folder--review-root (file)
  "Return the root that the review in FILE names, or nil."
  (with-temp-buffer
    (insert-file-contents file)
    (let ((root (gethash "root" (json-parse-buffer))))
      (and (stringp root) root))))

(defun my/pr-folder-find-review-json ()
  "Visit the diff-review JSON of the current branch, from its vault PR folder.
When no JSON exists, show each path that the command looked for.

The command refuses a JSON with no \"root\" that exists.  Without one,
diff-review takes the repository that holds the JSON as the root.  The
main vault is a git repository, so the review would show its changes."
  (interactive)
  (let* ((common-dir (or (my/pr-folder--git "rev-parse" "--path-format=absolute"
                                            "--git-common-dir")
                         (user-error "Not in a git repository")))
         (branch (or (my/pr-folder--git "symbolic-ref" "--quiet" "--short" "HEAD")
                     (user-error "HEAD is not on a branch")))
         (origin (my/pr-folder--git "remote" "get-url" "origin"))
         (owner (car (and origin (my/pr-folder-remote-repo origin))))
         (vault (if (and owner (string-equal-ignore-case owner my/pr-folder-work-owner))
                    my/pr-folder-work-vault
                  my/pr-folder-main-vault))
         (files (mapcar (lambda (repo) (my/pr-folder-review-json vault repo branch))
                        (my/pr-folder-repo-names
                         (delq nil (list (my/pr-folder--git "remote" "get-url" "upstream")
                                         origin))
                         common-dir)))
         (file (or (seq-find #'file-exists-p files)
                   (user-error "No review JSON for %s at:\n%s" branch
                               (mapconcat (lambda (file)
                                            (concat "  " (abbreviate-file-name file)))
                                          files "\n"))))
         (root (my/pr-folder--review-root file)))
    (unless (and root (file-directory-p (expand-file-name root)))
      (user-error "The review JSON names no root directory that exists: %s"
                  (abbreviate-file-name file)))
    (find-file file)))

(provide 'my-pr-folder)
;;; my-pr-folder.el ends here
