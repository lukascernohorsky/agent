#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Isolated CI-only X11 cursor image verification (never used by product)."""
import ctypes as C
import sys
import hashlib
import struct

class ThemeImage(C.Structure):
    _fields_ = [(name, C.c_uint) for name in
                ("version", "size", "width", "height", "xhot", "yhot", "delay")]
    _fields_ += [("pixels", C.POINTER(C.c_uint32))]

class ServerImage(C.Structure):
    _fields_ = [("x", C.c_short), ("y", C.c_short),
                ("width", C.c_ushort), ("height", C.c_ushort),
                ("xhot", C.c_ushort), ("yhot", C.c_ushort),
                ("serial", C.c_ulong), ("pixels", C.POINTER(C.c_ulong))]

def bind(lib, name, args, result):
    fn = getattr(lib, name)
    fn.argtypes = args
    fn.restype = result
    return fn

def snapshot(image):
    if not (0 < image.width <= 1024 and 0 < image.height <= 1024):
        raise SystemExit("Invalid cursor dimensions")
    pixels = tuple(int(p) & 0xffffffff for p in image.pixels[:image.width * image.height])
    if not any(p >> 24 for p in pixels):
        raise SystemExit("Cursor image is fully transparent")
    return (image.width, image.height, image.xhot, image.yhot, pixels)

def describe(value):
    w, h, x, y, pixels = value
    digest = hashlib.sha256(struct.pack(">%dI" % len(pixels), *pixels)).hexdigest()
    return f"{w}x{h} hotspot={x},{y} sha256={digest}"

def reference(theme, size):
    lib = C.CDLL("libXcursor.so.1")
    load = bind(lib, "XcursorLibraryLoadImage", (C.c_char_p, C.c_char_p, C.c_int),
                C.POINTER(ThemeImage))
    destroy = bind(lib, "XcursorImageDestroy", (C.POINTER(ThemeImage),), None)
    image = load(b"left_ptr", theme.encode(), size)
    if not image:
        raise SystemExit("Requested theme reference image unavailable")
    try:
        if image.contents.size != size:
            raise SystemExit("Theme lacks exact requested nominal cursor size")
        return snapshot(image.contents)
    finally:
        destroy(image)

def server(window):
    x11 = C.CDLL("libX11.so.6")
    fixes = C.CDLL("libXfixes.so.3")
    pointer, xid, integer = C.c_void_p, C.c_ulong, C.c_int
    pi, px = C.POINTER(integer), C.POINTER(xid)
    open_display = bind(x11, "XOpenDisplay", (C.c_char_p,), pointer)
    close_display = bind(x11, "XCloseDisplay", (pointer,), integer)
    warp = bind(x11, "XWarpPointer", (pointer, xid, xid, integer, integer,
                C.c_uint, C.c_uint, integer, integer), integer)
    sync = bind(x11, "XSync", (pointer, integer), integer)
    query = bind(x11, "XQueryPointer", (pointer, xid, px, px, pi, pi, pi, pi,
                 C.POINTER(C.c_uint)), integer)
    free = bind(x11, "XFree", (pointer,), integer)
    extension = bind(fixes, "XFixesQueryExtension", (pointer, pi, pi), integer)
    version = bind(fixes, "XFixesQueryVersion", (pointer, pi, pi), integer)
    get = bind(fixes, "XFixesGetCursorImage", (pointer,), C.POINTER(ServerImage))
    display = open_display(None)
    if not display:
        raise SystemExit("Cannot open isolated qualification X display")
    try:
        event, error = integer(), integer()
        if not extension(display, C.byref(event), C.byref(error)):
            raise SystemExit("XFixes extension unavailable")
        major, minor = integer(5), integer(0)
        if not version(display, C.byref(major), C.byref(minor)) or major.value < 1:
            raise SystemExit("XFixes cursor image protocol unavailable")
        # The fixture creates a padded dialog; position pointer in its blank
        # client-window corner, not over the child text widget's I-beam.
        warp(display, 0, window, 0, 0, 0, 0, 2, 2)
        sync(display, 0)
        root, child = xid(), xid()
        rx, ry, wx, wy, mask = integer(), integer(), integer(), integer(), C.c_uint()
        if not query(display, window, C.byref(root), C.byref(child),
                     C.byref(rx), C.byref(ry), C.byref(wx), C.byref(wy), C.byref(mask)):
            raise SystemExit("Pointer not on fixture display")
        if child.value or (wx.value, wy.value) != (2, 2):
            raise SystemExit("Pointer not over the dialog's inherited cursor area")
        image = get(display)
        if not image:
            raise SystemExit("XFixes did not return cursor image")
        try:
            return snapshot(image.contents)
        finally:
            free(C.cast(image, pointer))
    finally:
        close_display(display)

def main():
    if len(sys.argv) != 4:
        raise SystemExit("Usage: nativecursor-image.py WINDOW|--reference THEME SIZE")
    window, theme, raw = sys.argv[1:]
    size = int(raw)
    if not 1 <= size <= 1024:
        raise SystemExit("Invalid nominal size")
    expected = reference(theme, size)
    print("THEME_REFERENCE", theme, size, describe(expected), flush=True)
    if window == "--reference":
        return
    actual = server(int(window, 0))
    print("XFIXES_ACTUAL", describe(actual), flush=True)
    if actual != expected:
        raise SystemExit("Rendered cursor pixels, dimensions or hotspot differ from theme reference")
    print("NATIVE_CURSOR_IMAGE_VERIFIED", flush=True)

if __name__ == "__main__":
    main()
