(local fmt (require :fennelfmt))
(local fennel (require :fennel))
(local config (require :config))
(local diff (require :diff))
(local indent (require :indentation))

(local cases [:top
              :table
              :call
              :comprehension
              :body
              :misc
              :semicolon
              :match
              :binding
              :comment
              :sugar
              :skip
              :macro
              :if
              :lambda])

(var pass 0)

(fn read [filename]
  (let [f (assert (io.open filename :r))
        contents (f:read :*all)]
    (f:close)
    contents))

(fn write-file [filename contents]
  (with-open [f (assert (io.open filename :w))]
    (f:write contents)))

(local failures [])

(fn check [name ok?]
  (if ok?
      (set pass (+ pass 1))
      (do
        (table.insert failures name)
        (print :FAIL name))))

(fn failed [name filename actual]
  (table.insert failures name)
  (print :FAIL name)
  (let [p (io.popen (string.format "diff -u %s -" filename) :w)]
    (p:write actual)
    (p:close))
  (print "\n"))

;; Run a shell command and return its combined output and exit code.
(fn run [command]
  (let [outfile (os.tmpname)
        (ok how code) (os.execute (.. command " > '" outfile "' 2>&1"))
        code (if (= :number (type ok))
                 ok
                 (or code (if ok 0 1)))
        out (read outfile)]
    (os.remove outfile)
    (values out code)))

(fn tmpfile [contents]
  (let [filename (os.tmpname)]
    (write-file filename contents)
    filename))

(fn tmpdir []
  (let [filename (os.tmpname)]
    (os.remove filename)
    (let [(ok?) (os.execute (.. "mkdir -p '" filename "'"))]
      (assert ok?)
      filename)))

(fn write-into [dir name contents]
  (let [filename (.. dir "/" name)]
    (write-file filename contents)
    filename))

(fn cli-tests []
  (let [clean (tmpfile "(foo bar)\n")
        dirty (tmpfile "(foo   bar)\n")
        unindented (tmpfile "(foo\n1)\n(bar\n  baz)")
        empty (tmpfile "")
        indent-out (tmpfile "(foo bar)\n")]
    (let [(out code) (run (.. "./fennelfmt --no-config --check " clean))]
      (check :cli/check-clean (= 0 code)))
    (let [(out code) (run (.. "./fennelfmt --no-config --check " dirty))]
      (check :cli/check-dirty
             (and (= 1 code) (not= nil (out:find "Not formatted" 1 true)))))
    (let [(out code) (run (.. "./fennelfmt --no-config --check-indent "
                              unindented))]
      (check :cli/check-indent-dirty (= 1 code)))
    (let [(out code) (run (.. "./fennelfmt --no-config --indent " indent-out))]
      (check :cli/indent-exact (and (= 0 code) (= out "(foo bar)\n"))))
    (let [(out code) (run (.. "./fennelfmt --no-config --indent " unindented))]
      (check :cli/indent-final-line
             (and (= 0 code) (not= nil (out:find "baz)" 1 true)))))
    (let [(out code) (run (.. "./fennelfmt --no-config --fix-indent "
                              unindented))]
      (check :cli/fix-indent-final-line
             (and (= 0 code)
                  (not= nil (: (read unindented) :find "baz)" 1 true)))))
    (let [(out code) (run (.. "./fennelfmt --no-config --check " empty))]
      (check :cli/check-empty (= 0 code)))
    (run (.. "./fennelfmt --no-config --fix " empty))
    (check :cli/fix-empty (= "" (read empty))))
  (let [(out code) (run "./fennelfmt --help")]
    (check :cli/help (and (= 0 code) (not= nil (out:find "--indent" 1 true)))))
  (let [(out code) (run "./fennelfmt --version")]
    (check :cli/version (and (= 0 code)
                             (not= nil
                                   (out:find (.. "fennelfmt version "
                                                 fmt.version)
                                             1 true))))))

