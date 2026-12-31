//! What ensign asks Windows' console itself: how wide its screen is. std has the
//! request and no function that makes it but its own progress display.
const builtin = @import("builtin");
const std = @import("std");

/// The columns of the screen `console` writes to, as the system gives them; null
/// where it refuses the question. `console` is a terminal, on Windows.
pub fn columns(io: std.Io, console: std.Io.File) std.Io.Cancelable!?i16 {
    comptime {
        if (builtin.target.os.tag != .windows) @compileError("only Windows has a console to ask");
    }
    var get = std.os.windows.CONSOLE.USER_IO.GET_SCREEN_BUFFER_INFO;
    if (try get.operate(io, console) != .SUCCESS) return null;
    return get.Data.dwWindowSize.X;
}
