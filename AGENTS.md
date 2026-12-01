# AGENTS.md

Guidance for AI agents (and people) working in this repository.

## What this is

`ms` is a CLI of small developer utilities, ported from Rust to **Roc 0.1.0** on the **basic-cli 0.28.1** platform as a language experiment. Read `README.md` first for the layout and the known differences from the original.

The code was written without running the compiler. If you have `roc` available, `roc check main.roc` is the first thing to do, and fixing what it reports takes priority over anything else.

## Commands

```sh
roc check main.roc     # type-check; run after every change
roc test main.roc      # run all expects
roc fmt .              # format (tabs for indentation)
roc build main.roc     # build the executable
```

## Layout and dependency rules

```
main.roc     the only place that prints errors and picks exit codes
Commands/    <Name>Cmd.roc per command + Registry.roc
Cli/         shared I/O helpers: Args, Input, Clipboard, Files, Style
Lib/         pure code: parsers, encoders, algorithms
```

- `Lib/` is pure. No `pf.` imports, no `!` functions, nothing about commands or arguments.
- `Cli/` may import the platform, never `Commands/`.
- `Commands/` may import `Cli/` and `Lib/`. Command modules do not import each other; only `Registry` imports them.
- If two commands need the same logic, it moves to `Lib/`.

## Conventions

**Modules.** One type module per file, named like the file. Namespaces with no data are `Name :: [].{ ... }`. Public functions go inside the `.{ }` block; private helpers are top-level definitions below it. Tests (`expect`) go at the bottom.

**Commands.** Every command module exposes exactly this, plus its pure functions:

```roc
summary : Str
usage : Str
run! : List(Str) => Try({}, _)
```

`run!` matches the argument list, reads input, calls pure functions and prints. Anything worth testing is a pure function with expects. Unexpected arguments return `Err(Usage(usage))`.

**Errors.** Return tags, never print-and-exit. The tags `main.roc` knows how to report:

| Tag | Shown as |
| --- | --- |
| `InvalidInput(Str)` | `Error: Invalid input: ...` |
| `IoError(Str)` | `Error: I/O error: ...` |
| `InvalidJson(Str)` | `Error: JSON error: ...` |
| `InvalidPattern(Str)` | `Error: Regex error: ...` |
| `ParseError(Str)` | `Error: Parse error: ...` |
| `DatabaseError(Str)` | `Error: Database error: ...` |
| `HttpError(Str)` | `Error: HTTP error: ...` |
| `Failed(Str)` | `Error: ...` |
| `Usage(Str)` | `Usage: ...`, exit code 2 |

Library functions return their own descriptive tags (`[InvalidHex]`, `[TooLong(U64)]`); the command converts them with `? |_| InvalidInput("...")`. A new kind of error needs a new arm in `main.roc`.

**Naming.** `snake_case` values and functions, `PascalCase` types and tags, `!` suffix on anything effectful. Booleans read as questions (`is_last`, `show_files`). No abbreviations: `directory`, not `dir`.

**Comments.** `##` doc comments on public functions say what the function promises, not how. `#` comments explain why a line is the way it is. No comments that repeat the code.

**Style.** Tabs. Annotate every top-level definition. Prefer `match` on shapes over index arithmetic, pipelines of `List` functions over loops, and loops (`var $x`, `for`, `while`) where a fold would be harder to read.

## Adding a command

1. Create `Commands/<Name>Cmd.roc`. Copy `Commands/BranchCmd.roc` for a text command or `Commands/ChecksumCmd.roc` for one that reads files.
2. In `Commands/Registry.roc` add the import, a row in `commands` (keep it alphabetical) and an arm in `dispatch!`.
3. Add expects for the pure functions, including the error cases.
4. Add the command to the table in `README.md` and update the count in `Registry.roc`'s expect.

## Roc 0.1.0 notes

Most Roc material online predates 0.1.0 and uses syntax that no longer exists (`\x ->` lambdas, `when ... is`, `Task`, `Result`, backpassing, `|>` everywhere). Trust the [examples](https://github.com/roc-lang/examples), the platform's `examples/` folder and the builtin source over memory.

- Lambdas are `|a, b| expr`. Blocks are `{ ... }` and their last expression is the value.
- `match value { Pattern => expr }`. Patterns: tags, lists (`[first, .. as rest]`), byte literals (`'a'`), strings with captures (`"key=${value}"`), alternatives with `|`, guards with `if`.
- Errors are `Try(ok, err)` with `Ok`/`Err`. `expr?` returns early on `Err`; `expr ? |e| Tag(e)` maps the error first; `expr ?? default` unwraps with a fallback.
- Pure functions are `a -> b`. Effectful ones are `a => b` and their names end in `!`.
- Methods are static dispatch: `x.foo(y)` calls `foo` from the module of `x`'s type.
- `Name : T` is an alias, `Name := T` a nominal type, `Name :: T` an opaque one.
- Inside a `.{ }` block, sibling members are called unqualified, and a local with the same name as a member shadows it. Do not name locals after members.
- Numbers: `//` is integer division, `%` remainder. Conversions are explicit (`to_u64()`, `to_u8_wrap()`, `to_i64_try()`).
- `Str` has no characters and no ordering. Use `to_utf8()` and `Lib/Utf8`, `Lib/Ascii`, `Lib/Text`.
- Imports: `import pf.Stdout` (platform), `import Hex` (same folder), `import ../Lib/Hex as Hex` (another folder, alias required).
- String literals coerce to `Path` and `OsStr` where one is expected; runtime strings need `Path.utf8(s)` or `OsStr.from_str(s)`.

## Do not

- Add a dependency without asking. Being dependency-free is part of the experiment.
- Put I/O in `Lib/`, or logic worth testing in a `run!`.
- Print errors or exit anywhere except `main.roc`.
- Change a user-facing message without checking the Rust original: outputs mirror it on purpose.