(fn config-tests []
  (let [root (tmpdir)
        sub (.. root "/sub")
        long "(print (some-function with-three arguments here to test wrapping behavior ok fine))\n"]
    (os.execute (.. "mkdir -p '" sub "'"))
    (write-into root ".fennelfmt.json" "{\"line-length\": 100}\n")
    (write-into sub ".fennelfmt.json" "{\"line-length\": 60}\n")
    (write-into sub "x.fnl" "(foo bar)\n")
    (write-into root "long.fnl" long)
    ;; Nearest config wins; discovery walks up to the parent.
    (let [(settings _ path) (config.resolve (.. sub "/x.fnl") {})]
      (check :config/nearest-wins (= 60 settings.line-length))
      (check :config/nearest-path (= path (.. sub "/.fennelfmt.json"))))
    (let [(settings _ path) (config.resolve (.. root "/y.fnl") {})]
      (check :config/parent-found
             (and (= 100 settings.line-length)
                  (= path (.. root "/.fennelfmt.json")))))
    (let [(settings _ path) (config.resolve (.. sub "/x.fnl") {:no-config true})]
      (check :config/no-config (and (= 80 settings.line-length) (= nil path))))
    (let [(settings _ path) (config.resolve (.. sub "/x.fnl")
                                            {:config (.. root "/.fennelfmt.json")})]
      (check :config/explicit (= 100 settings.line-length)))
    ;; Command line options override the config file.
    (let [(settings _) (config.resolve (.. sub "/x.fnl")
                                       {:config (.. root "/.fennelfmt.json")
                                        :no-comments true})]
      (check :config/cli-precedence
             (and (= 100 settings.line-length) (= true settings.no-comments))))
    ;; --print-config shows the effective values and their provenance.
    (let [(out code) (run (.. "./fennelfmt --print-config '" (.. sub "/x.fnl")
                              "'"))]
      (check :cli/print-config
             (and (= 0 code)
                  (not= nil (out:find (.. "config file: " sub "/.fennelfmt.json")
                                      1 true))
                  (not= nil (out:find "line%-length%s+60")))))
    ;; FENNELFMT_CONFIG takes precedence over discovered configs.
    (let [(out code) (run (.. "FENNELFMT_CONFIG='" (.. root "/.fennelfmt.json")
                              "' ./fennelfmt --print-config '" (.. sub "/x.fnl")
                              "'"))]
      (check :cli/env-config
             (and (= 0 code) (not= nil (out:find "line%-length%s+100")))))
    (let [(out code) (run (.. "FENNELFMT_CONFIG='" (.. root "/.fennelfmt.json")
                              "' ./fennelfmt --no-config --print-config '"
                              (.. sub "/x.fnl") "'"))]
      (check :cli/env-config-overridden
             (and (= 0 code) (not= nil (out:find "line%-length%s+80")))))
    ;; --config overrides FENNELFMT_CONFIG.
    (let [(out code) (run (.. "FENNELFMT_CONFIG='" (.. root "/.fennelfmt.json")
                              "' ./fennelfmt --config '"
                              (.. sub "/.fennelfmt.json") "' --print-config '"
                              (.. sub "/x.fnl") "'"))]
      (check :cli/config-overrides-env
             (and (= 0 code) (not= nil (out:find "line%-length%s+60")))))
    ;; :line-length changes how calls are wrapped.
    (let [(out code) (run (.. "./fennelfmt --no-config '" (.. root "/long.fnl")
                              "'"))]
      (check :cli/line-length-default
             (and (= 0 code) (not= nil (out:find "ok\n" 1 true)))))
    (let [(out code) (run (.. "./fennelfmt --config '"
                              (.. root "/.fennelfmt.json") "' '"
                              (.. root "/long.fnl") "'"))]
      (check :cli/line-length-config (and (= 0 code) (= out long))))
    ;; :no-comments can be set from the config file.
    (write-into root ".fennelfmt.json" "{\"no-comments\": true}\n")
    (write-into root "comments.fnl" "; hi\n(print 1)\n")
    (let [(out code) (run (.. "./fennelfmt '" (.. root "/comments.fnl") "'"))]
      (check :cli/config-no-comments (and (= 0 code) (= out "(print 1)\n")))
      ;; Validation fails with a location and a helpful message.
      (let [bad (write-into root ".fennelfmt.json" "{\"version\": 2}\n")
            (out code) (run (.. "./fennelfmt --config '" bad "' --print-config"))]
        (check :config/bad-version
               (and (= 1 code)
                    (not= nil (out:find "unsupported configuration version 2" 1
                                        true)))))
      (let [bad (write-into root ".fennelfmt.json" "{\"oops\": 1}\n")
            (out code) (run (.. "./fennelfmt --config '" bad "' --print-config"))]
        (check :config/unknown-key
               (and (= 1 code)
                    (not= nil (out:find "unknown configuration key \"oops\"" 1
                                        true)))))
      (let [bad (write-into root ".fennelfmt.json" "{\"line-length\": \"big\"}\n")
            (out code) (run (.. "./fennelfmt --config '" bad "' --print-config"))]
        (check :config/wrong-type
               (and (= 1 code)
                    (not= nil (out:find "\"line-length\" must be a number" 1 true)))))
      (let [bad (write-into root ".fennelfmt.json" "{\"line-length\": 100")
            (out code) (run (.. "./fennelfmt --config '" bad "' --print-config"))]
        (check :config/parse-error
               (and (= 1 code) (not= nil (out:find "JSON parse error" 1 true)))))
      (let [(out code) (run (.. "./fennelfmt --config '"
                                (.. root "/missing.fnl") "' --print-config"))]
        (check :config/missing-file
               (and (= 1 code)
                    (not= nil (out:find "configuration file not found" 1 true)))))
      ;; --config and --no-config are mutually exclusive.
      (let [(out code) (run "./fennelfmt --config x --no-config --print-config")]
        (check :config/mutually-exclusive
               (and (= 1 code)
                    (not= nil (out:find "mutually exclusive" 1 true)))))
      ;; There is no user-level config file.
      (let [base (tmpdir)
            work (.. base "/work")
            xdg (.. base "/xdg")
            user-config (.. xdg "/fennelfmt/config.fnl")]
        (os.execute (.. "mkdir -p '" work "' '" xdg "/fennelfmt'"))
        (write-file user-config "{:line-length 100}\n")
        (write-into work "x.fnl" "(foo)\n")
        (let [(out code) (run (.. "XDG_CONFIG_HOME='" xdg
                                  "' ./fennelfmt --print-config '"
                                  (.. work "/x.fnl") "'"))]
          (check :config/no-user-config
                 (and (= 0 code) (not= nil (out:find "line%-length%s+80"))
                      (not= nil (out:find "config file: none" 1 true)))))
        (os.execute (.. "rm -rf '" base "'")))
      (os.execute (.. "rm -rf '" root "'")))))

