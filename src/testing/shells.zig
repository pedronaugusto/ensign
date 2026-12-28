//! Runs a completion script in a real shell, in a scratch directory that is
//! also the shell's home: no profile, rc file or user configuration is read.
const std = @import("std");
const builtin = @import("builtin");
const ensign = @import("../ensign.zig");

/// One completion: the line up to the cursor (a trailing space completes
/// a new word), and the candidates, sorted bytewise and space-separated.
pub const Case = struct {
    line: []const u8,
    want: []const u8,
    /// What this shell offers instead, where it differs on its own terms: PowerShell quotes what is no plain word.
    fish: ?[]const u8 = null,
    powershell: ?[]const u8 = null,
    nushell: ?[]const u8 = null,
    /// The one shell the case is for, when the others see the line otherwise.
    only: ?Shell = null,
    /// The words bash and zsh hand over, bash with its own COMP_WORDBREAKS.
    /// Without them the line is split at spaces, and COMP_WORDBREAKS holds
    /// blanks alone.
    words: ?[]const []const u8 = null,
    /// A line of the driver's own before the case, in PowerShell.
    before: ?[]const u8 = null,
};

pub const Shell = ensign.Shell;

/// The executable that runs each shell's script.
pub fn executable(shell: Shell) []const u8 {
    return switch (shell) {
        .bash => "bash",
        .zsh => "zsh",
        .fish => "fish",
        .powershell => "pwsh",
        .elvish => "elvish",
        .nushell => "nu",
    };
}

/// Whether `shell` must be present: bash on Linux, where CI always has it.
pub fn required(shell: Shell) bool {
    return shell == .bash and builtin.target.os.tag == .linux;
}

/// Writes the script for `T` and a driver for `cases` into a scratch
/// directory holding `alpha.txt`, `beta.zig`, `my file.txt` and `sub/`, runs
/// the shell there, and checks each case's candidates. zsh is asked twice for
/// each: sourced, and loaded from `fpath`. Skips when the shell is not
/// installed, unless it is required.
pub fn check(comptime T: type, shell: Shell, name: []const u8, cases: []const Case) !void {
    return checkWith(T, shell, name, cases, null);
}

/// As `check`, with `program` an sh script installed as the program `name`
/// on the shell's search path, for the scripts that ask the program. Skips on
/// Windows, where no sh runs it.
pub fn checkWith(comptime T: type, shell: Shell, name: []const u8, cases: []const Case, program: ?[]const u8) !void {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    if (builtin.target.os.tag == .windows and shell != .powershell) return error.SkipZigTest;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "alpha.txt", .data = "" });
    try tmp.dir.writeFile(io, .{ .sub_path = "beta.zig", .data = "" });
    try tmp.dir.writeFile(io, .{ .sub_path = "my file.txt", .data = "" });
    try tmp.dir.createDir(io, "sub", .default_dir);
    if (program) |source| {
        if (builtin.target.os.tag == .windows) return error.SkipZigTest;
        try tmp.dir.createDir(io, "bin", .default_dir);
        var bin = try tmp.dir.openDir(io, "bin", .{});
        defer bin.close(io);
        try bin.writeFile(io, .{ .sub_path = name, .data = source, .flags = .{ .permissions = .executable_file } });
    }

    var script: std.Io.Writer.Allocating = .init(gpa);
    defer script.deinit();
    try ensign.writeCompletion(T, shell, &script.writer, name);
    try tmp.dir.writeFile(io, .{ .sub_path = if (shell == .powershell) "script.ps1" else "script", .data = script.written() });

    if (shell == .zsh) {
        // The same script where zsh loads a completion function from.
        try tmp.dir.createDir(io, "functions", .default_dir);
        const loaded = try gpa.print("functions/_{s}", .{name});
        defer gpa.free(loaded);
        try tmp.dir.writeFile(io, .{ .sub_path = loaded, .data = script.written() });
    }

    var driver: std.Io.Writer.Allocating = .init(gpa);
    defer driver.deinit();
    try writeDriver(&driver.writer, shell, name, cases);
    try tmp.dir.writeFile(io, .{ .sub_path = if (shell == .powershell) "driver.ps1" else "driver", .data = driver.written() });

    const home = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(home);
    var environ = try std.testing.environ.createMap(gpa);
    defer environ.deinit();
    for ([_][]const u8{ "HOME", "USERPROFILE", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "ZDOTDIR" }) |key| try environ.put(key, home);
    for ([_][]const u8{ "BASH_ENV", "ENV", "PSModulePath" }) |key| _ = environ.swapRemove(key);
    try environ.put("LC_ALL", "C");
    try environ.put("TERM", "dumb");
    if (program != null) {
        const path = try gpa.print("{s}/bin:{s}", .{ home, environ.get("PATH") orelse "/usr/bin:/bin" });
        defer gpa.free(path);
        try environ.put("PATH", path);
    }

    const argv: []const []const u8 = switch (shell) {
        .bash => &.{ "bash", "--norc", "--noprofile", "driver" },
        .zsh => &.{ "zsh", "-f", "driver" },
        .fish => &.{ "fish", "--no-config", "driver" },
        .powershell => &.{ "pwsh", "-NoProfile", "-NonInteractive", "-File", "driver.ps1" },
        .elvish => &.{ "elvish", "-norc", "driver" },
        .nushell => &.{ "nu", "--no-config-file", "driver" },
    };
    const result = std.process.run(gpa, io, .{ .argv = argv, .cwd = .{ .path = home }, .environ_map = &environ }) catch |err| switch (err) {
        error.FileNotFound => {
            if (required(shell)) {
                std.debug.print("{s} is required on this system and was not found\n", .{executable(shell)});
                return err;
            }
            return error.SkipZigTest;
        },
        else => return err,
    };
    defer gpa.free(result.stdout);
    defer gpa.free(result.stderr);
    if (result.term != .exited or result.term.exited != 0 or result.stderr.len != 0) {
        std.debug.print("{s} failed ({any}):\n{s}\n", .{ executable(shell), result.term, result.stderr });
        return error.ShellFailed;
    }
    var lines = std.mem.splitScalar(u8, std.mem.trimEnd(u8, result.stdout, "\r\n"), '\n');
    for (cases) |case| {
        if (!runs(case, shell)) continue;
        const got = std.mem.trimEnd(u8, lines.next() orelse "", "\r");
        const want = switch (shell) {
            .fish => case.fish orelse case.want,
            .powershell => case.powershell orelse case.want,
            .nushell => case.nushell orelse case.want,
            .bash, .zsh, .elvish => case.want,
        };
        if (!std.mem.eql(u8, got, want)) {
            std.debug.print("{s}: completing '{s}'\n  want: '{s}'\n  got:  '{s}'\n", .{ executable(shell), case.line, want, got });
            return error.TestUnexpectedResult;
        }
    }
}

