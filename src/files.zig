//! Arguments read from files: a cursor over another that puts the lines of a
//! file in place of the argument that names it, within the bounds the
//! declaration sets. Only a declaration that sets them builds one.
const std = @import("std");
const spec = @import("spec.zig");
const Allocator = std.mem.Allocator;

/// The arguments of `Inner`, a pointer to anything with `next`, and those of
/// the files named among them.
pub fn Cursor(comptime Inner: type, comptime bounds: spec.ArgumentFiles) type {
    return struct {
        const Self = @This();

        inner: Inner,
        gpa: Allocator,
        io: ?std.Io,
        /// What each open file has left, the one being read last.
        open: [bounds.max_depth][]const u8 = undefined,
        depth: usize = 0,
        /// The bytes all files together may still hold.
        left: usize = bounds.max_bytes,
        /// Why `include` failed.
        reason: []const u8 = "",

        /// The next argument: the next line of the file being read, without
        /// its line ending, or the next of `Inner`'s.
        pub fn next(self: *Self) ?[]const u8 {
            while (self.depth != 0) {
                const rest = &self.open[self.depth - 1];
                if (rest.len == 0) {
                    self.depth -= 1;
                    continue;
                }
                const end = std.mem.findScalar(u8, rest.*, '\n') orelse rest.len;
                const line = rest.*[0..end];
                rest.* = rest.*[@min(end + 1, rest.len)..];
                return if (std.mem.endsWith(u8, line, "\r")) line[0 .. line.len - 1] else line;
            }
            return self.inner.next();
        }

        /// Puts the lines of the file at `path` before what is left. The
        /// arguments borrow what is read, which is never freed here.
        pub fn include(self: *Self, path: []const u8) error{ ArgumentFile, Canceled, OutOfMemory }!void {
            const io = self.io orelse return self.refuse("the program gave nothing to read files with");
            if (self.depth == bounds.max_depth) return self.refuse(std.fmt.comptimePrint("files name one another more than {d} deep", .{bounds.max_depth}));
            // A limit is refused when it is reached, so it is one past what the files may hold.
            const bytes = std.Io.Dir.cwd().readFileAlloc(io, path, self.gpa, .limited(self.left +| 1)) catch |err| return switch (err) {
                error.OutOfMemory => error.OutOfMemory,
                error.Canceled => error.Canceled,
                error.StreamTooLong => self.refuse(std.fmt.comptimePrint("argument files hold more than {d} bytes", .{bounds.max_bytes})),
                error.FileNotFound => self.refuse("there is no such file"),
                error.IsDir => self.refuse("it is a directory"),
                error.AccessDenied, error.PermissionDenied => self.refuse("permission denied"),
                else => |e| self.refuse(@errorName(e)),
            };
            // No command line holds a zero byte, and what reads the arguments may rely on it.
            if (std.mem.findScalar(u8, bytes, 0) != null) return self.refuse("it holds a zero byte, which no argument can");
            self.left -= bytes.len;
            self.open[self.depth] = bytes;
            self.depth += 1;
        }

        fn refuse(self: *Self, reason: []const u8) error{ArgumentFile} {
            self.reason = reason;
            return error.ArgumentFile;
        }
    };
}
