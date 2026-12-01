# ms-roclang

**Roc-lang experimentation.** A port of [`ms` (micro-swiss)](https://github.com/ertyurk/micro-swiss), my Rust CLI of small developer utilities, to [Roc 0.1.0](https://www.roc-lang.org) on the [basic-cli](https://github.com/roc-lang/basic-cli) platform. The goal was to find out what a real, multi-module Roc program looks like after the 0.1.0 rewrite: 29 commands, about 5,400 lines, no dependencies beyond the platform.

> **Status: written to be read, not yet compiled.** Every construct was checked against the official 0.1.0 examples, the language reference and the builtin and platform sources, and the hashing, calendar and QR math was verified against known test vectors outside Roc. But the code has never been through the compiler, so expect `roc check` to find things on the first run.

## Running it

```sh
roc check main.roc          # type-check everything
roc test main.roc           # run the expects (about 300 of them)
roc build main.roc          # build the executable
./main hash "hello" md5
echo "Fix: urgent bug" | ./main branch
./main --help
```

Text commands take their input as an argument or from stdin.

## Layout

```
main.roc        Entry point. Turns error tags into messages and exit codes.
Cli/            What commands share for talking to the outside world.
  Args            OS arguments as text
  Input           Text from an argument, or else from stdin
  Clipboard       Print a result and copy it (pbcopy, wl-copy, xclip, xsel)
  Files           File reading with user-facing errors
  Style           ANSI colors
Commands/       One module per command, plus the registry that lists them.
  Registry        Help, version, and dispatch to the command modules
  <Name>Cmd       A command: summary, usage, run!, its pure logic, its tests
Lib/            Pure building blocks. No I/O, no knowledge of the CLI.
  Ascii Utf8 Text Hex Base64      text and encodings
  Md5 Digest                      hashing (SHA-256 is a Roc builtin)
  Calendar                        civil dates and epoch seconds
  JsonValue Yaml Toml             a dynamic document tree and three syntaxes for it
  LineDiff                        LCS diff and hunks
  Regex                           a backtracking regex engine
  ReedSolomon QrCode              QR code generation
```

Dependencies point one way: `main` → `Commands` → `Cli` and `Lib`. `Lib` imports nothing but itself.

## How it is put together

**Every command has the same shape.** A command module exposes `summary`, `usage` and `run! : List(Str) => Try({}, _)`. `run!` only matches arguments, does I/O and calls pure functions; the logic lives in those pure functions, with `expect`s at the bottom of the file. [`Commands/BranchCmd.roc`](Commands/BranchCmd.roc) is the smallest complete example.

**Errors are tags until the very edge.** Nothing below `main.roc` prints an error or exits. Functions return tags such as `InvalidInput(Str)`, `IoError(Str)` or `Usage(Str)`, `?` carries them up, and `main!` is the one place that turns them into `Error: ...` on stderr and an exit code. This is the pattern the Roc docs recommend, and open tag unions make it free: no error enum to maintain, each `run!` just returns `Try({}, _)`.

**No dependencies, so some things are hand-written.** Roc's ecosystem is young. JSON-as-a-tree, YAML, TOML, MD5, regex, line diff and QR codes had no package to reach for, so `Lib/` implements the subset each command needs.

## Commands

| Command | Arguments | What it does |
| --- | --- | --- |
| `base64` | `<encode|decode> [TEXT]` | Base64 encode or decode text |
| `branch` | `[TEXT]` | Text to a Git branch name |
| `case` | `<type> [TEXT]` | upper, lower, title, camel, pascal, snake, kebab, constant |
| `checksum` | `<FILE> [md5|sha256]` | File checksum |
| `clean` | `swaps` | Delete Neovim swap files |
| `color` | `<VALUE> [hex|rgb|hsl]` | Convert colors |
| `convert` | `<json|yaml|toml> [INPUT]` | Convert between JSON, YAML and TOML |
| `cron` | `<EXPR>` | Describe a cron expression |
| `date` | `<add|sub> <DATE> <DAYS>` | Date arithmetic |
| `db` | `<postgres://...>` | SQL prompt (through `psql`) |
| `diff` | `<FILE1> <FILE2>` | Colored line diff |
| `env` | `<FILE>` | Show a .env file with secrets masked |
| `epoch` | `[TS|now|DATE]` | Epoch timestamps to dates and back |
| `filesize` | `<FILE|BYTES>` | Human-readable size |
| `flatten` | `[TEXT]` | Remove newlines |
| `hash` | `[TEXT] [md5|sha256]` | Hash text |
| `http` | `<METHOD> <URL> [BODY]` | Make an HTTP request |
| `inspect` | `[TEXT]` | Bytes, characters, lines, words, code points |
| `ip` | `[local|public|both]` | Show IP addresses |
| `json` | `<pretty|minify> [JSON]` | Format JSON |
| `jwt` | `<TOKEN>` | Decode a JWT |
| `password` | `[LENGTH]` | Random password |
| `port` | `<check|listen> <PORT>` | Check or listen on a local port |
| `qr` | `[TEXT]` | QR code in the terminal |
| `regex` | `<PATTERN> [TEXT]` | Test a regular expression |
| `run` | `<FILE> [-- ARGS]` | Run a file by its extension |
| `tree` | `[PATH] [-f] [-L N]` | Directory tree, gitignore-aware |
| `url` | `<encode|decode|parse> [TEXT]` | URL encoding and parsing |
| `uuid` | `[v4|v7]` | Generate a UUID |

## Notes on Roc 0.1.0

What I liked:

- **Tags and `Try` for errors.** Returning `Err(InvalidInput("..."))` without declaring anything, and matching on it at the edge, is the best error story I have used. `?` with a mapper (`expr ? |_| InvalidInput("...")`) keeps conversions on one line.
- **Purity in the types.** `->` is pure and `=>` is effectful, with `!` in the name. It pushes you to keep I/O thin: in this repo almost everything worth testing ended up pure by default.
- **`expect` next to the code.** Tests are one-liners at the bottom of each module and `roc test` runs them. No test harness, no test module.
- **Static dispatch.** `text.trim().split_on(",")` reads like methods but is plain functions on the type's module, and it works for your own types too (`document.to_pretty()`).
- **Pattern matching goes far.** List patterns with rests, byte literals (`'%'`), guards, and string patterns with captures (`"*/${step}"`) replaced most hand-written scanning.
- **Type modules.** One file, one type, its functions inside `.{ }`. Private helpers are just top-level definitions outside the block. Opaque (`::`) versus nominal (`:=`) is a one-character decision.
- **Batteries where it matters.** `Dec` for exact decimals, `Crypto.SHA256`, and a platform with files, processes, TCP, TLS, HTTP and SQLite.
- **Imperative code when it is clearer.** `var $x`, `for` and `while` exist and stay local to a function, so MD5 and the QR matrix did not need to be folds.

What got in the way:

- **The ecosystem.** No packages yet for regex, YAML, TOML, QR, PostgreSQL or a clipboard. Fine for an experiment, a real cost otherwise.
- **Platform gaps.** basic-cli cannot tell a terminal from a pipe, has no UDP and cannot list network interfaces. See the differences below.
- **Dynamic JSON.** The builtin JSON support decodes into a known type. A tool that formats *any* JSON needs its own tree (`Lib/JsonValue.roc`).
- **Strings are opaque UTF-8.** There is no `char` and no string ordering, so anything character-level goes through `to_utf8()` and bytes. `Lib/Utf8.roc` and `Lib/Ascii.roc` exist because of that.
- **Little prior art.** 0.1.0 changed most of the syntax, so older tutorials and Q&A are misleading. The examples repo and the builtin source were the reliable references.

## Differences from the Rust original

| Area | Rust | Here |
| --- | --- | --- |
| Missing input | Reads stdin only when it is piped | Always reads stdin when the argument is missing (no TTY detection) |
| Colors | Off when piped | Always on |
| `case`, `branch` | Unicode-aware | ASCII rules; other characters pass through unchanged |
| JSON objects | Keys sorted | Keys keep their source order |
| `convert` | Full YAML and TOML | The common subset: no anchors, block scalars or multi-line strings |
| `regex` | The `regex` crate | Own engine: ASCII classes, no lookaround, backreferences or Unicode classes |
| `qr` | Any size, best mask | Byte mode, level M, up to 213 bytes, fixed mask |
| `db` | Native PostgreSQL driver | Runs `psql` once per query |
| `ip local` | UDP socket trick | Asks `ipconfig` (macOS) or `hostname` (Linux) |
| `epoch` | Also prints local time | UTC only (no time zone data) |
| `port listen` | Prints the peer address | Counts connections |
| `password` | CSPRNG stream | One OS random number per character |
| Shell completions, man page | Generated by clap | Not ported |

## Next steps

1. Run `roc check` and fix what the compiler finds.
2. Try the official [`roc-lang/unicode`](https://github.com/roc-lang/unicode) package for case conversion.
3. Stream `tree` output instead of building it in memory.
