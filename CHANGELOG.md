# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.7.1] - 2027-01-02

### Added

- `ensign.Nearest`: the word nearest to a mistyped one, for names a program knows only as it runs, by the distance ensign's own suggestions take.

## [0.7.0] - 2026-12-31

### Breaking

- `ensign.Problem` has two new members, `too_few` and `too_many`: a `switch` over it without `else` needs the new prongs.

### Added

- `ensign.Shared`: options that several commands take, declared once as a struct each has a field of. `prefix` goes before their names, `env_prefix` before their variables, and `section` is their heading. The struct's own relations hold wherever it is held, a command's relations and `ensign.mistake` name its options as `.@"db.host"`, and `ensign.Origins` has its fields.
- `ensign.Value.aliases` and `ensign.Value.hidden_aliases`: further words read as a value of an enum, the first shown beside it in help and in suggestions.
- `ensign.Option.ignore_case`: an enum's values are read in any case.
- `ensign.Option.deprecated` and `ensign.Command.deprecated`: what to use in its place. It is hidden and still read, `ensign.parseOrExit` prints a warning to standard error and goes on, and `ensign.Options(T).warnings` takes each as an `ensign.Warning`.
- `ensign.Option.details` and `ensign.Spec(T).details`: what `--help`, the manual page and the Markdown reference show and `-h` leaves out, saying so in its last line. `ensign.HelpOptions.brief` writes the page of `-h`.
- `ensign.Option.hide_default` and `ensign.Option.hide_env`: help does not show the default, or the variable.
- `ensign.Spec(T).usage`: the usage line in the declaration's own words, or several.
- `ensign.Spec(T).help_when_empty`: a command given no argument answers with its help. `ensign.Help.asked` is then false, and `ensign.parseOrExit` writes the page to standard error and exits with status 2.
- `ensign.Option.least` and `ensign.Option.most`: how many values a list takes.
- `ensign.Option.alone`: an option beside which the command line gives nothing else, as `--list`.
- `ensign.Spec(T).multicall`: a process started under the name of a subcommand runs that one.

### Changed

- Development on preflight 0.27.3.

### Fixed

- A declaration of hundreds of options compiles, whichever of `ensign`'s functions reads it.

## [0.6.0] - 2026-12-29

### Breaking

- `ensign.Problem` (`ensign.Diagnostic.problem`) has a new member, `refused`: a mistake the program found. An exhaustive `switch` over it names it.
- `ensign.Diagnostic.write` and `ensign.Help.write` take an `ensign.Style` in place of a width: write `.{ .width = 80 }` for `80`, or what `ensign.terminalStyle` returns.
- `ensign.writeHelp` takes `ensign.HelpOptions` in place of a name and a width, writes the help of any command, and fails with `ensign.HelpError`: write `ensign.writeHelp(T, w, .{ .name = name, .style = .{ .width = width } })` for `ensign.writeHelp(T, w, name, width)`.
- `ensign.Diagnostic.page` and `ensign.Help.page` point at a page whose `writeUsage` and `writeHelp` take an `ensign.Style` in place of a width.
- `ensign.Options` is a function of the arguments' type: write `ensign.Options(T)` where the type is named; literals passed to `ensign.parse` and `ensign.parseArgs` stay as they are.
- `ensign.Error` and `ensign.ArgsError` have two new members, `ArgumentFile` and `Canceled`, and `ensign.Problem` has `argument_file`: a `switch` over them without `else` needs the new prongs.
- `ensign.Shell` has two new members, `elvish` and `nushell`: a `switch` over it without `else` needs the new prongs.
- An option whose `ensign.Option.section` is `Commands` does not compile in a command that has subcommands: the two would share a heading.

### Added