(fn classification-tests []
  (let [root (tmpdir)
        file (fn [name contents] (write-into root name contents))
        configure (fn [contents] (write-into root ".fennelfmt.json" contents))
        format (fn [filename] (run (.. "./fennelfmt '" filename "'")))
        expect-error (fn [name contents needle]
                       (let [path (write-into root ".fennelfmt.json" contents)
                             (out code) (run (.. "./fennelfmt --config '" path
                                                 "' --print-config"))]
                         (check name
                                (and (= 1 code)
                                     (not= nil (out:find needle 1 true))))))]
    ;; Extra classifications add to the built-in table.
    (let [f (file "twiddle.fnl"
                  "(twiddle alpha\n         beta\n         gamma)\n")]
      (let [(out code) (run (.. "./fennelfmt --no-config '" f "'"))]
        (check :classify/default-call
               (and (= 0 code) (= out "(twiddle alpha beta gamma)\n"))))
      (configure "{\"extra-forms\": {\"twiddle\": \"body\"}}\n")
      (let [(out code) (format f)]
        (check :classify/extra-body
               (and (= 0 code) (= out "(twiddle alpha\n beta\n gamma)\n"))))
      (configure "{\"form-patterns\": [[\"^twiddle\", \"body\"]]}\n")
      (let [(out code) (format f)]
        (check :classify/pattern-body
               (and (= 0 code) (= out "(twiddle alpha\n beta\n gamma)\n"))))
      (configure "{\"unknown-form-style\": \"body\"}\n")
      (let [(out code) (format f)]
        (check :classify/unknown-body
               (and (= 0 code) (= out "(twiddle alpha\n beta\n gamma)\n")))))
    ;; :forms replaces the built-in table instead of extending it.
    (let [f (file "when.fnl" "(when true\n  (print 1)\n  (print 2))\n")]
      (configure "{\"forms\": {}}\n")
      (let [(out code) (format f)]
        (check :classify/forms-replace
               (and (= 0 code) (= out "(when true (print 1) (print 2))\n")))))
    ;; User patterns are checked before the built-in conventions.
    (let [f (file "with.fnl"
                  "(with-foo alpha\n          beta\n          gamma)\n")]
      (configure "{\"form-patterns\": [[\"^with-\", \"call\"]]}\n")
      (let [(out code) (format f)]
        (check :classify/pattern-override
               (and (= 0 code) (= out "(with-foo alpha beta gamma)\n"))))
      (configure "{\"infer-macros\": false}\n")
      (let [(out code) (format f)]
        (check :classify/no-inference
               (and (= 0 code) (= out "(with-foo alpha beta gamma)\n")))))
    ;; The other styles map to the formatter's existing behaviors.
    (let [f (file "function.fnl" "(my-fn foo [x y]\n  (print x))\n")]
      (configure "{\"extra-forms\": {\"my-fn\": \"function\"}}\n")
      (let [(out code) (format f)]
        (check :classify/function-style
               (and (= 0 code) (= out "(my-fn foo [x y]\n (print x))\n")))))
    (let [f (file "binding.fnl" "(my-let [x 1 y 2]\n  (print x))\n")]
      (configure "{\"extra-forms\": {\"my-let\": \"binding\"}}\n")
      (let [(out code) (format f)]
        (check :classify/binding-style
               (and (= 0 code) (= out "(my-let [x 1 y 2]\n (print x))\n")))))
    ;; Classification also drives the heuristic indenter.
    (let [(result _) (indent.indent "(twiddle alpha\nbeta)\n"
                                    {:extra-forms {:twiddle :body}})]
      (check :classify/indent-body (= result "(twiddle alpha\n beta)\n")))
    (let [f (file "indent.fnl" "(twiddle alpha\nbeta)\n")]
      (configure "{\"extra-forms\": {\"twiddle\": \"body\"}}\n")
      (let [(out code) (run (.. "./fennelfmt --indent '" f "'"))]
        (check :classify/cli-indent
               (and (= 0 code) (= out "(twiddle alpha\n beta)\n")))))
    ;; --print-config exposes the new keys.
    (configure "{\"extra-forms\": {\"twiddle\": \"body\"}, \"unknown-form-style\": \"body\"}\n")
    (let [(out code) (run (.. "./fennelfmt --print-config '"
                              (.. root "/twiddle.fnl") "'"))]
      (check :classify/print-config
             (and (= 0 code) (not= nil (out:find "extra-forms" 1 true))
                  (not= nil (out:find "twiddle" 1 true))
                  (not= nil (out:find "unknown-form-style" 1 true)))))
    (expect-error :classify/bad-form-style "{\"extra-forms\": {\"twiddle\": \"bogus\"}}\n"
                  "unknown style")
    (expect-error :classify/bad-unknown-style "{\"unknown-form-style\": \"bogus\"}\n"
                  "unknown form style")
    (expect-error :classify/bad-pattern "{\"form-patterns\": [[\"[\", \"body\"]]}\n"
                  "not a valid Lua pattern")
    (expect-error :classify/bad-infer "{\"infer-macros\": 1}\n"
                  "must be a boolean")
    (os.execute (.. "rm -rf '" root "'"))))

