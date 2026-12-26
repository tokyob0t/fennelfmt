(local fennel (require :fennel))

(set debug.traceback fennel.traceback)

(local config (require :config))
(local diff (require :diff))
(local {: format-file : version} (require :fennelfmt))
(local {: indent-file} (require :indentation))

(fn help []
  (print "Usage: fennelfmt [--no-comments] [--diff|--fix|--check] FILENAME...")
  (print "       fennelfmt [--no-comments] --indent FILENAME")
  (print "       fennelfmt [--fix-indent|--check-indent] FILENAME...")
  (print "       fennelfmt --print-config [FILENAME]")
  (print "")
  (print "With --fix, --check, or --diff, multiple files can be specified.")
  (print "With --fix, formats all the files in-place;")
  (print "with --check, only checks if all the files are formatted and exits")
  (print "non-zero if any file needs formatting;")
  (print "with --diff, prints a unified diff and exits non-zero if any file")
  (print "needs formatting;")
  (print "otherwise prints the formatted file to stdout.")
  (print "")
  (print "Configuration is read from the nearest .fennelfmt.json or from")
  (print "$FENNELFMT_CONFIG. Use --config PATH to select a file explicitly.")
  (print "")
  (print "Use - or --stdin to read from standard input.")
  (print "")
  (print "The --indent family only fixes indentation, using heuristics instead")
  (print "of a full parser, which is useful for incomplete code in editors.")
  (print "")
  (print "  --no-comments   strip comments")
  (print "  --diff          print a unified diff instead of rewriting files")
  (print "  --stdin         read from standard input")
  (print "  --quiet         suppress \"Not formatted\" messages")
  (print "  --config PATH   use PATH instead of searching for a config file")
  (print "  --no-config     ignore all config files")
  (print "  --print-config  print the effective configuration and exit")
  (print "  --version       print the version")
  (print "  -h, --help      print this help"))

(local options {})

(var mode :format)
(local filenames [])
(var config-path nil)
(var no-config? false)
(var print-config? false)
(var show-help? false)
(var show-version? false)
(var stdin? false)
(var quiet? false)

(fn usage-error [message]
  (io.stderr:write (.. "fennelfmt: " message "\n\n"))
  (help)
  (os.exit 1))

(fn set-mode [new-mode]
  (when (not= :format mode)
    (usage-error (.. "only one of --fix, --check, --diff, --indent, "
                     "--fix-indent, and --check-indent can be given")))
  (set mode new-mode))

(var i 1)

(while (<= i (length arg))
  (let [a (. arg i)]
    (if (= a "--no-comments")
        (set options.no-comments true)
        (= a "--config")
        (let [path (. arg (+ i 1))]
          (if path
              (do
                (set config-path path)
                (set i (+ i 1)))
              (usage-error "--config requires a path")))
        (= a "--no-config")
        (set no-config? true)
        (= a "--print-config")
        (set print-config? true)
        (= a "--stdin")
        (set stdin? true)
        (= a "--quiet")
        (set quiet? true)
        (= a "--fix")
        (set-mode :fix)
        (= a "--check")
        (set-mode :check)
        (= a "--diff")
        (set-mode :diff)
        (= a "--indent")
        (set-mode :indent)
        (= a "--fix-indent")
        (set-mode :fix-indent)
        (= a "--check-indent")
        (set-mode :check-indent)
        (= a "--version")
        (set show-version? true)
        (or (= a "--help") (= a "-h") (= a "-?"))
        (set show-help? true)
        (= a "--")
        (do
          (set i (+ i 1))
          (while (<= i (length arg))
            (table.insert filenames (. arg i))
            (set i (+ i 1)))
          (set i (- i 1)))
        (if (and (< 1 (length a)) (= "-" (a:sub 1 1)))
            (usage-error (.. "unknown option " a))
            (table.insert filenames a))))
  (set i (+ i 1)))

(when config-path
  (set options.config config-path))

(when no-config?
  (set options.no-config true))

(when stdin?
  (when (< 0 (length filenames))
    (usage-error "--stdin cannot be combined with filenames"))
  (table.insert filenames "-"))

(fn display-name [filename]
  (if (= filename "-") "stdin" filename))

(fn check-file [filename f]
  (if (select 2 (f filename options))
      (do
        (when (not quiet?)
          (io.stderr:write (string.format "Not formatted: %s\n"
                                          (display-name filename))))
        false)
      true))

(fn check-files [filenames f]
  (-> (accumulate [ok? true _ filename (ipairs filenames)]
        (and (check-file filename f) ok?))
      (#(if $ 0 1))
      (os.exit)))

(fn fix [filename f]
  (let [(new changed?) (f filename options)]
    (when changed? ; prevent unnecessary writes
      (let [(file err) (io.open filename :w)]
        (when (not file)
          (error (or err (.. "cannot write " filename)) 0))
        (file:write new)
        (file:close)))))

(fn check-writable [filenames]
  (each [_ filename (ipairs filenames)]
    (when (= filename "-")
      (error "cannot write to stdin" 0))))

(fn diff-files [filenames]
  (var changed? false)
  (each [_ filename (ipairs filenames)]
    (let [(formatted file-changed? original) (format-file filename options)]
      (when file-changed?
        (set changed? true)
        (io.stdout:write (diff.unified original formatted
                                       (display-name filename))))))
  (os.exit (if changed? 1 0)))

(fn format-file-to-stdout [filename]
  (io.stdout:write (pick-values 1 (format-file filename options))))

(fn main []
  (if show-help?
      (do
        (help)
        (os.exit 0))
      show-version?
      (do
        (print (.. "fennelfmt version " version))
        (os.exit 0))
      print-config?
      (do
        (print (config.describe (or (. filenames 1) ".") options))
        (os.exit 0))
      (do
        (when (= 0 (length filenames))
          (usage-error "no filenames given"))
        (case mode
          :fix (do
                 (check-writable filenames)
                 (each [_ filename (ipairs filenames)]
                   (fix filename format-file)))
          :check (check-files filenames format-file)
          :diff (diff-files filenames)
          :indent (do
                    (when (not= 1 (length filenames))
                      (usage-error "--indent takes exactly one filename"))
                    (io.stdout:write (pick-values 1
                                                  (indent-file (. filenames 1)
                                                               options))))
          :fix-indent (do
                        (check-writable filenames)
                        (each [_ filename (ipairs filenames)]
                          (fix filename indent-file)))
          :check-indent (check-files filenames indent-file)
          _ (do
              (when (not= 1 (length filenames))
                (usage-error "expected exactly one filename"))
              (format-file-to-stdout (. filenames 1)))))))

(let [(ok? err) (pcall main)]
  (when (not ok?)
    (io.stderr:write (.. "fennelfmt: " (tostring err) "\n"))
    (os.exit 1)))