- `ensign.Option.hidden_aliases` and `ensign.Command.hidden_aliases`: names that parse and are shown nowhere.
- `ensign.Spec(T).bare`: the value an option takes when it is given without one, so that `--color` alone is `--color=always`. Such an option takes a value only when it is attached. Help, the manual page and the completion scripts know it.
- `ensign.mistake` and `ensign.Mistake`: a mistake the program finds in arguments that parsed, as the diagnostic the parser would give, with the command and the usage; `ensign.exitWith` prints a diagnostic as `parseOrExit` does and exits with status 2. `ensign.Diagnostic.message` holds words of the program's own.
- `ensign.Spec(T).groups` and `ensign.Group`: the headings of options and subcommands in help, in order, each with a line of its own; a `section` that names none of them does not compile. `ensign.Command.section` lists a subcommand under a heading, and a positional's `ensign.Option.section` is read, where it was ignored.
- `ensign.Option.values` and `ensign.Value`: help for the values of an enum, listed one a line in help and the manual page and shown beside the value by every shell that describes what it offers.
- `ensign.Style` and `ensign.terminalStyle`: the width help and mistakes are wrapped to, and whether they are coloured. `ensign.parseOrExit` and `ensign.exitWith` colour headings, names and the command a mistake is in where a terminal reads escape sequences, unless `NO_COLOR` is set or `TERM` is `dumb`.
- `ensign.Spec(T).help_command`: a subcommand that prints help, `tool help remote add` what `tool remote add --help` prints. Help lists it, and every shell completes the commands after it.
- An option whose field is an array, `[N]T`, takes N values at once, `--at 3 4`, and with a `delimiter` takes them in one argument, `--size=80x24`.
- `ensign.Spec(T).requires` takes `when`: the rule holds only while the options named there have those values, `--mode=remote` needs `--url`. Help shows what an option conflicts with.
- `ensign.Origins`, `ensign.Origin` and `ensign.parseOrExitWith`: what gave each field its value, the command line, the environment, an option that implies it or its default, in a struct of the same fields.
- `ensign.Spec(T).argument_files` and `ensign.ArgumentFiles`: `@path` is replaced by the lines of that file, one argument a line, within the bytes and the depth the declaration states, but not in a value, after `--` or among raw arguments. `ensign.Options(T).io` reads them.
- `ensign.writeMarkdown`, `ensign.MarkdownOptions` and `ensign.MarkdownError`: a command and those below it as one CommonMark document, with the sections, options and notes help has.
- Completion scripts for Elvish and Nushell.

### Changed

- Requires Zig 0.17.1 (`minimum_zig_version`).
- The README opens its usage with a short whole program, `examples/quickstart.zig`, which the tests run.
- Every name a module exports has a doc comment.
- Help shows an option's `aliases` beside its name, as the manual page did and as commands' were shown, and a mistyped name is answered with one of them. A name to keep out of sight goes in `hidden_aliases`.
- Pins aegis 0.7.0 and xenoglyph 0.8.0.

### Fixed

- A control character in the first line of a help text is written as a space in a completion script.
- `ensign.render` leaves out an option or a positional whose type reads itself and holds text when the text is its default's, wherever its bytes are.

## [0.5.0] - 2026-12-25

### Breaking

- A subcommand flag whose `--no-` form is a global option above it, a subcommand option spelled like the `--no-` form of a global flag, and an option spelled like the `--no-` form of a flag's alias do not compile: the command line could name only one of the two.
- The help and version flags are checked as option names are: a `long` with a character a shell cannot hold, or a `short` that is no ASCII letter, digit or `?`, does not compile.
- `ensign.CompletionRequest.completion` takes its `environ` as `?*std.process.Environ.Map`, not `?*const`: it removes `ENSIGN_COMPLETE` from the map. Give it the map the program holds (`init.environ_map`), or a copy.

### Changed

- Pins xenoglyph 0.7.0 and aegis 0.6.0.

### Fixed