(fn table-tests []
  (let [root (tmpdir)
        format (fn [contents]
                 (let [f (write-into root "table.fnl" contents)]
                   (fmt.format-file f {:no-config true})))]
    ;; Long form collapses to the shorthand when the key names the value.
    (check :table/shorthand
           (= (format "{:this-value-is-a-key-also this-value-is-a-key-also}\n")
              "{: this-value-is-a-key-also}\n"))
    (check :table/shorthand-quoted-key
           (= (format "{\"foo\" foo}\n") "{: foo}\n"))
    (check :table/shorthand-dotted
           (= (format "{:foo.bar foo.bar}\n") "{: foo.bar}\n"))
    (check :table/shorthand-idempotent
           (let [once (format "{:foo foo}\n")]
             (= once (format once))))
    ;; Only a symbol with the same name as the key may use the shorthand.
    (check :table/keep-keyword-value
           (= (format "{:foo :foo}\n") "{:foo :foo}\n"))
    (check :table/keep-different-value
           (= (format "{:foo bar}\n") "{:foo bar}\n"))
    (check :table/keep-gensym (= (format "{:foo# foo#}\n") "{:foo# foo#}\n"))
    (check :table/keep-punctuation (= (format "{:? ?}\n") "{:? ?}\n"))
    ;; Comments between the key and the value survive the rewrite.
    (check :table/shorthand-trailing-comment
           (= (format "{:foo foo ;; note\n :bar bar}\n")
              "{: foo ;; note\n : bar}\n"))
    (check :table/shorthand-key-comment
           (= (format "{:foo ;; note\n foo}\n") "{: ;; note\n foo}\n"))
    ;; The library also formats ASTs whose keys were never wrapped.
    (let [parse (fennel.parser (fennel.stringStream "{:foo foo}"))
          (ok? form) (parse)]
      (check :table/shorthand-library
             (and ok? (= (fmt.fennelfmt form) "{: foo}"))))
    (os.execute (.. "rm -rf '" root "'"))))

