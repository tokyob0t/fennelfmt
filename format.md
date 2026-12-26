# How to Format Fennel Code

Fennel formatting follows the traditions of the lisps of the past;
seasoned lispers should not find any surprises (except perhaps the
Clojure-style preference for square brackets in binding positions
instead of doubled-up parens for `let`, etc). Formatting for tables
defers to the built-in `fennel.view` function, which *is* considered
canonical.

Key/value tables are shown with each key/value pair on its own line,
unless they are small enough to all fit on one line. Sequential tables
similarly have each element on their own line unless they fit all on a
single line. Tables with string keys and symbol values will use `{:
foo : bar}` shorthand notation where possible.

Comments that go after code on a line should have one semicolon, but
comments which start a line should have at least two; more can be used
for section headers. This is not currently enforced by `fennelfmt`.
Trailing comments stay on the line where they were written, and when
several key/value pairs in a table have trailing comments they are
aligned in one column. Comments that start their own line keep their own
line.

There are three ways that calls (aka lists) can be formatted. The
default style used for functions and most macros is to put successive
arguments on the same line as the first, up till the point where the
arguments exceed the line length (80 columns by default; see
[Configuration](#configuration)). Wrapped arguments are then block-indented
by `indent` (one space by default):

```fennel
(call-me-maybe included-data excluded-data filtering-function
 extra-optional-data)
```

Block indentation is the default because it keeps continuation lines
compact and stable regardless of how long the callee or first argument is,
which matters most in deeply nested code. Upstream `fnlfmt` aligns wrapped
arguments under the first argument instead; set `"align-calls": true` to
opt into that style:

```fennel
(call-me-maybe included-data excluded-data filtering-function
               extra-optional-data)
```

The second style is that of macros that take "body" arguments; for
example `let` or `when` treat their first argument specially, but then
all arguments past that are indented by `indent` (one space by default).
One-space bodies keep nested forms compact and limit horizontal drift; set
`"indent": 2` to get upstream's two-space bodies.

```fennel
(let [escape? (and options.escape-newlines?
               (< (length str) (- options.line-length indent)))
      escs (setmetatable codes {:__index #(: "\\%03d" :format ($2:byte))})]
 (when debug?
  (print "escaping string:" (fennel.view escs)))
 (.. "\"" (str:gsub "[%c\\\"]" escs) "\""))
```

The indentation for `fn` and `lambda` are similar, except they accept an
optional name before their arglist.

By default, third-party macros are treated this way if their name starts
with `def`, `with-`, `fn/`, or `λ/`. A `.fennelfmt.json` file can add or
override those classifications for macros that use different naming
conventions; see [Configuration](#configuration).

Finally `if` and the `case` family are treated differently; if possible it
will attempt to pair off their pattern/condition clauses with the body
on the same line. If that can't fit, it falls back to one-form-per-line.
`if` pairs still align under the condition even when `align-calls` is false,
because the condition is the anchor of the form; `case`/`match` clauses use
the body indent instead.

```fennel
(case (pcall require :fennelfmt)
 (fmt-ok {: fennelfmt}) fennelfmt
 _ (->> (case (pcall require :fennel)
         (ok {: view}) view
         tostring)
        (warn "Failed to load fennelfmt; try checking package.path")))

(if (not b) nil
    done? (values true retval)
    (parse-loop (skip-whitespace (getb))))

;; [...]

(if (break-pair? pair-wise? non-comment-count viewed (. bindings (+ i 1))
     (. bindings (+ i 2)) indent)
    (do
     (table.insert out (.. "\n" (string.rep " " start-indent)))
     (set indent start-indent))
    continue?
    (do
     (set indent (+ indent 1 (last-line-length viewed)))
     (table.insert out " ")))
```

## Sometimes It Depends

There are a handful of formatting choices where we must defer to
existing style decisions rather than enforcing one specific
choice. For example, the choice of whether to use `"this-style"`
string or `:this-style` is not one that can be determined
mechanically; it communicates human intent around whether the string
is used for its contents in the former case or whether it's used as an
opaque name the way a keyword/symbol/enum might in the latter case.
Similarly with numbers, sometimes hexadecimal notation will be more
appropriate for the task at hand, and sometimes underscores to
separate out thousands/millions/etc will improve readability. A
mechanical process like `fennelfmt` should not change this; it will
retain whatever formatting choices were present in the original input
where possible.

Certain forms which have a body are sometimes allowed to keep their
body on the same line as the call, if the original code has it that
way, provided the body doesn't nest more than two levels and fits in
the line length limit.

Top level forms may or may not have blank lines between them depending on
whether the input code spaces them out. Functions defined inside a
body form get empty lines spacing them out as well.

Similarly `if` forms and arrow forms will occasionally be allowed to
be one line if the original code had them as one-liners.

## Configuration

The line length defaults to 80 columns and can be changed with a
`.fennelfmt.json` file; see the [README](README.md#configuration) for
discovery rules and the full list of settings. Body indentation defaults
to 1 column and wrapped call arguments are block-indented, keeping nested
code compact and continuation lines stable; `indent`, `align-calls`, and
`trailing-newline` change those. Output ends with a newline by default.
Configuration also lets third-party macros opt into the styles described
above through `extra-forms`, `form-patterns`, and `unknown-form-style`. The
default classification is inherited from upstream `fnlfmt`, while
indentation, call alignment, sorting, and quote style have their own
fennelfmt defaults; a config file can change what it names or overrides.

`sort-destructuring` sorts the keys of destructuring tables in binding
positions, and `sort-imports` sorts contiguous runs of top-level imports
(`import-macros`, then `require-macros`, then `require`, each by module
name). Both are enabled by default so that destructuring keys and import
groups have a deterministic order across a codebase; set them to `false`
to disable them. See the
[README](README.md#sorting-destructuring-and-imports) for examples and the
limits (patterns with comments are not sorted, and imports are never moved
across other forms).

`quote-style` selects the character used for quote sugar: `"apostrophe"`
(the default, `'x`) or `"backtick"` (`` `x ``). Apostrophe is the default
because `'x` is the conventional, most compact Fennel quote shorthand; both
forms parse to the same `(quote ...)` form.

The repository's own [`.fennelfmt.json`](.fennelfmt.json) lists every key and the
full default classification table as a reference.