- `Completion.environ` holds no `ENSIGN_COMPLETE`, so a completer that starts a program with it (itself among them) gets that program's work: one built with ensign took the request for its own, and the same program ran the completer again without end.
- A required group that is also in `conflicts` takes exactly one of its options whatever gives them: two given by the environment, or one given and one implied, are `Conflict`, where both were set.
- A help or version flag whose short name is a digit is reached in a command with positionals: `-0` was taken for a negative number.
- The fish script quotes a short option and takes `-?` as a flag alone: a help flag spelled `-?` stopped fish before 4 from reading its line, and matched every short option.
- A manual page keeps the double quotes of an example, a program's name and a variable's: they were written as a macro's arguments, whose quotes roff removes.
- `render` writes the first option of a required group that can be written: where the first held null and another its default, the value was `Unrepresentable`, though `--port=80` had given it.
- `render` writes a count of any integer type: a signed one, or one wider than `usize`, did not compile.
- `render` writes a false flag that has no `--no-` form as `--name=false`, which parses to it, where it was `Unrepresentable`.
- `render` refuses a list item of any type whose text holds the list's delimiter, as it refused text alone.
- `render` refuses positionals that parse to other values: an empty list or a null where the default is another, and one after a positional that is null or empty, unless it is at its default and can be left out.
- `render` refuses a value with two options of one conflict group away from their defaults, which no command line gives: it wrote both, and parsing them was a `Conflict`.
- `render` writes an option that reads a variable even at its default, so that a child process that inherits the variable keeps the value. A null, an empty list and a count at its default have no spelling, and are left to the variable.
- The zsh script, when sourced, registers its function for the program: the two names were written as one, and only loading it from `fpath` worked.
- The zsh script, when loaded from `fpath`, answers every completion of a shell: the second offered nothing.
- The zsh and fish scripts ask the program with the word being completed unquoted, as the words before it are: once a value held a `\ ` or a quote, a completer that matches on `Completion.prefix` found nothing. The zsh script knows a subcommand or an option typed with quotes.
- The zsh script completes the value of `--name=value` where the value holds a `=` itself: `--set=key=v` completes to `--set=key=value`.
- The bash script quotes what it inserts: a candidate of the program's, a path or a command that holds a space, a `;` or a `$` is one word with that text, and a word typed with quotes completes. File names are quoted where bash has no `compopt` too.
- The bash script takes a word that holds a `:`, or any character bash splits words at, as one: `--ref main:build` is an option and its value, and `repo:ta` completes to `repo:tag`. On bash 3.2, which splits no word there, `--color=n` completes to `--color=never`: the option was inserted twice.
- The completion scripts take a negative number for a positional where the parser does, so what follows `tool -5` completes as the next one.
- The completion scripts leave alone what the program passes on as given: after the name of an `External` command, or once a `raw` positional has begun, they offered the program's own subcommands and options. After `--` the fish script offers no subcommand, the zsh script completes no `--name=value`, and both ask the program about such a word whole.
- The completion scripts run a program typed under `~/`: bash, zsh and fish ran the path with its `~`, which no file has, and offered nothing.
- The fish script completes the value of an option spelled `-n`, `-e`, `-s` or `-E`, which its `echo` took for its own.
- The PowerShell script doubles the typographic single quotes in help text, which PowerShell ends a string at: one in any help line kept the whole script from loading.
- The PowerShell script quotes what it inserts: a path or a candidate of the program's that holds a space, a `;` or a `$` is one word with that text.
- The PowerShell script passes the empty word being completed to the program in Windows PowerShell 5.1 and PowerShell before 7.3 too, which drop an empty argument.

## [0.4.2] - 2026-12-20

### Changed

- Development on preflight 0.23.1, the workflow generated for it; `site` in ci/preflight.json says what the package
  is in a release's `site.json`.
- Development on preflight 0.21.1, the workflow generated for it. The consumer check no longer lists its packages by
  hand (`.packages`, gone in preflight 0.21): its build reads what a fetch of the package brings from its manifest.
- Pins aegis 0.5.1 and xenoglyph 0.6.3.
- Development on shakedown 0.8.0, a release, where it pinned shakedown at b99b768: preflight
  0.23.1's release run refuses a pin that is not a tag.

## [0.4.1] - 2026-11-30

### Changed

