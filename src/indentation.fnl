;; This contains heuristic-based functionality which can indent Fennel code
;; without fully parsing it. This can be useful in text editors when you can't
;; always guarantee that the contents are well-formed; they could be in the
;; middle of being edited.
;; Roughly the strategy is to find whether the current line is part of a table,
;; a "body" special form call, a regular function call, or none of the above.
;; Each of these are indented differently. Unfortunately this strategy doesn't
;; do great when multi-line strings interact with strings that have parens in
;; them; it's a heuristic, but for better accuracy a full parser is needed.
;;
;; Examples:
;;
;; (local table-type {:a 1
;;                    :b 2
;;                    :c 3})
;;
;; (when body-type?
;;   (print "This form is indented in body type."))
;;
;; (local regular-call (this-is indented-as
;;                              a-regular "function call"))
;;
;; "this is none of the above."

(local config (require :config))
(local classify (require :classify))

(fn line-pos [line pos]
  (let [line (line:sub 1 pos)]
    (case _G.utf8
      {: len}
      (len line)
      ;; at least handle the most common case under old lua
      _
      (length (line:gsub "λ" "l")))))

(fn count-backslashes [line pos count]
  (if (= (line:sub pos pos) "\\")
      (count-backslashes line (- pos 1) (+ count 1))
      count))

(fn identify-line [line pos stack]
  "For the given line, identify the kind of form it opens, if any.
Returns nil if the given line doesn't open any form; in that case the caller
should continue looking to previous lines."
  (let [closers {")" "(" "]" "[" "}" "{" "\"" "\""}
        char (line:sub pos pos)
        looking-for (. stack (length stack))
        continue #(identify-line line (- pos 1) stack)]
    (if (= 0 pos)
        nil
        (= 1 (math.fmod (count-backslashes line (- pos 1) 0) 2))
        (continue)
        ;; if we find the delimiter we're looking for, stop looking
        (= looking-for char)
        (do
          (table.remove stack)
          (continue))
        ;; if we find a new form, start looking for the delimiter that begins it
        (and (. closers char) ;; (unless we're already in a string)
             (not= looking-for "\""))
        (do
          (table.insert stack (. closers char))
          (continue))
        ;; if we're looking for a delimiter, skip everything till we find it
        looking-for
        (continue)
        ;; if we hit an opening table char, we're in a table!
        (or (= "[" char) (= "{" char))
        (values :table (line-pos line pos))
        ;; if we hit an open paren, we're in a call!
        (= "(" char)
        (values :call (line-pos line pos) line)
        :else
        (continue))))

(fn symbol-at [line pos]
  (: (line:sub pos) :match "[^%s]+"))

(fn remove-comment [line in-string? pos]
  (if (< (length line) pos)
      line
      (= (line:sub pos pos) "\"")
      (remove-comment line (not in-string?) (+ pos 1))
      (and (= (line:sub pos pos) ";") (not in-string?))
      (line:sub 1 (- pos 1))
      ;; could hit false positives in multi-line strings
      (remove-comment line in-string? (+ pos 1))))

(fn identify-indent-type [lines last stack classifier]
  "Distinguish between forms that are part of a table vs a function call.
This function iterates backwards thru a table of lines to find where the current
form begins. Also returns details about the position in the line."
  (let [line (remove-comment (or (. lines last) "") false 1)]
    (case (identify-line line (length line) stack)
      (:table pos) (values :table pos)
      (:call pos) (let [callee-name (symbol-at line (+ pos 1))]
                    (if (classify.body? classifier callee-name)
                        (values :body-special (- pos 1))
                        (classify.one-per-line? classifier callee-name)
                        (values :aligned-special (- pos 1) callee-name)
                        (values :call (- pos 1) callee-name)))
      _ (if (< 1 last)
            (identify-indent-type lines (- last 1) stack classifier)))))

(fn indentation [lines prev-line-num classifier]
  "Return indentation for a line, given a table of lines and a number offset.
The prev-line-num indicates the line previous to the current line, which will be
looked up in the table of lines. Returns the column number to indent to."
  ;; three kinds of indentation:
  (case (identify-indent-type lines prev-line-num [] classifier)
    (:table opening) opening
    (:body-special prev-indent) (+ prev-indent classifier.indent)
    (:aligned-special prev-indent function-name)
    (+ prev-indent (length function-name) 2)
    (:call prev-indent function-name) (+ prev-indent
                                         (if classifier.align-calls?
                                             (+ (length function-name) 2)
                                             classifier.indent))
    _ 0))

(fn indent-line [line lines prev-line-num classifier]
  (let [without-indentation (line:match "[^%s]+.*")]
    (if without-indentation
        (.. (: " " :rep (indentation lines prev-line-num classifier))
            without-indentation)
        "")))

(fn indent [code ?settings]
  "Reformat an entire block of code."
  (let [settings (or ?settings {})
        classifier (classify.build settings)
        lines []
        ;; Appending a newline makes the final line match even when the input
        ;; doesn't end with one, instead of silently dropping it.
        padded (.. code "\n")]
    (each [line (padded:gmatch "([^\n]*)\n")]
      (table.insert lines (indent-line line lines (length lines) classifier)))
    (let [result (table.concat lines "\n")
          result (if (= false settings.trailing-newline?)
                     (result:gsub "\n$" "")
                     result)]
      (values result (not= result code)))))

(fn indent-file [filename ?options]
  (let [options (or ?options {})
        settings (or options.settings (config.resolve filename options))
        (f err) (if (= filename "-")
                    (values io.stdin nil)
                    (io.open filename :r))]
    (when (not f)
      (error (or err (.. "cannot read " filename)) 0))
    (let [contents (f:read :*all)]
      (when (not= f io.stdin)
        (f:close))
      (indent contents settings))))

{: indent : indent-file : indentation}