(fn sorting-tests []
  (let [root (tmpdir)
        file (fn [name contents] (write-into root name contents))
        format (fn [filename] (run (.. "./fennelfmt '" filename "'")))
        format-with (fn [contents settings]
                      (fmt.format-file (file "sorting.fnl" contents)
                                       {:no-config true : settings}))
        destructuring {:sort-destructuring? true}
        imports {:sort-imports? true}]
    ;; Both features are opt-in, so the upstream output is unchanged.
    (check :sorting/destructuring-off
           (= (format-with "(local {:b bbb :a aaa} x)\n"
                           {:sort-destructuring? false})
              "(local {:b bbb :a aaa} x)\n"))
    (check :sorting/imports-off
           (= (format-with "(local b (require :b))\n(local a (require :a))\n"
                           {:sort-imports? false})
              "(local b (require :b))\n(local a (require :a))\n"))
    ;; Destructuring tables in binding position are sorted by key.
    (check :sorting/local
           (= (format-with "(local {:b bbb :a aaa :c ccc} x)\n" destructuring)
              "(local {:a aaa :b bbb :c ccc} x)\n"))
    (check :sorting/amp-as
           (= (format-with "(local {:b bbb :a aaa &as whole} value)\n"
                           destructuring)
              "(local {:a aaa :b bbb &as whole} value)\n"))
    (check :sorting/fn-args
           (= (format-with "(fn [{:b bbb :a aaa} param] (print aaa bbb param))\n"
                           destructuring)
              "(fn [{:a aaa :b bbb} param] (print aaa bbb param))\n"))
    (check :sorting/named-fn
           (= (format-with "(fn use [{:b bbb :a aaa}] aaa)\n" destructuring)
              "(fn use [{:a aaa :b bbb}] aaa)\n"))
    ;; Only the binding slots move; a table literal in value position does not.
    (check :sorting/let-value-untouched
           (= (format-with "(let [{:b bbb :a aaa} {:b 1 :a 2}] aaa)\n"
                           destructuring)
              "(let [{:a aaa :b bbb} {:b 1 :a 2}] aaa)\n"))
    (check :sorting/nested
           (= (format-with "(local {:b {:d ddd :c ccc} :a aaa} x)\n"
                           destructuring)
              "(local {:a aaa :b {:c ccc :d ddd}} x)\n"))
    (check :sorting/each
           (= (format-with "(each [{:b bbb :a aaa} (pairs t)] (print aaa bbb))\n"
                           destructuring)
              "(each [{:a aaa :b bbb} (pairs t)] (print aaa bbb))\n"))
    (check :sorting/icollect
           (= (format-with "(icollect [_ {:b bbb :a aaa} (pairs t)] aaa)\n"
                           destructuring)
              "(icollect [_ {:a aaa :b bbb} (pairs t)] aaa)\n"))
    (check :sorting/accumulate
           (= (format-with "(accumulate [total 0 {:b bbb :a aaa} (pairs t)] total)\n"
                           destructuring)
              "(accumulate [total 0 {:a aaa :b bbb} (pairs t)] total)\n"))
    (check :sorting/with-open
           (= (format-with "(with-open [{:b bbb :a aaa} (open x)] aaa)\n"
                           destructuring)
              "(with-open [{:a aaa :b bbb} (open x)] aaa)\n"))
    ;; A comment would lose its position when keys move, so such patterns are
    ;; left alone.
    (check :sorting/comment-blocks-sorting
           (= (format-with "(local {:b bbb ;; note\n :a aaa} x)\n"
                           destructuring)
              "(local {:b bbb ;; note\n        :a aaa} x)\n"))
    (check :sorting/destructuring-idempotent
           (let [once (format-with "(local {:b bbb :a aaa} x)\n" destructuring)]
             (= once (format-with once destructuring))))
    ;; Imports are grouped import-macros, require-macros, require, and sorted
    ;; by module name within a group.
    (check :sorting/import-groups
           (= (format-with (.. "(local b (require :b-mod))\n"
                               "(require-macros :zmacros)\n"
                               "(import-macros {: z : a} :amod)\n"
                               "(local a (require :a-mod))\n"
                               "(require :m-bare)\n")
                           imports)
              (.. "(import-macros {: a : z} :amod)\n"
                  "(require-macros :zmacros)\n" "(local a (require :a-mod))\n"
                  "(local b (require :b-mod))\n" "(require :m-bare)\n")))
    ;; Only contiguous runs are sorted. A source blank line or any other form
    ;; ends the run.
    (check :sorting/imports-blank-line-splits
           (= (format-with "(local b (require :b))\n\n(local a (require :a))\n"
                           imports)
              "(local b (require :b))\n\n(local a (require :a))\n"))
    (check :sorting/imports-other-form-splits
           (= (format-with "(local b (require :b))\n(print :x)\n(local a (require :a))\n"
                           imports)
              "(local b (require :b))\n(print :x)\n(local a (require :a))\n"))
    ;; A trailing comment travels with its import.
    (check :sorting/import-comment
           (= (format-with "(local b (require :b)) ;; b-module\n(local a (require :a))\n"
                           imports)
              "(local a (require :a))\n(local b (require :b)) ;; b-module\n"))
    ;; A multi-line import keeps the blank line the formatter inserts after it.
    (let [name (string.rep :a 20)
          modules (string.rep :b 20)
          contents (.. "(local z (require :z))\n" "(import-macros {: " name
                       "\n" "                : " modules "} :m)\n"
                       "(local a (require :a))\n")
          expected (.. "(import-macros {: " name " : " modules "} :m)\n\n"
                       "(local a (require :a))\n" "(local z (require :z))\n")]
      (check :sorting/import-multiline
             (= (format-with contents imports) expected)))
    (check :sorting/imports-idempotent
           (let [contents (.. "(local b (require :b))\n"
                              "(import-macros {: z : a} :amod)\n"
                              "(local a (require :a))\n")
                 once (format-with contents imports)]
             (= once (format-with once imports))))
    ;; The options are read from the config file selected by the CLI.
    (let [configure (fn [contents]
                      (write-into root ".fennelfmt.json" contents))
          target (file "cli.fnl"
                       (.. "(local b (require :b))\n"
                           "(local a (require :a))\n"
                           "(local {:z zzz :a aaa} x)\n"))]
      (configure "{\"version\": 1, \"sort-destructuring\": true, \"sort-imports\": true}\n")
      (let [(out code) (format target)]
        (check :sorting/config-cli
               (and (= 0 code)
                    (= out
                       (.. "(local a (require :a))\n"
                           "(local b (require :b))\n"
                           "(local {:a aaa :z zzz} x)\n")))))
      (configure "{\"version\": 1, \"sort-imports\": 1}\n")
      (let [(out code) (format target)]
        (check :sorting/config-validation
               (and (= 1 code) (not= nil (out:find "must be a boolean" 1 true)))))
      (configure "{\"version\": 1}\n")
      (let [(out code) (run (.. "./fennelfmt --print-config '" target "'"))]
        (check :sorting/print-config
               (and (= 0 code)
                    (not= nil (out:find "sort-destructuring?" 1 true))
                    (not= nil (out:find "sort-imports?" 1 true))))))
    (os.execute (.. "rm -rf '" root "'"))))

