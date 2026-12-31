# Architecture

ensign turns a struct a program declares into a parser, help pages, completion scripts and manual pages, all built at
compile time. The README says what a declaration means on the command line; this page says how the code is laid out
and why the choices are what they are. Change it with the code.

Runtime closure: ensign → xenoglyph (terminal columns) and aegis (checked scalars and their text) → std. Parsing a
slice, help and completion scripts need no operating system; `process.zig` alone reads the process and its terminal.

## Modules

| File | Holds |
|---|---|
| `spec.zig` | The declaration a program writes: `Spec(T)`, `Option`, `Command`, the relations' types |
| `model.zig` | The declaration read at compile time: each command's options, positionals and subcommands, each option's `Kind` (`flag`, `count`, `single`, `list`, `several`); every declaration error is a compile error here |
| `kinds.zig` | What a value's type is: `integer`, `float`, `boolean`, `enumeration`, `text`, `checked`, `duration`, `size`, `custom`, `none` |
| `value.zig` | One value from its text (`read`), back to text (`write`), and the words for what was expected (`expected`) |
| `lookup.zig` | Names to numbers: a table built at compile time, a few names compared in turn, more by one hash and usually one comparison |
| `origin.zig` | What gave each field its value: `Origins(T)`, shaped as the arguments |
| `parse.zig` | The command line read once against the model, one frame per command |
| `diagnostic.zig` | What went wrong, in words, with the nearest known name, and the warnings of what is deprecated |
| `outline.zig` | What a person reads about a command: its sections, each row's term in marked pieces, its help and notes |
| `help.zig`, `text.zig` | Usage lines and help pages (`Pages(chain, names)`, one comptime page per command), wrapped by Unicode line breaking, never inside an ASCII word |
| `files.zig` | Arguments read from a file, within the declaration's bounds |
| `mistake.zig` | A mistake the program finds, made into the parser's `Diagnostic` |
| `complete.zig`, `complete/tree.zig` | Scripts for bash, zsh, fish, PowerShell, Elvish and Nushell from one tree of nodes keyed `path:spelling` and `path:#n` |
| `completer.zig` | Completions the program answers itself (`ENSIGN_COMPLETE`) |
| `man.zig`, `markdown.zig` | The outline as roff with the man(7) macros, and as CommonMark |
| `render.zig` | A value written back as the arguments that parse to it |
| `process.zig` | `parseOrExit`, `parseOrExitWith`, `exitWith`, `parseArgs`, `terminalStyle`, `terminalWidth` |

## One path per value

A value's type decides how it is read, through one path: `kinds.of(V)` names its `Kind`, and `value.read`,
`value.write` and `value.expected` act on it. The parser, help's `[default: ...]`, `render`, completion's kind and
the man page all go through that path, so a type is read and written the same way everywhere.

aegis values are recognised by the `aegis_scalar` literal their type publishes (contract 1), never by name. A type
of any package reads itself the same way with an `ensign_value` literal, nothing imported:

- `.contract = 1`, `.expected` (completes "expected ..."), `.parse` (`fn ([]const u8) E!T` or `?T`), optionally
  `.refused` (words for each error of `E`, checked against `E` at compile time) and `.complete`. `format` is
  required, since help and `render` write every value. Both literals on one type, a later contract or words for an
  error `parse` never returns do not compile. Zig errors carry no payload, so every message is known at compile time.
- The value may borrow the argument, as text does; parsing without lists allocates nothing, and the suite holds it so.

## One outline per command

`outline.sections(chain)` is the one account of a command for a person: which rows there are, under which heading and in
which order, how each term is spelled, and the notes after its help (`[default: 4]`, `[requires: --cert]`). Help, the
manual page and the Markdown reference are three ways of writing it, so none can say what another does not.
The completion scripts read the same model through their own tree, since they need what a reader is not shown: hidden
spellings, and what each takes.

- **Groups.** An option's and a command's `section` name the heading it stands under. `groups` gives the headings an order and a line
  of text; once a command declares any, a `section` that is not among them does not compile, so a misspelt heading is
  an error and not a second section. Commands and options never share a heading, the built-in flags and `@<FILE>` included.
