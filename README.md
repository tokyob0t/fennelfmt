# fennelfmt

Format your Fennel!

> **This is a fork.** Upstream is
> [`~technomancy/fnlfmt`](https://git.sr.ht/~technomancy/fnlfmt) on SourceHut.
> This fork is maintained by [@tokyob0t](https://github.com/tokyob0t) at
> <https://github.com/tokyob0t/fennelfmt> and adds configuration plus
> opinionated defaults that diverge from upstream (compact one-space bodies,
> block-indented calls, enabled sorting of destructuring and imports, and
> apostrophe quote sugar). See [Fork notes](#fork-notes).

## Usage

    $ make install PREFIX=$HOME # or sudo make install in /usr/local
    $ ./fennelfmt mycode.fnl # prints formatted code to standard out
    $ ./fennelfmt --fix mycode.fnl # replaces the file with formatted code
    $ ./fennelfmt --check mycode.fnl # checks if the file is formatted
    $ ./fennelfmt --diff mycode.fnl # prints a unified diff; exits 1 if needed
    $ ./fennelfmt --quiet --check mycode.fnl # no output, exit status only
    $ ./fennelfmt --indent mycode.fnl # print with indentation fixed only
    $ curl localhost:8080/my-file.fnl | ./fennelfmt - # pipe to stdin
    $ cat my-file.fnl | ./fennelfmt --stdin # same, explicit

You can skip reformatting of top-level forms by placing a comment
before them. This does not work for nested forms.

```fennel
(fn this-function [can be formatted ...]
  ...)

;; fennelfmt: skip
(local this-table ["benefits"          :from
                   "different kind of" :FORMATTING
                   "because of"        :reasons])

(fn this-function [will-be]
  (formatted :normally "again, haha"))
```

### Neovim (conform.nvim)

Install `fennelfmt` so it is on your `PATH`, then register it as a custom
formatter. Conform pipes the buffer over stdin by default, so it needs `-`
(or `--stdin`) explicitly:

```lua
require("conform").setup({
  formatters = {
    fennelfmt = {
      command = "fennelfmt",
      args = { "-" },
      stdin = true, -- conform's default, shown for clarity
    },
  },
  formatters_by_ft = {
    fennel = { "fennelfmt" },
  },
})
```

With lazy.nvim, use the same fields in the plugin's `opts`:

```lua
{
  "stevearc/conform.nvim",
  opts = {
    formatters = {
      fennelfmt = { command = "fennelfmt", args = { "-" }, stdin = true },
    },
    formatters_by_ft = { fennel = { "fennelfmt" } },
  },
}
```

## Configuration

By default `fennelfmt` uses its own opinionated defaults (which diverge from
upstream `fnlfmt`). Optional settings live in a `.fennelfmt.json` file; it is
parsed and validated, never evaluated:

```json
{
  "version": 1,
  "style": "default",
  "line-length": 80,
  "indent": 1,
  "align-calls": false,
  "trailing-newline": true,
  "no-comments": false,
  "extra-forms": {},
  "form-patterns": [],
  "unknown-form-style": "call",
  "infer-macros": true,
  "sort-destructuring": true,
  "sort-imports": true,
  "quote-style": "apostrophe"
}
```

These defaults deliberately diverge from upstream `fnlfmt`: one-space bodies
and block-indented calls keep nested code compact and continuation lines
stable, sorting destructuring keys and import groups makes output
deterministic, and apostrophe quote sugar uses the conventional Fennel quote
shorthand. To restore the upstream style, set `"indent": 2`,
`"align-calls": true`, `"sort-destructuring": false`,
`"sort-imports": false`, and `"quote-style": "backtick"`.

One config file is selected, without merging:

1. `--config PATH`, if given;
2. otherwise the path in `FENNELFMT_CONFIG`, if set;
3. otherwise the nearest `.fennelfmt.json` found by walking up from the file's
   directory.

There is no user-level config file. `--no-config` ignores every config file.
Command line flags such as `--no-comments` override values from the selected
file. Unknown keys, unsupported versions, and malformed files fail with a
message that includes the file and exit with status 1.

If you are migrating from `fnlfmt`, create a `.fennelfmt.json` config file and
rename `FNLFMT_CONFIG` to `FENNELFMT_CONFIG`. The legacy `;; fnlfmt: skip`
comment is still accepted.

Available settings:

| Key                    | Type    | Default     | Meaning                                  |
|------------------------|---------|-------------|------------------------------------------|
| `version`              | number  | `1`         | Config format version; must be `1`.      |
| `style`                | string  | `"default"` | Preset: `"default"`, `"wide"`, or `"block"`. |
| `line-length`          | number  | `80`        | Column after which calls are wrapped.    |
| `indent`               | number  | `1`         | Body indentation width.                  |
| `align-calls`          | boolean | `false`     | Align wrapped call arguments under the first argument. |
| `trailing-newline`     | boolean | `true`      | End formatted output with a newline.     |
| `no-comments`          | boolean | `false`     | Strip comments, like `--no-comments`.    |
| `forms`                | object  | built-in    | Replace the built-in classification table. |
| `extra-forms`          | object  | `{}`        | Add or override classifications.         |
| `form-patterns`        | array   | `[]`        | Ordered `[pattern, style]` pairs.        |
| `unknown-form-style`   | string  | `"call"`    | Style for forms that match nothing else. |
| `infer-macros`         | boolean | `true`      | Infer macros from naming conventions.    |
| `sort-destructuring`   | boolean | `true`      | Sort keys of destructuring tables.       |
| `sort-imports`         | boolean | `true`      | Group and sort import forms.             |
| `quote-style`          | string  | `"apostrophe"` | Quote sugar character: `"apostrophe"` or `"backtick"`. |

Presets bundle options that are commonly changed together:

| Preset    | Sets                                      |
|-----------|-------------------------------------------|
| `default` | No preset overrides; uses the fennelfmt defaults. |
| `wide`    | `"line-length": 100`.                     |
| `block`   | `"align-calls": false`.                   |

Explicit keys in the config file or on the command line override the preset.

Each entry in `forms` and `extra-forms` maps a form name to a style:

| Style          | Behavior                                                        |
|----------------|-----------------------------------------------------------------|
| `call`         | Normal function call.                                           |
| `body`         | Body form; arguments after the first are indented as a body.    |
| `binding`      | Body form whose first argument is a binding table (`let`, `each`). |
| `function`     | Definition with a name and argument list (`fn`, `fn/a`).        |
| `match`        | Clause-pairing form (`match`, `case`).                          |
| `conditional`  | Condition/result pairing (`if`).                                |
| `threading`    | Arrow-like form with each step aligned (`->`).                  |
| `sequence`     | Body form with one argument per line, aligned.                  |
| `block`        | Body form that always starts on a new line (`do`).              |
| `maybe-body`   | Body or call depending on the original layout.                  |

`forms` replaces the built-in table entirely; use `extra-forms` to extend
it. `form-patterns` entries are checked before the built-in naming
conventions, so a pattern can also override one of them. Setting
`infer-macros` to `false` disables only those built-in conventions, not
Fennel's own syntax table.

```json
{
  "extra-forms": {
    "my/with-db": "binding",
    "defcomponent": "function"
  },
  "form-patterns": [["^ui/", "body"]],
  "unknown-form-style": "call"
}
```

Use `fennelfmt --print-config FILE` to see the effective settings and where
each one came from. The repository's own `.fennelfmt.json` spells out every
key and the full default classification table as a reference.

### Sorting destructuring and imports

Two options reorder names predictably. Both are enabled by default; set them
to `false` in a config file to preserve the original order.

`sort-destructuring` sorts the string keys of destructuring tables,
including nested tables and the patterns in `fn`/`λ` argument lists,
`let`/`with-open` bindings, and the binding vectors of `each`, `icollect`,
`collect`, `accumulate`, and `faccumulate`. Table literals in value position
are never touched:

```fennel
(local {: field4 : field2 : field1 : field3} (require :my-module))
(fn [{: wawawawawawwa : another-field} param] ...)
```

becomes

```fennel
(local {: field1 : field2 : field3 : field4} (require :my-module))
(fn [{: another-field : wawawawawawwa} param] ...)
```

`&as` stays at the end. A pattern that carries comments is left in its
original order, so comments keep their position.

`sort-imports` sorts contiguous runs of top-level imports: `import-macros`
first, then `require-macros`, then `local name (require ...)` and bare
`(require ...)`, each group ordered by module name. A trailing comment moves
with its import. A blank line, a comment on its own line, or any other form
ends the run, so imports are never hoisted across code.

```fennel
(local b (require :b))
(require-macros :zmacros)
(import-macros {: z : a} :amod)
(local a (require :a))
```

becomes

```fennel
(import-macros {: z : a} :amod)
(require-macros :zmacros)
(local a (require :a))
(local b (require :b))
```

## Development

    $ make         # build the self-contained bundled fennelfmt executable
    $ make test    # run the golden-file and CLI test suite
    $ make clean   # remove build artifacts

The build compiles with the vendored `fennel` (set `FENNEL`/`FENNEL_OPTS` to
override) and bundles all dependencies into the single `fennelfmt` script, so
it does not depend on a system-wide Fennel install. The JSON dependency lives
in `deps/json.lua` and is inlined by `--require-as-include`.

Releases are cut by pushing a version tag, for example:

    $ git tag 0.6.0
    $ git push origin 0.6.0

The `Release` workflow builds the self-contained `fennelfmt` script and
attaches it together with the man page to the GitHub release.

## Description

The goal of `fennelfmt` is *not* to be The One Formatter that all Fennel
programmers use to format their code. We assume that most of the time,
Fennel programmers will use a text editor that already knows how to
indent code correctly, and that `fennelfmt` supplements existing editor
support in cases where for whatever reason the editor functionality
cannot be used. This means that `fennelfmt` should be treated as one
implementation of the standard format rather than being canonical itself.

The presentation defaults are fennelfmt's own: one-space bodies and
block-indented wraps keep nested code compact and stable, sorting makes
destructuring and imports deterministic, and apostrophe quote sugar matches
common Fennel style. The formatter still aims to be correct for standard
Fennel; the optional `.fennelfmt.json` file adjusts those presentation
settings (and can restore the upstream style) and lets third-party macros
opt into the same layout rules; see [Configuration](#configuration). When it comes to where the line breaks are
inserted, it tries its best, but there are certainly cases where a human
could do better. Sometimes when it comes to line breaks it will defer to the
existing code where possible.

## Known issues

* Comments will not be wrapped.
* Single-semicolon full-line comments will not be changed to double-semicolon.
* When using fennelfmt as a library, it may modify the AST argument.
* Function argument lists will be displayed one-per-line if they can't
  all fit on one line. (This is inherited from `fennel.view`.)

Some of the issues are inherent to this approach, or at least cannot
be fixed without major changes:

* Page breaks and other whitespace will not be preserved.
* Macros that take a body argument but aren't built-in will only be indented
  as such if their name starts with `with-`, `def`, `fn/`, or `λ/`. Functions
  which use this naming convention will be indented like `let`.

## Other functionality

The file `src/indentation.fnl` contains functionality for implementing
heuristic-based indentation which does not use a parser. This can be
useful for text editors where you want to be able to indent even in
cases where the code does not parse because it's incomplete.

The file `src/macrodebug.fnl` contains a replacement for Fennel's
`macrodebug` function which pretty-prints the macroexpansion using the
full formatter.

## Fork notes

This repository is a **fork** of
[`fnlfmt`](https://git.sr.ht/~technomancy/fnlfmt), originally written by Phil
Hagelberg and contributors. The upstream project is hosted on SourceHut;
GitHub's fork UI cannot link a repository to a non-GitHub upstream, so the
relationship is documented here and in the repository description instead.

Remote layout:

* `upstream` → <https://git.sr.ht/~technomancy/fnlfmt> (read-only reference)
* `origin` → <https://github.com/tokyob0t/fennelfmt>

### Divergence policy

* Defaults intentionally diverge from upstream: one-space bodies,
  block-indented wrapped calls, destructuring and import sorting enabled, and
  apostrophe quote sugar. These defaults keep nested code compact, make
  ordering deterministic, and use common Fennel conventions; configuration
  can restore the upstream style.
* All work happens on feature branches and lands on `main` through pull
  requests, even for small changes.
* Fork-specific changes are kept as isolated as possible so upstream patches
  stay easy to rebase:

      git fetch upstream
      git rebase upstream/main

## Contributing

For this fork, open an issue or pull request at
<https://github.com/tokyob0t/fennelfmt>.

Upstream contributions still go directly to the maintainer or the
[Fennel mailing list](https://lists.sr.ht/%7Etechnomancy/fennel).

Please see [my contributing guide](https://technomancy.us/contributing)
for more details.

## License

Copyright © 2019-2026 Phil Hagelberg and contributors

Released under the MIT license; see LICENSE.
