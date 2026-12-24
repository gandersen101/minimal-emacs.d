;;; pre-early-init.el --- Early preferences -*- no-byte-compile: t; lexical-binding: t; -*-

;; enable ui elements
;; (setq minimal-emacs-ui-features '(context-menu tool-bar menu-bar dialogs tooltips))

;;; Reducing clutter in ~/.emacs.d by redirecting files to ~/.emacs.d/var/
;; NOTE: This must be placed in 'pre-early-init.el'.
(setq user-emacs-directory (expand-file-name "var/" minimal-emacs-user-directory))
(setq package-user-dir (expand-file-name "elpa" user-emacs-directory))