/// Whether `shell` is asked `case`. Elvish and Nushell hand a completer the
/// words themselves, so their drivers split the line at its spaces, and pass
/// over one with quotes or a home directory that the shell would read first.
fn runs(case: Case, shell: Shell) bool {
    if (case.only) |only| if (only != shell) return false;
    return switch (shell) {
        .bash, .zsh, .fish, .powershell => true,
        .elvish, .nushell => std.mem.findAny(u8, case.line, "\\\"'~") == null,
    };
}

fn writeDriver(w: *std.Io.Writer, shell: Shell, name: []const u8, cases: []const Case) !void {
    switch (shell) {
        .bash => {
            try w.print(
                \\source ./script
                \\t() {{ COMP_LINE="$1"; COMP_POINT=${{#COMP_LINE}}; shift; COMP_WORDS=("$@"); COMP_CWORD=$(( ${{#COMP_WORDS[@]}} - 1 )); COMPREPLY=(); _ensign_{s}; printf '%s\n' "${{COMPREPLY[@]}}" | sort | paste -sd' ' -; }}
                \\
            , .{name});
            for (cases) |case| if (runs(case, shell)) {
                try w.print("COMP_WORDBREAKS={s}; t '{s}'", .{ if (case.words == null) "$' \\t\\n'" else "$' \\t\\n\"\\'@><=;|&(:'", case.line });
                try words(w, "", case);
            };
        },
        .zsh => {
            // As zsh does, the stand-ins match candidates against the word unquoted.
            try w.print(
                \\typed() {{ REPLY=${{ensign_cur//\\ / }}; REPLY=${{REPLY#[\"\']}} }}
                \\compdef() {{ ensign_compdef="$*" }}
                \\_describe() {{ local item REPLY; typed; for item in "${{(@P)4}}"; do item=${{item//\\:/$'\x01'}}; item=${{item%%:*}}; item=${{item//$'\x01'/:}}; [[ $item == ${{REPLY}}* ]] && ensign_out+=("$ensign_iprefix$item"); done }}
                \\compadd() {{ [[ $1 == -- ]] && shift; local v; for v in "$@"; do [[ $v == ${{ensign_cur}}* ]] && ensign_out+=("$ensign_iprefix$v"); done }}
                \\_files() {{ local f; for f in ${{ensign_cur}}*(N); do [[ $1 == -/ && ! -d $f ]] && continue; ensign_out+=("$f"); done }}
                \\_command_names() {{ [[ -n $PATH ]] && ensign_out+=('<commands>') }}
                \\compset() {{ if [[ $2 == @ ]]; then ensign_iprefix=@; ensign_cur="${{ensign_cur#@}}"; elif [[ $2 == 1 ]]; then ensign_iprefix="${{ensign_cur%%=*}}="; ensign_cur="${{ensign_cur#*=}}"; else ensign_iprefix="${{ensign_cur%=*}}="; ensign_cur="${{ensign_cur##*=}}"; fi }}
                \\source ./script
                \\[[ $ensign_compdef == "_ensign_{s} {s}" ]] || print -ru2 -- "compdef was given '$ensign_compdef'"
                \\fpath=($PWD/functions $fpath)
                \\autoload -Uz _{s}
                \\ask() {{ ensign_cur="${{words[CURRENT]}}"; ensign_iprefix=; ensign_out=(); $1; REPLY="${{(j: :)${{(@o)ensign_out}}}}" }}
                \\t() {{
                \\    local sourced REPLY
                \\    words=("$@"); CURRENT=$#words
                \\    ask _ensign_{s}; sourced="$REPLY"
                \\    ask _{s}
                \\    [[ $REPLY == "$sourced" ]] || print -ru2 -- "loaded from fpath: '$REPLY', sourced: '$sourced'"
                \\    print -r -- "$sourced"
                \\}}
                \\
            , .{ name, name, name, name, name });
            for (cases) |case| if (runs(case, shell)) try words(w, "t", case);
        },
        .fish => {
            try w.print(
                \\source ./script
                \\function {s}; end
                \\function t
                \\    set -l out (complete -C"$argv[1]" | string replace -r '\t.*' '' | sort)
                \\    echo (string join ' ' -- $out)
                \\end
                \\
            , .{name});
            for (cases) |case| if (runs(case, shell)) {
                try w.writeAll("t '");
                try w.writeAll(case.line);
                try w.writeAll("'\n");
            };
        },
        .powershell => {
            try w.writeAll(
                \\. ./script.ps1
                \\function t([string]$line) {
                \\    $r = TabExpansion2 -inputScript $line -cursorColumn $line.Length
                \\    $m = [string[]]@($r.CompletionMatches | ForEach-Object { $_.CompletionText })
                \\    [Array]::Sort($m, [StringComparer]::Ordinal)
                \\    $m -join ' '
                \\}
                \\
            );
            for (cases) |case| if (runs(case, shell)) {
                if (case.before) |line| try w.print("{s}\n", .{line});
                try w.writeAll("t '");
                try w.writeAll(case.line);
                try w.writeAll("'\n");
            };
        },
        .elvish, .nushell => try writeWordsDriver(w, shell, name, cases),
    }
}

/// The driver of a shell that hands a completer the words themselves.
fn writeWordsDriver(w: *std.Io.Writer, shell: Shell, name: []const u8, cases: []const Case) !void {
    if (shell == .elvish) {
        // A script has no `edit:`, so the driver gives the completer one, with the parts it uses.
        try w.print(
            \\use str
            \\var edit: = (ns [
            \\    &completion:=(ns [&arg-completer=[&]])
            \\    &complex-candidate~={{|stem &code-suffix='' &display=''| put [&stem=$stem &code-suffix=$code-suffix] }}
            \\    &complete-filename~={{|@a| put $a[-1]*[nomatch-ok] | each {{|f| put [&stem=$f &code-suffix=' '] }} }}
            \\    &complete-sudo~={{|@a| nop }}
            \\])
            \\eval &ns=(ns [&edit:=$edit:]) (slurp < script)
            \\var completer = $edit:completion:arg-completer['{s}']
            \\fn t {{|@words|
            \\    var cur = $words[-1]
            \\    var out = [($completer $@words | each {{|c| if (eq (kind-of $c) map) {{ put $c[stem] }} else {{ put $c }} }})]
            \\    echo (str:join ' ' [(each {{|s| if (str:has-prefix $s $cur) {{ put $s }} }} $out | order)])
            \\}}
            \\
        , .{name});
        for (cases) |case| if (runs(case, shell)) {
            try w.writeByte('t');
            try pieces(w, case.line);
            try w.writeByte('\n');
        };
    } else {
        // Nushell gives a completer a record, and gave it the words alone before 0.116. The completer there was
        // before is written for those, and is asked about every other program.
        try w.writeAll(
            \\$env.config.completions.external.completer = {|spans| [{value: $spans.0}] }
            \\source ./script
            \\def ask [place: any] {
            \\    let out = (do $env.config.completions.external.completer $place)
            \\    if ($out | is-empty) { '' } else { $out | get value | sort | str join ' ' }
            \\}
            \\def t [words: list<string>] {
            \\    let out = (ask {command: $words})
            \\    if (ask $words) != $out { print --stderr $"given the words alone: (ask $words)" }
            \\    print $out
            \\}
            \\if (ask {command: ['other' '']}) != 'other' { print --stderr 'the completer there was is not asked' }
            \\
        );
        for (cases) |case| if (runs(case, shell)) {
            try w.writeAll("t [");
            try pieces(w, case.line);
            try w.writeAll(" ]\n");
        };
    }
}

/// The words of a line, split at its spaces, each in single quotes; a
/// trailing space makes an empty last one.
fn pieces(w: *std.Io.Writer, line: []const u8) !void {
    var parts = std.mem.splitScalar(u8, line, ' ');
    while (parts.next()) |part| try w.print(" '{s}'", .{part});
}

/// `t 'w1' 'w2' ''`: the case's words, or its line's, a trailing space making
/// an empty last word.
fn words(w: *std.Io.Writer, function: []const u8, case: Case) !void {
    try w.writeAll(function);
    if (case.words) |given| {
        for (given) |word| try w.print(" '{s}'", .{word});
    } else try pieces(w, case.line);
    try w.writeByte('\n');
}