(fn option-tests []
  (let [root (tmpdir)
        file (fn [name contents] (write-into root name contents))
        configure (fn [contents] (write-into root ".fennelfmt.json" contents))
        format (fn [filename] (run (.. "./fennelfmt '" filename "'")))
        long-call (.. "(some-function aaaaaaaaaaaaaaaaaaaaaaaa "
                      "bbbbbbbbbbbbbbbbbbbbbbbb " "cccccccccccccccccccccccc)\n")
        aligned (.. "(some-function aaaaaaaaaaaaaaaaaaaaaaaa "
                    "bbbbbbbbbbbbbbbbbbbbbbbb\n"
                    "               cccccccccccccccccccccccc)\n")
        block (.. "(some-function aaaaaaaaaaaaaaaaaaaaaaaa "
                  "bbbbbbbbbbbbbbbbbbbbbbbb\n" " cccccccccccccccccccccccc)\n")]
    ;; Body indentation width.
    (let [f (file "indent.fnl" "(when true\n  (print 1))\n")]
      (configure "{\"indent\": 4}\n")
      (let [(out code) (format f)]
        (check :options/indent
               (and (= 0 code) (= out "(when true\n    (print 1))\n")))))
    (let [(result _) (indent.indent "(when true\n(print 1))\n" {:indent 4})]
      (check :options/indent-library (= result "(when true\n    (print 1))\n")))
    ;; :indent controls body lines only; binding alignment depends on the
    ;; opening delimiter's column, so it must not move with :indent.
    (let [f (file "binding.fnl"
                  (.. "(local example {:field (let [my-value1 1\n"
                      (string.rep " " 28) "my-value2 2]\n" (string.rep " " 24)
                      "[my-value1 my-value2])})\n"))
          indent1 (.. "(local example {:field (let [my-value1 1\n"
                      (string.rep " " 29) "my-value2 2]\n" (string.rep " " 24)
                      "[my-value1 my-value2])})\n")
          indent4 (.. "(local example {:field (let [my-value1 1\n"
                      (string.rep " " 29) "my-value2 2]\n" (string.rep " " 27)
                      "[my-value1 my-value2])})\n")]
      (configure "{\"indent\": 1}\n")
      (let [(out code) (format f)]
        (check :options/binding-indent1 (and (= 0 code) (= out indent1))))
      (configure "{\"indent\": 4}\n")
      (let [(out code) (format f)]
        (check :options/binding-indent4 (and (= 0 code) (= out indent4)))))
    ;; One-per-line forms align under the first argument, independent of
    ;; :indent.
    (let [f (file "if.fnl" "(if condition\n  (do-a)\n  (do-b))\n")]
      (configure "{\"indent\": 4}\n")
      (let [(out code) (format f)]
        (check :options/one-per-line-indent
               (and (= 0 code)
                    (= out "(if condition\n    (do-a)\n    (do-b))\n")))))
    ;; The same holds inside hashfn sugar.
    (let [f (file "hashfn.fnl"
                  (.. "(local x #(let [a 1\n" (string.rep " " 16) "b 2]\n"
                      (string.rep " " 12) "(+ a b)))\n"))
          expected (.. "(local x #(let [a 1\n" (string.rep " " 16) "b 2]\n"
                       (string.rep " " 11) "(+ a b)))\n")]
      (configure "{\"indent\": 1}\n")
      (let [(out code) (format f)]
        (check :options/binding-hashfn (and (= 0 code) (= out expected)))))
    ;; Call wrapping: block-indented by default, aligned when enabled.
    (let [f (file "long.fnl" long-call)]
      (let [(out code) (run (.. "./fennelfmt --no-config '" f "'"))]
        (check :options/align-default (and (= 0 code) (= out block))))
      (configure "{\"align-calls\": true}\n")
      (let [(out code) (format f)]
        (check :options/align-aligned (and (= 0 code) (= out aligned))))
      (configure "{\"align-calls\": false}\n")
      (let [(out code) (format f)]
        (check :options/align-block (and (= 0 code) (= out block))))
      (configure "{\"style\": \"block\"}\n")
      (let [(out code) (format f)]
        (check :options/preset-block (and (= 0 code) (= out block))))
      (configure "{\"style\": \"wide\"}\n")
      (let [(out code) (format f)]
        (check :options/preset-wide (and (= 0 code) (= out long-call)))))
    ;; Trailing newline control.
    (let [f (file "newline.fnl" "(print 1)\n")]
      (configure "{\"trailing-newline\": false}\n")
      (let [(out code) (format f)]
        (check :options/no-trailing-newline
               (and (= 0 code) (= out "(print 1)")))))
    (let [(result _) (indent.indent "(print 1)\n" {:trailing-newline? false})]
      (check :options/indent-no-trailing-newline (= result "(print 1)")))
    ;; The new options appear in --print-config.
    (configure "{\"indent\": 4, \"align-calls\": false}\n")
    (let [(out code) (run (.. "./fennelfmt --print-config '"
                              (.. root "/long.fnl") "'"))]
      (check :options/print-config
             (and (= 0 code) (not= nil (out:find "indent" 1 true))
                  (not= nil (out:find "align-calls?" 1 true)))))
    ;; Validation.
    (let [path (write-into root ".fennelfmt.json" "{\"indent\": 0}\n")
          (out code) (run (.. "./fennelfmt --config '" path "' --print-config"))]
      (check :options/bad-indent
             (and (= 1 code) (not= nil (out:find "integer >= 1" 1 true)))))
    (let [path (write-into root ".fennelfmt.json" "{\"align-calls\": 1}\n")
          (out code) (run (.. "./fennelfmt --config '" path "' --print-config"))]
      (check :options/bad-align
             (and (= 1 code) (not= nil (out:find "must be a boolean" 1 true)))))
    ;; Quote sugar: apostrophe by default, backtick when configured.
    (let [f (file "quote.fnl" "(quote (print :hi))\n")]
      (configure "{\"version\": 1}\n")
      (let [(out code) (format f)]
        (check :options/quote-default
               (and (= 0 code) (= out "'(print :hi)\n"))))
      (configure "{\"quote-style\": \"backtick\"}\n")
      (let [(out code) (format f)]
        (check :options/quote-backtick
               (and (= 0 code) (= out "`(print :hi)\n"))))
      (configure "{\"quote-style\": \"apostrophe\"}\n")
      (let [(out code) (format f)]
        (check :options/quote-apostrophe
               (and (= 0 code) (= out "'(print :hi)\n"))))
      (configure "{\"quote-style\": \"single\"}\n")
      (let [(out code) (run (.. "./fennelfmt --config '"
                                (.. root "/.fennelfmt.json") "' --print-config"))]
        (check :options/bad-quote-style
               (and (= 1 code)
                    (not= nil (out:find "unknown quote style" 1 true))))))
    (os.execute (.. "rm -rf '" root "'"))))

