;;; 43-split-piece-credit.el --- DONE split pieces credit their parent -*- lexical-binding: t -*-

;; Loaded by test/oas-suites-test.el; uses helpers from test/test-helper.el.
;;
;; Marking a split piece (placeholder) DONE credits its unclocked effort to the
;; parent as a CLOCK entry plus a LOGBOOK note, so the work is not planned
;; again.  The parent is never closed automatically; the Review buffer flags a
;; task whose effort is all logged but which is still open.

(defmacro t43-with-agenda (now content &rest body)
  "Run BODY at NOW with CONTENT in a temporary agenda file bound to `file'."
  (declare (indent 2))
  `(let* ((test-fixed-now ,now)
          (dir (make-temp-file "oas-t43-" t))
          (file (expand-file-name "tasks.org" dir))
          (org-agenda-files (list file))
          (org-id-locations nil)
          (org-id-files nil)
          (org-auto-scheduler-lease-file (expand-file-name "lease.el" dir))
          (org-auto-scheduler-change-log-enabled nil)
          (org-auto-scheduler-silent-mode t)
          (org-auto-scheduler-sync-caldav nil)
          (org-auto-scheduler-preserve-today-scheduled t)
          (org-auto-scheduler-start-time "09:00")
          (org-auto-scheduler-end-time "12:00")
          (org-auto-scheduler-split-min-chunk 30)
          (org-auto-scheduler-task-gap 0)
          (org-auto-scheduler-excluded-days nil)
          (inhibit-message t))
     (dolist (f (directory-files oas-test-state-dir t "\\`org-auto-scheduler-"))
       (delete-file f))
     (setq org-auto-scheduler--saved-review-decisions nil
           org-auto-scheduler--deadline-risks nil)
     (with-temp-file file (insert ,content))
     (unwind-protect
         (progn
           (org-id-update-id-locations (list file))
           ,@body)
       (when (get-file-buffer file)
         (with-current-buffer (get-file-buffer file)
           (set-buffer-modified-p nil)
           (kill-buffer)))
       (delete-directory dir t))))