- Pins aegis 0.5.0 and xenoglyph 0.6.2.

## [0.4.0] - 2026-11-21

### Breaking

- `terminalWidth` returns `Io.Cancelable!?u16`: a cancel that lands while the terminal is asked for its width is `Canceled`, where it was taken for no terminal and the width defaulted. A caller adds a `try`.

### Added

- `stdout` and `stderr`: a program's standard streams as streams, each write after what came before it, so output the shell appends (`>> log`) is appended and two streams sent to one file (`> log 2>&1`) follow each other.

### Changed

- ensign's own development holds it to the family's policy: `"policy": "family"` in ci/preflight.json, beside the hardened profile ci/workflow.json already declares; the hardened and hardened-tsan legs pass.
- The development build pins preflight ci-standard 9c18016 and shakedown b99b768, the family's target, where it pinned preflight f991816 and shakedown 327bc61; ci.yml regenerated (`bay dev generate`).
- Pins aegis f52eabe (the aegis line, with `Id.raws`) and xenoglyph main ab4d381, which is on it: the one aegis the family moves to together.
- The development build pins preflight ci-standard f991816 and shakedown 327bc61, whose fuzz runner takes the options preflight passes it; ci.yml regenerated (`bay generate`).
- Pins aegis c8982a8, still 0.2.4: six additive commits after 3c0b13e (the role declarations a linter reads, `lint_rules`), the aegis the development build's preflight selects. Nothing ensign calls changed.
- The README states ensign's stability policy (0.x, tracking Zig 0.17.x; a breaking change only in a minor release, with its CHANGELOG entry; a patch release never breaks), where it said work was in progress.
- Pins aegis breaking-0.3 (a34e694), the 0.3.0 line the family is on, where it pinned aegis 0.2.1, and on it xenoglyph main (d643260), where it pinned 0.5.1; shakedown main (4979fa9) for the tests. ensign builds on them unchanged.
- Pins xenoglyph 0.6.1 and aegis 0.4.0.

### Fixed

- Help, version, completions and usage errors are written through `stdout` and `stderr`: they were written with std's `File.writer`, which writes a regular file at a position of its own from 0, over what the file held (`tool --help >> notes` lost the notes).

## [0.3.1] - 2026-10-27

### Changed

- Pins aegis 0.2.1, the 0.2 line: `SecretBytes` holds no allocator.
- Pins xenoglyph 0.5.1.

## [0.3.0] - 2026-10-25

### Breaking

- `Outcome` has a fourth variant, `.complete`, a completion script's request, which `parseArgs` returns when `ENSIGN_COMPLETE` is set; an exhaustive switch names it. `Problem` has two more, `required_by` and `missing_one`.

### Added

- A type reads itself: an `ensign_value` declaration (contract 1) names the type's own `parse`, what a value must be, and the words for each error `parse` returns; `format` writes it back for help and `render`. Any struct, enum or tagged union, from any package, with nothing imported. A declaration of another shape, a later contract, a missing `format`, words for an error `parse` never returns or `aegis_scalar` beside it does not compile.
- Relations between options: `requires` (an option needs others), `required_groups` (at least one of a group) and `implies` (values an option sets, below the command line and the environment), checked after the environment, shown in help and on the usage line, and written by `render`.
- Dynamic completion: `Option.complete`, or `ensign_value.complete` on a type, names a completer the program runs; the bash, zsh, fish and PowerShell scripts ask the program with `ENSIGN_COMPLETE=1:<key>` and the words typed, and `parseOrExit` answers. `Completion`, `Completer`, `CompletionRequest` and `completionRequest` for programs that answer themselves.
- Manual pages: `writeManPage` writes roff with the man(7) macros for any command of the declaration, clean under mandoc's lint; `commands` lists every command's path.

### Fixed