(fn io-tests []
  ;; Diff library.
  (check :io/diff (= (diff.unified "(foo   bar)\n" "(foo bar)\n" "x.fnl")
                     (.. "--- a/x.fnl\n+++ b/x.fnl\n@@ -1,1 +1,1 @@\n"
                         "-(foo   bar)\n+(foo bar)\n")))
  (check :io/diff-identical (= "" (diff.unified "(foo)\n" "(foo)\n" "x")))
  (check :io/diff-insert
         (= (diff.unified "" "a\n" "x")
            "--- a/x\n+++ b/x\n@@ -0,0 +1,1 @@\n+a\n"))
  (check :io/diff-absolute
         (= (diff.unified "a\n" "b\n" "/tmp/x")
            "--- a/tmp/x\n+++ b/tmp/x\n@@ -1,1 +1,1 @@\n-a\n+b\n"))
  (let [root (tmpdir)
        clean (write-into root "clean.fnl" "(foo bar)\n")
        dirty (write-into root "dirty.fnl" "(foo   bar)\n")]
    (let [(out code) (run (.. "./fennelfmt --no-config --diff '" dirty "'"))]
      (check :io/diff-dirty
             (and (= 1 code) (not= nil (out:find "--- a/" 1 true))
                  (not= nil (out:find "-(foo   bar)" 1 true))
                  (not= nil (out:find "+(foo bar)" 1 true)))))
    (let [(out code) (run (.. "./fennelfmt --no-config --diff '" clean "'"))]
      (check :io/diff-clean (and (= 0 code) (= out ""))))
    (let [(out code) (run (.. "./fennelfmt --no-config --quiet --check '" dirty
                              "'"))]
      (check :io/quiet-check (and (= 1 code) (= out ""))))
    (let [(out code) (run (.. "./fennelfmt --no-config --check '" dirty "'"))]
      (check :io/check-message
             (and (= 1 code) (not= nil (out:find "Not formatted" 1 true)))))
    (let [(out code) (run (.. "./fennelfmt --no-config --quiet --check '" clean
                              "'"))]
      (check :io/quiet-clean (and (= 0 code) (= out ""))))
    (let [(out code) (run "./fennelfmt --no-config /no/such/file.fnl")]
      (check :io/missing-file
             (and (= 1 code)
                  (not= nil (out:find "No such file or directory" 1 true)))))
    (os.execute (.. "rm -rf '" root "'")))
  (let [(out code) (run "printf '(foo   bar)\\n' | ./fennelfmt --no-config --stdin")]
    (check :io/stdin (and (= 0 code) (= out "(foo bar)\n"))))
  (let [(out code) (run "printf '(foo   bar)\\n' | ./fennelfmt --no-config --stdin --diff")]
    (check :io/stdin-diff
           (and (= 1 code) (not= nil (out:find "--- a/stdin" 1 true)))))
  (let [(out code) (run "printf '(foo\\n1)\\n' | ./fennelfmt --no-config --stdin --indent")]
    (check :io/stdin-indent (and (= 0 code) (= out "(foo\n 1)\n"))))
  (let [(out code) (run "printf '(foo)\\n' | ./fennelfmt --stdin --fix")]
    (check :io/stdin-fix
           (and (= 1 code) (not= nil (out:find "cannot write to stdin" 1 true)))))
  (let [(out code) (run "./fennelfmt --stdin some.fnl")]
    (check :io/stdin-filename
           (and (= 1 code)
                (not= nil (out:find "--stdin cannot be combined" 1 true))))))