(defun t43-run (&optional preview)
  "Schedule the test agenda, optionally as a PREVIEW."
  (let ((org-auto-scheduler--current-run-type 'background-sync)
        (org-auto-scheduler--run-start-time (current-time))
        (org-auto-scheduler--preview-mode preview))
    (org-auto-scheduler-schedule-tasks)))

(defun t43-parent-logbook (file)
  "Return the LOGBOOK body of the Blocker heading in FILE."
  (with-current-buffer (find-file-noselect file)
    (goto-char (point-min))
    (re-search-forward "^\\*\\* [A-Z]+ Blocker")
    (let ((end (save-excursion (or (outline-next-heading) (point-max)))))
      (if (re-search-forward ":LOGBOOK:\n\\(\\(?:.*\n\\)*?\\)[ \t]*:END:" end t)
          (match-string 1)
        ""))))

(defun t43-parent-marker (file)
  "Return a marker on the Blocker heading in FILE."
  (with-current-buffer (find-file-noselect file)
    (goto-char (point-min))
    (re-search-forward "^\\*\\* [A-Z]+ Blocker")
    (org-back-to-heading t)
    (point-marker)))

(defun t43-parent-state (file)
  "Return the TODO state of the Blocker heading in FILE."
  (org-with-point-at (t43-parent-marker file) (org-get-todo-state)))

(defun t43-tasks (part1-state &optional part1-planning part1-logbook)
  "Return the fixture with Part 1 in PART1-STATE.
PART1-PLANNING replaces its planning line; PART1-LOGBOOK follows its drawer."
  (concat
   "* Tasks\n"
   "** TODO Blocker :SPLITTABLE:AUTOSCH:\n"
   "SCHEDULED: <2026-01-05 Mon 09:00-12:00>\n"
   ":PROPERTIES:\n:Effort: 7:00\n:ID: blocker-id\n:AUTOSCH_SCHEDULED: t\n:END:\n"
   "*** " part1-state " Blocker (Remaining) Part 1 :AUTOSCH_PLACEHOLDER:\n"
   (or part1-planning "SCHEDULED: <2026-01-06 Tue 09:00-12:00>\n")
   ":PROPERTIES:\n:AUTOSCH_SCHEDULED: t\n:AUTOSCH_ORIGIN_ID: blocker-id\n"
   ":AUTOSCH_PLACEHOLDER: t\n:AUTOSCH_PART_NUM: 1\n:Effort: 3:00\n:ID: blocker-part-1\n:END:\n"
   (or part1-logbook "")
   "*** TODO Blocker (Remaining) Part 2 :AUTOSCH_PLACEHOLDER:\n"
   "SCHEDULED: <2026-01-07 Wed 09:00-10:00>\n"
   ":PROPERTIES:\n:AUTOSCH_SCHEDULED: t\n:AUTOSCH_ORIGIN_ID: blocker-id\n"
   ":AUTOSCH_PLACEHOLDER: t\n:AUTOSCH_PART_NUM: 2\n:Effort: 1:00\n:ID: blocker-part-2\n:END:\n"))

(defconst t43-after-week (encode-time 0 0 8 8 1 2026)
  "Thursday morning, after both pieces' slots.")

;;; 1. Unclocked DONE piece: full effort credited on its planned slot.
(t43-with-agenda t43-after-week
    (t43-tasks "DONE" "CLOSED: [2026-01-06 Tue 12:30] SCHEDULED: <2026-01-06 Tue 09:00-12:00>\n")
  (org-auto-scheduler-cleanup-placeholders)
  (let ((lb (t43-parent-logbook file)))
    (assert-true (string-match-p
                  "CLOCK: \\[2026-01-06 Tue 09:00\\]--\\[2026-01-06 Tue 12:00\\] =>  3:00\n" lb)
                 (format "Unclocked DONE piece adds a CLOCK for its slot (logbook %S)" lb))
    (assert-true (string-match-p
                  "=>  3:00\n *- Credited split piece \"Blocker (Remaining) Part 1\" (3:00, not clocked) marked DONE \\[2026-01-06 Tue 12:30\\]"
                  lb)
                 (format "Credit note follows the CLOCK line (logbook %S)" lb)))
  (assert-equal (t43-parent-state file) "TODO" "Crediting a piece leaves the parent TODO")
  (assert-equal (org-auto-scheduler-get-clocked-time (t43-parent-marker file)) 180
                "Credited minutes count as logged time on the parent")
  (with-current-buffer (find-file-noselect file)
    (goto-char (point-min))
    (assert-true (not (re-search-forward "^\\*\\*\\* .*Part 1" nil t)) "DONE piece is removed")
    (goto-char (point-min))
    (assert-true (re-search-forward "^\\*\\*\\* TODO Blocker (Remaining) Part 2" nil t)
                 "Unfinished piece is kept")))

;;; 2. Partly clocked piece: only the difference is credited, after the real clock.
(t43-with-agenda t43-after-week
    (t43-tasks "DONE" "CLOSED: [2026-01-06 Tue 12:30] SCHEDULED: <2026-01-06 Tue 09:00-12:00>\n"
                              ":LOGBOOK:\nCLOCK: [2026-01-06 Tue 09:00]--[2026-01-06 Tue 10:15] =>  1:15\n:END:\n")
  (org-auto-scheduler-cleanup-placeholders)
  (let ((lb (t43-parent-logbook file)))
    (assert-true (string-match-p "CLOCK: \\[2026-01-06 Tue 09:00\\]--\\[2026-01-06 Tue 10:15\\] =>  1:15" lb)
                 "Real clock moves to the parent")
    (assert-true (string-match-p "CLOCK: \\[2026-01-06 Tue 10:15\\]--\\[2026-01-06 Tue 12:00\\] =>  1:45" lb)
                 (format "Credit starts where real clocking stopped (logbook %S)" lb))
    (assert-true (string-match-p "(1:45, not clocked)" lb) "Note shows the credited minutes"))
  (assert-equal (org-auto-scheduler-get-clocked-time (t43-parent-marker file)) 180
                "Real plus credited time equals the piece's effort"))

;;; 3. Fully clocked piece: no made-up entry and no note.
(t43-with-agenda t43-after-week
    (t43-tasks "DONE" "CLOSED: [2026-01-06 Tue 12:30] SCHEDULED: <2026-01-06 Tue 09:00-12:00>\n"
                              ":LOGBOOK:\nCLOCK: [2026-01-06 Tue 09:00]--[2026-01-06 Tue 12:20] =>  3:20\n:END:\n")
  (org-auto-scheduler-cleanup-placeholders)
  (let ((lb (t43-parent-logbook file)))
    (assert-true (and (string-match-p "=>  3:20" lb)
                      (not (string-match-p "Credited" lb))
                      (= 1 (with-temp-buffer (insert lb) (count-matches "CLOCK:" (point-min) (point-max)))))
                 (format "Fully clocked piece adds no credit (logbook %S)" lb))))

;;; 4. Piece finished before its slot: the credit never shows future time.
(t43-with-agenda (encode-time 0 0 8 5 1 2026)
    (t43-tasks "DONE" "CLOSED: [2026-01-05 Mon 07:30] SCHEDULED: <2026-01-06 Tue 09:00-12:00>\n")
  (org-auto-scheduler-cleanup-placeholders)
  (let ((lb (t43-parent-logbook file)))
    (assert-true (string-match-p "CLOCK: \\[2026-01-05 Mon 04:30\\]--\\[2026-01-05 Mon 07:30\\] =>  3:00" lb)
                 (format "Early credit ends when the piece was marked DONE (logbook %S)" lb))))

;;; 4b. Without a CLOSED timestamp, the cleanup time is the DONE time.
(t43-with-agenda (encode-time 0 0 8 5 1 2026)
    (t43-tasks "DONE")
  (org-auto-scheduler-cleanup-placeholders)
  (let ((lb (t43-parent-logbook file)))
    (assert-true (string-match-p "CLOCK: \\[2026-01-05 Mon 05:00\\]--\\[2026-01-05 Mon 08:00\\] =>  3:00" lb)
                 (format "Credit without CLOSED ends at cleanup time (logbook %S)" lb))))

;;; 5. The credited work is not planned again.
(t43-with-agenda t43-after-week
    (t43-tasks "DONE" "CLOSED: [2026-01-06 Tue 12:30] SCHEDULED: <2026-01-06 Tue 09:00-12:00>\n")
  ;; A live run cleans up the DONE piece first (previews never write files).
  (let ((org-auto-scheduler-max-days-to-check 14))
    (t43-run))
  (let ((planned 0))
    (dolist (entry org-auto-scheduler-completed-tasks)
      (when (and (or (equal (nth 0 entry) "blocker-id")
                     (equal (plist-get (nthcdr 11 entry) :origin-id) "blocker-id"))
                 (nth 1 entry) (nth 2 entry)
                 (not (memq (nth 9 entry) '(:failed :blocked :skipped))))
        (setq planned (+ planned (round (/ (float-time (time-subtract (nth 2 entry) (nth 1 entry))) 60))))))
    (assert-equal planned 240 "Only effort minus the credit (7:00 - 3:00) is planned")))

;;; 6. Review flags a task whose effort is all logged but which is still open.
(t43-with-agenda t43-after-week
    (concat "* Tasks\n** TODO Blocker :AUTOSCH:\n:PROPERTIES:\n:Effort: 1:00\n:ID: blocker-id\n:END:\n"
            ":LOGBOOK:\nCLOCK: [2026-01-06 Tue 09:00]--[2026-01-06 Tue 10:10] =>  1:10\n:END:\n")
  (require 'org-auto-scheduler-review)
  (let* ((m (t43-parent-marker file))
         (warnings (org-auto-scheduler--check-task-warnings
                    (list "blocker-id" nil nil '("AUTOSCH") t "Blocker" nil m 0 nil nil) m)))
    (assert-true (cl-some (lambda (w) (string-match-p "All effort logged (1:10 of 1:00), task still open" w))
                          warnings)
                 (format "Open task with all effort logged is flagged (%S)" warnings))
    (org-with-point-at m (let ((org-log-done nil)) (org-todo "DONE")))
    (assert-true (not (cl-some (lambda (w) (string-match-p "All effort logged" w))
                               (org-auto-scheduler--check-task-warnings
                                (list "blocker-id" nil nil '("AUTOSCH") t "Blocker" nil m 0 nil nil) m)))
                 "DONE task is not flagged")))

;;; 7. BLOCKED dependents name the blocker whose effort did not fit.
(t43-with-agenda (encode-time 0 0 8 5 1 2026)
    (concat "* Tasks\n** TODO Blocker :SPLITTABLE:AUTOSCH:\n:PROPERTIES:\n:Effort: 20:00\n:ID: blocker-id\n:END:\n"
            "** TODO Dependent :AUTOSCH:\n:PROPERTIES:\n:Effort: 0:30\n:ID: dependent-id\n:BLOCKER: blocker-id\n:END:\n")
  (let ((org-auto-scheduler-max-days-to-check 1))
    (t43-run t))
  (let ((trace (gethash "dependent-id" org-auto-scheduler--placement-traces)))
    (assert-true (string-match-p "Blocker 'Blocker' has [0-9]+:[0-9]+ left that doesn't fit within 1 day\\'"
                                 (or (plist-get trace :reason) ""))
                 (format "BLOCKED reason names the unfit blocker (%S)" (plist-get trace :reason)))))

;;; 8. A dependent of a clocked-in, overrunning blocker starts no earlier than
;;; now + remaining effort (at least 10 minutes).  Clocked 1:30 at 14:30.
(dolist (case '(("1:00" "14:40") ("2:00" "15:00")))
  (dolist (preview '(nil t))
    (t43-with-agenda (encode-time 0 30 14 5 1 2026)
        (concat "* Tasks\n** TODO Blocker A :AUTOSCH:\nSCHEDULED: <2026-01-05 Mon 13:00-14:00>\n"
                ":PROPERTIES:\n:Effort: " (car case) "\n:ID: a-id\n:AUTOSCH_SCHEDULED: t\n:END:\n"
                "** TODO Dependent B :AUTOSCH:\n:PROPERTIES:\n:Effort: 0:30\n:ID: b-id\n:BLOCKER: a-id\n:END:\n")
      (let ((org-auto-scheduler-end-time "17:00"))
        (with-current-buffer (find-file-noselect file)
          (goto-char (point-min))
          (re-search-forward "Blocker A")
          (org-clock-in nil (encode-time 0 0 13 5 1 2026)))
        (unwind-protect
            (progn
              (t43-run preview)
              (let ((b (assoc "b-id" org-auto-scheduler-completed-tasks)))
                ;; Learned effort multipliers can lengthen the estimate, so
                ;; check the floor rather than an exact start.
                (assert-true (and (nth 1 b)
                                  (not (string< (format-time-string "%H:%M" (nth 1 b)) (cadr case))))
                             (format "Effort %s, %s: dependent starts at or after %s (got %s)"
                                     (car case) (if preview "preview" "live") (cadr case)
                                     (and (nth 1 b) (format-time-string "%H:%M" (nth 1 b)))))))
          (ignore-errors (org-clock-out nil t)))))))

;;; 43-split-piece-credit.el ends here