- **Values.** `values` gives an enum's values their help. It stands on the option and not on the enum, so an enum from
  another package can have it, and each name is checked against the enum. Values with help are listed one a line, and
  every shell that shows a description shows it. Aliases and `ignore_case` stand there too, so one word is read as two
  values only where the declaration does not compile. Completions offer the names alone.
- **Aliases** are shown beside the name, `hidden_aliases` nowhere: a name kept for old scripts is not advice.
- **Deprecated** is hidden, read, and said when it is used. The parser prints nothing: it adds a `Warning` to the caller's list, once an
  option, and `parseOrExit` alone writes them, after the arguments have parsed. The text is what to do instead, so none can be left out.
- **Details** are the one difference between `-h` and `--help`. A page without any is the same page for both, so
  nothing is ever left out unsaid; the brief page ends by naming the long one.
- **Help that nobody asked for** (`help_when_empty`) is a mistake's answer, not a request's: standard error, status 2. A script that
  loses its arguments fails.
- **Colour** is a property of the output: `Style` holds the width and whether to colour, and `terminalStyle` reads both
  from the file, `NO_COLOR` and `TERM`. The pieces of a term carry what they are, never a colour, so width is
  measured on text without escapes.
- **The help subcommand** is off until `help_command` names it, since it takes a name from the program's own commands. It walks the
  names after it to a page and asks nothing else of them; the completion tree holds it as commands with nothing but
  commands below.

## Options that commands share

A field that is a struct and no value (`spec.isShared`) is options of the command that holds it. `model.info` puts them among
the command's own, each `Opt` with its final spelling and the `path` of fields that leads to it, so the parser, help, the
scripts and `render` see one flat list and know nothing of structs but how to reach a field. `Info.parts` are the
structs themselves, the command's arguments first: each declares its own relations, which are read part by part.

- **The prefix is the command's to give,** not the struct's, as two commands may hold it under two names. Short names go with it: a
  letter has no place for a prefix, and one struct held twice would name each letter twice.
- **The struct is always there.** `?Db` would have to say which of its options make it so; an optional field inside says it plainly.
- **What is a command's is refused in it:** a name, a version, examples, groups, subcommands.

## What an option takes

- **A value that may be left out.** `bare` holds, for an option, the value it takes when given alone. It is typed as
  `implies` is, by `Partial(T)`, so the compiler reads it. Such an option takes a value only when attached
  (`--color=never`, `-cnever`), as getopt's optional arguments do: a separate word is never guessed at.
- **Several values.** `[N]T` takes N: the type says how many, and the value holds them without an allocation. A
  `delimiter` puts them in one argument instead, which is also what lets a variable give them. A list
  option does not take an open number of words an occurrence: where they end would depend on what follows. `least` and
  `most` count a list's values over all its occurrences, when it is given at all; its default is empty or within them.

## The parse

One walk over the arguments, each option's code its own comptime branch. `Frame.finish` settles a command in this
order, each step reading what the last settled: lists, `conflicts`, the environment, `implies` (to a fixed point, so
an implied option implies in turn), `requires`, `required_groups` (exactly one given where the group also conflicts),
required options, positionals. Given means the command line or the environment; the command line wins over the
environment, the environment over an implied value, and that over the default (an implied value is a conditional
default). A missing need is `MissingOption` with the problem `required_by` or `missing_one`, so `Error` keeps its set.
An option given `alone` is checked first, against what
the command line gave and not the environment, which nobody typed beside it; it lifts `requires` and
`required_groups`. It cannot lift a field without a default, whose value would be undefined, so the two do not compile in one command.
*Required unless* another is given is a required group of both, and has no name of its own.
A `requires` with `when` applies only while the options named there hold those values, whatever gave them.

- **Where a value came from.** `Options(T).origins` points at an `Origins(T)`, a struct of the same fields that holds an
  `Origin` for each. It is beside the value and not in it, so the arguments' type stays plain and a program that does not ask pays one
  null check a command. It is what lets a program put a configuration file between the environment and the defaults.