(fn comment-tests []
  (let [root (tmpdir)
        file (fn [name contents] (write-into root name contents))
        format (fn [filename]
                 (run (.. "./fennelfmt --no-config '" filename "'")))
        format-with (fn [contents]
                      (fmt.format-file (file "comment.fnl" contents)
                                       {:no-config true}))]
    ;; Several trailing comments align in one column.
    (let [f (file "align.fnl"
                  (.. "(local example {:value1 1 ;; one\n" (string.rep " " 16)
                      ":value100 100 ;; hundred\n" (string.rep " " 16)
                      ":value2 2 ;; two\n" (string.rep " " 16) ":value3 3})\n"))
          expected (.. "(local example {:value1 1" (string.rep " " 5)
                       ";; one\n" (string.rep " " 16)
                       ":value100 100 ;; hundred\n" (string.rep " " 16)
                       ":value2 2" (string.rep " " 5) ";; two\n"
                       (string.rep " " 16) ":value3 3})\n")]
      (let [(out code) (format f)]
        (check :comment/align (and (= 0 code) (= out expected)))))
    ;; The widest line may be the closing one; align with it too.
    (let [f (file "align-close.fnl"
                  (.. "(local example {:value1 1 ;; one\n"
                      "                :value100 100 ;; hundred\n"
                      "                :value2 2 ;; two\n"
                      "                :value3 3}) ;; end\n"))
          expected (.. "(local example {:value1 1     ;; one\n"
                       "                :value100 100 ;; hundred\n"
                       "                :value2 2     ;; two\n"
                       "                :value3 3})   ;; end\n")]
      (let [(out code) (format f)]
        (check :comment/align-closing (and (= 0 code) (= out expected)))))
    ;; A comment on its own line inside the table must not inflate the
    ;; alignment column for the trailing comments around it.
    (let [f (file "mixed.fnl"
                  (.. "{:value1 1 ;; one\n :value2 2 ;; two\n :value3 3\n"
                      " ;; own\n :value4 4 ;; four\n :value5 5}\n"))
          expected (.. "{:value1 1 ;; one\n :value2 2 ;; two\n :value3 3\n"
                       " ;; own\n :value4 4 ;; four\n :value5 5}\n")]
      (let [(out code) (format f)]
        (check :comment/own-line-no-inflation (and (= 0 code) (= out expected)))))
    ;; A single trailing comment stays on its pair's line.
    (let [f (file "single.fnl" "{:a 1 ;; one\n :b 2}\n")]
      (let [(out code) (format f)]
        (check :comment/single
               (and (= 0 code) (= out "{:a 1 ;; one\n :b 2}\n")))))
    ;; A trailing comment on the last pair must not swallow the closing brace
    ;; of the table (or the delimiters after it).
    (let [f (file "close-brace.fnl"
                  (.. "(local wea {:wea :wea\n" "            :wea1 :wea1 ;\n"
                      "            }) \n"))
          expected (.. "(local wea {:wea :wea\n" "            :wea1 :wea1 ;\n"
                       "            })\n")]
      (let [(out code) (format f)]
        (check :comment/before-close-brace (and (= 0 code) (= out expected)))))
    (check :comment/before-close-brace-single
           (= (format-with "{:a 1 ; hi\n}\n") "{:a 1 ; hi\n }\n"))
    (check :comment/before-close-brace-nested
           (= (format-with "{:a {:b 1 ; hi\n}}\n") "{:a {:b 1 ; hi\n     }}\n"))
    (check :comment/before-close-brace-call
           (= (format-with "(print {:a 1 ; hi\n})\n")
              "(print {:a 1 ; hi\n        })\n"))
    ;; Lists already moved the closer to the next line; keep it that way.
    (check :comment/before-close-paren
           (= (format-with "(foo 1 ; hi\n)\n") "(foo 1 ; hi\n )\n"))
    ;; A comment on its own line stays on its own line.
    (let [f (file "own.fnl" "{:a 1\n ;; own\n :b 2}\n")]
      (let [(out code) (format f)]
        (check :comment/own-line
               (and (= 0 code) (= out "{:a 1\n ;; own\n :b 2}\n")))))
    ;; A comment after a top-level form stays attached to it.
    (let [f (file "top.fnl" "(print 1) ;; trailing\n")]
      (let [(out code) (format f)]
        (check :comment/top-level
               (and (= 0 code) (= out "(print 1) ;; trailing\n")))))
    (let [f (file "top-own.fnl" "(print 1)\n;; own\n(print 2)\n")]
      (let [(out code) (format f)]
        (check :comment/top-level-own
               (and (= 0 code) (= out "(print 1)\n;; own\n(print 2)\n")))))
    ;; And so does a comment after a closing table/call.
    (let [f (file "closing.fnl" "(local x {:a 1}) ;; final\n")]
      (let [(out code) (format f)]
        (check :comment/after-close
               (and (= 0 code) (= out "(local x {:a 1}) ;; final\n")))))
    ;; A semicolon inside a multi-line string is not a comment.
    (let [contents (.. "(fn example []\n"
                       " \"Returns nil if the line doesn't open a form; in that case\n"
                       "the caller continues.\")\n")
          f (file "string.fnl" contents)]
      (let [(out code) (format f)]
        (check :comment/multiline-string (and (= 0 code) (= out contents)))))
    (os.execute (.. "rm -rf '" root "'"))))

(each [_ name (ipairs (if (< 0 (length arg))
                          arg
                          cases))]
  (let [filename (.. :tests/ name :.fnl)
        expected (read filename)
        actual (fmt.format-file filename {:no-config true})
        actual-indent (indent.indent expected)]
    (if (and (= actual expected)
             (or (= actual-indent expected) (= filename "tests/skip.fnl")))
        (set pass (+ pass 1))
        (= actual expected)
        (failed name filename actual-indent)
        (failed name filename actual))))

(when (= 0 (length arg))
  (cli-tests)
  (config-tests)
  (classification-tests)
  (table-tests)
  (sorting-tests)
  (option-tests)
  (io-tests)
  (comment-tests))

(print (: "%s passed, %s failed" :format pass (length failures)))
(when (not= 0 (length failures))
  (print "Failures:" (table.concat failures ", "))
  (os.exit 1))