- An aegis integer, Duration or Bytes from a program pinning another aegis version than ensign's was refused, a `Ranged` as "a non-exhaustive enum, whose values have no names to read" (bay's `--jobs` under a plain `zig build`): ensign recognized aegis's scalars by rebuilding them with its own copy of aegis, and two versions are two copies whose types are never equal. It now reads the `aegis_scalar` declaration each one carries (aegis 0.1.18), the same in every copy, at contract 1: its bounds and unit come from it, a value is made only through the type's own checked functions, and a later contract does not compile, named by its number.

## [0.2.4] - 2026-10-24

### Changed

- Pins xenoglyph 0.4.2 and aegis 0.1.17.

## [0.2.3] - 2026-10-14

### Changed

- Pins xenoglyph 0.4.0, aegis 0.1.7: the family on one xenoglyph line.

## [0.2.2] - 2026-10-14

### Changed

- Pins aegis 0.1.6, xenoglyph 0.3.1.

## [0.2.1] - 2026-10-13

### Added

- `Option.raw`: a positional list of text that takes every argument from the first the command does not read as one of its options, as given, for programs that pass arguments on to another.
- `ensign.External`: a subcommand that takes any name no other has, with the arguments after it as given, for commands found at run time.

## [0.2.0] - 2026-10-13

### Breaking

- A non-exhaustive enum is refused at compile time, naming the field and what to use instead. It compiled before and then refused every value a command line gave it, since its values beyond the tags have no names.

### Added

- aegis's checked scalars are option and positional values. `int.Ranged`, `Checked` and `Saturating`, `units.Count`, `id.Id` and `NonZero` are read as integers their type checks, so `--jobs` declared `Ranged(u16, 1, 256)` takes 1 to 256; `units.Duration` is read in aegis's duration text (`30s`, `1m30s`, `250ms`) and `units.Bytes` in its size text (`4096`, `64MiB`, `1.5GB`), exact to the type. Each is recognized by the parameters aegis publishes, never by its name. Help shows their defaults and `render` writes them back in the same text; completions take them as free text.
- A mistake in one of them names what was expected: `an integer from 1 to 256`, `a duration such as 30s or 1m30s`, `a duration in whole milliseconds` for a finer one, or the range a duration or size must be in.

### Fixed

- Help wraps where a line may break by Unicode's rules (UAX #14), through xenoglyph: Chinese and Japanese text breaks between its characters, and never before a closing mark such as `。`. It broke only at spaces, so a CJK description never wrapped. ASCII text still breaks only at spaces, so an option, a path or a hyphenated word stays whole, and glued words never break.

### Changed

- Depends on aegis 0.1.4, for its checked scalars and their text, and pins xenoglyph 0.2.0.
- The gate holds glint's aegis rules A001 to A004.

## [0.1.1] - 2026-10-13

### Fixed

- Help measures text in the columns a terminal gives it, through xenoglyph: a CJK description takes two columns a character, a combining mark none, so wide text wraps and aligns where it is drawn. It counted one column a code point.

## [0.1.0] - 2026-10-13

### Added

- `Spec(T)`: a command's arguments declared as a struct, its subcommands as a tagged union, and their spelling and help beside them; the parser is generated at compile time.
- Integers, floats, enums, text, paths, flags with `--no-` negation, counts, optionals and lists with an optional delimiter; defaults, required options and positionals.
- `--name=value`, `--name value`, `-n value`, `-nvalue`, `-n=value`, short clusters, `--` and `-`.
- Subcommands nested to any depth, with aliases, and options that stay visible below their command.
- Environment fallbacks: the command line, then the environment, then the default; conflict groups.
- Help generated from the declaration, wrapped to the terminal, with sections and examples; `--help` and `--version` the program can turn off or rename.
- Completion scripts for bash, zsh, fish and PowerShell.
- `Diagnostic`: messages for unknown options and commands with the nearest name by edit distance, missing and bad values naming the type expected, and conflicts.
- `parse` on a slice, `parseArgs` on `std.process.Args`, `parseOrExit` for a program's `main`; `render` writes a value back as arguments; `terminalWidth`.

[Unreleased]: https://github.com/pedronaugusto/ensign/commits/main