- **The program's own mistakes.** Much can only be judged after parsing: a file that is not there, a number past the machine's
  cores. `mistake` makes the parser's `Diagnostic` from the parsed value, which says which command was chosen, and
  the field at fault; `exitWith` prints it as `parseOrExit` does. There is no check hook in the
  declaration: it would run before the program can open anything, and be a second way.
- **Several names.** `multicall` puts the subcommand's name before the arguments where the process was started under it, in
  `parseArgs`, which alone sees the name; the parser, its messages and its help know only `box ls`. A completion script is for the
  program's own name.
- **Arguments from a file.** `argument_files` turns `@path` into the lines of that file, one argument a line with no quoting,
  only where the parser would read an option, a command or a positional: never as an option's value, after `--`, or as one
  of the arguments passed on as given, the first included, since the program wrapped may read `@path` itself. The declaration states the most bytes, over all the files of one command line, and the
  deepest nesting; neither has a default. The cursor that reads files exists only for a declaration that asks.

## Completion

Scripts are static and hold the whole tree: each finds the command the line is in by skipping options and their
values as the parser does, then offers spellings, subcommands, enum values, or files, directories and programs where
a `hint` says so. The walk ends its reading of options and subcommands where the parser does: at `--`, at the name of an
external command, and where a raw positional begins. Options, subcommands and enum values never start the program.

Where only the program knows the values, a field's `complete` (or its type's `ensign_value.complete`; the field's
wins) answers. The script runs the command as typed with `ENSIGN_COMPLETE=1:<key>`, the words before the cursor and
then the word being completed; the program prints one candidate a line, a tab before its description. The key is
already known to the script, so the program does not walk the line again. `1` is the protocol's version: a script and
a program of different protocols refuse each other. `parseArgs` returns the request as `Outcome.complete`, the same
shape as `.help` and `.version`. Answering it takes the variable out of the environment map the completer is given, so
a program the completer starts with that map does not take the request for its own. A completer that cannot answer calls
`fail`; the message goes to standard error, which scripts discard and a person running the line by hand reads.

Each script quotes by its own shell's rules, in one function of its file: names are held to letters, digits, `-`, `_`, `.`
and `+` by the model, and help text may be anything. Control characters in help are written as spaces. An option that takes
its value only attached is a flag to the walk, and its value is asked about as `path:--name=`; one that takes N values has
`path:--name#`, the number. Elvish and Nushell have no matching syntax the scripts could share with another shell, so each
has the walk in its own language. Nushell hands its one external completer a record since 0.116 and handed it the words
before; the script takes either, and gives the completer it replaced the form that one reads.

## Manual pages

`writeManPage(T, writer, options)` writes one command's page (NAME, SYNOPSIS, DESCRIPTION, commands, arguments and
options by help's sections, global options, ENVIRONMENT, EXAMPLES, the declaration's sections, VERSION, SEE ALSO);
`commands(T)` lists every command's path, so the program writes `prog.1`, `prog-build.1`. ensign writes text and never
files. Escaping: `\` as `\e`, `"` as `\(dq`, a leading `.` or `'` guarded by `\&`, `-` as `\-` (groff would make it a
hyphen) but bare in the section, date, source and manual of `.TH`, so mandoc reads the date. Running text is broken at
its spaces into source lines of at most 80 bytes, a longer word whole. The check is mandoc: pages word for word and
clean under `mandoc -T lint -W all`.

`writeMarkdown(T, writer, options)` writes a command and those below it as one CommonMark document, a heading each. Text is
escaped so that it reads as it is written, never as markup: a declaration's help is plain text everywhere else.

## Rules

- A declaration that cannot be parsed unambiguously does not compile, and the error names the field.
- No abbreviated long options, no configuration files, no files written.
- Arguments are bytes; on Windows std decodes the command line to WTF-8, and messages show bytes that are not
  printable UTF-8 as `\xNN`.

## The bar

Measured against clap 4.6 on the same command lines: parsing at or below clap's time; a custom type costs its own
`parse`; relations cost nothing when none are declared; a dynamic completion answer within 2x of clap's
`CompleteEnv`, process start included; manual pages at least as fast as clap_mangen. Timings are taken on a quiet
machine; CI compiles the benchmarks and times nothing.
