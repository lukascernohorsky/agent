/* SPDX-License-Identifier: Apache-2.0
 * Optional X11 native cursor bridge. Built separately against Tcl/Tk/Xlib.
 * The application remains usable without this extension or libXcursor.
 */
#define USE_TCL_STUBS
#define USE_TK_STUBS
#include <tcl.h>
#include <tk.h>
#include <X11/Xlib.h>
#include <dlfcn.h>
#include <string.h>

/* The documented XcursorLibraryLoadCursor ABI needs no Xcursor headers.
 * Retain the system library for process lifetime: Xcursor may attach
 * callbacks to the display which outlive this interpreter. */
typedef Cursor (*LoadCursor)(Display *, const char *);
/* Opaque XcursorImages ABI: explicit image selection avoids changing or
 * invalidating the display-wide Xcursor theme and default-size cache. */
typedef struct _XcursorImages XcursorImages;
typedef XcursorImages *(*LoadImages)(const char *, const char *, int);
typedef Cursor (*ImagesCursor)(Display *, const XcursorImages *);
typedef void (*DestroyImages)(XcursorImages *);
typedef char *(*GetTheme)(Display *);
typedef int (*GetSize)(Display *);
static void *cursorLibrary;
static LoadCursor loadCursor;
static LoadImages loadImages;
static ImagesCursor imagesCursor;
static DestroyImages destroyImages;
static GetTheme getTheme;
static GetSize getSize;
static int triedLibrary;

static int nativeError(ClientData data, XErrorEvent *event)
{
    int *failed = (int *)data;
    (void)event;
    *failed = 1;
    return 0;
}

static int falseResult(Tcl_Interp *interp)
{
    Tcl_SetObjResult(interp, Tcl_NewBooleanObj(0));
    return TCL_OK;
}

static int applyCursor(ClientData data, Tcl_Interp *interp, int objc,
                       Tcl_Obj *const objv[])
{
    Tk_Window mainWindow, window;
    Display *display;
    Cursor cursor;
    Tk_ErrorHandler handler;
    Tcl_Obj *query[3];
    int i, status, inherited, failed = 0, size = 0;
    const char *theme = NULL;
    (void)data;
    if (objc != 2 && objc != 4) {
        Tcl_WrongNumArgs(interp, 1, objv, "toplevel ?theme size?");
        return TCL_ERROR;
    }
    if (objc == 4) {
        theme = Tcl_GetString(objv[2]);
        if (Tcl_GetIntFromObj(interp, objv[3], &size) != TCL_OK) return TCL_ERROR;
        if (strlen(theme) > 512 || theme[0] == '.' || strpbrk(theme, "/\\\\") ||
            size < 0 || size > 1024) return falseResult(interp);
        if (!theme[0]) theme = NULL;
    }
    mainWindow = Tk_MainWindow(interp);
    if (mainWindow == NULL) return falseResult(interp);
    window = Tk_NameToWindow(interp, Tcl_GetString(objv[1]), mainWindow);
    if (window == NULL || !Tk_IsTopLevel(window)) return falseResult(interp);
    /* Check the actual widget option, not only its option database.
     * Even a direct call cannot overwrite a concrete Tk cursor. */
    query[0] = objv[1];
    query[1] = Tcl_NewStringObj("cget", -1);
    query[2] = Tcl_NewStringObj("-cursor", -1);
    for (i = 0; i < 3; ++i) Tcl_IncrRefCount(query[i]);
    status = Tcl_EvalObjv(interp, 3, query, TCL_EVAL_GLOBAL);
    inherited = status == TCL_OK && Tcl_GetStringResult(interp)[0] == '\0';
    for (i = 0; i < 3; ++i) Tcl_DecrRefCount(query[i]);
    Tcl_ResetResult(interp);
    if (!inherited) return falseResult(interp);
    /* A widget command could have run callbacks; resolve again. */
    mainWindow = Tk_MainWindow(interp);
    if (mainWindow == NULL) return falseResult(interp);
    window = Tk_NameToWindow(interp, Tcl_GetString(objv[1]), mainWindow);
    if (window == NULL || !Tk_IsTopLevel(window)) return falseResult(interp);
    {
        Tk_Uid resource = Tk_GetOption(window, "cursor", "Cursor");
        if (resource != NULL && resource[0] != '\0') return falseResult(interp);
    }
    if (!triedLibrary) {
        triedLibrary = 1;
        cursorLibrary = dlopen("libXcursor.so.1", RTLD_LAZY | RTLD_LOCAL);
        if (cursorLibrary != NULL) {
            /* POSIX dlsym supports function pointer conversion. */
            loadCursor = (LoadCursor)dlsym(cursorLibrary, "XcursorLibraryLoadCursor");
            loadImages = (LoadImages)dlsym(cursorLibrary, "XcursorLibraryLoadImages");
            imagesCursor = (ImagesCursor)dlsym(cursorLibrary, "XcursorImagesLoadCursor");
            destroyImages = (DestroyImages)dlsym(cursorLibrary, "XcursorImagesDestroy");
            getTheme = (GetTheme)dlsym(cursorLibrary, "XcursorGetTheme");
            getSize = (GetSize)dlsym(cursorLibrary, "XcursorGetDefaultSize");
        }
    }
    if (loadCursor == NULL) return falseResult(interp);
    display = Tk_Display(window);
    /* Scope error handling to this request sequence; no global Xlib
     * error-handler replacement. An unavailable cursor leaves Tk intact. */
    handler = Tk_CreateErrorHandler(display, -1, -1, -1, nativeError, &failed);
    Tk_MakeWindowExist(window);
    if (theme != NULL || size != 0) {
        cursor = None;
        if (loadImages != NULL && imagesCursor != NULL && destroyImages != NULL &&
            getTheme != NULL && getSize != NULL) {
            XcursorImages *images;
            const char *effectiveTheme = theme != NULL ? theme : getTheme(display);
            int effectiveSize = size != 0 ? size : getSize(display);
            images = effectiveSize > 0 && effectiveSize <= 1024
                ? loadImages("left_ptr", effectiveTheme, effectiveSize) : NULL;
            if (images != NULL) {
                cursor = imagesCursor(display, images);
                destroyImages(images);
            }
        }
        /* Never fall back to a possibly stale display-cache cursor when
         * a concrete new theme/size was requested. Failure leaves the
         * existing window cursor alone. */
    } else {
        cursor = loadCursor(display, "left_ptr");
    }
    if (cursor != None) {
        if (!failed && Tk_WindowId(window) != None) {
            XDefineCursor(display, Tk_WindowId(window), cursor);
        } else {
            failed = 1;
        }
        /* The server retains the window's reference until replacement. */
        XFreeCursor(display, cursor);
    } else {
        failed = 1;
    }
    Tk_DeleteErrorHandler(handler);
    XSync(display, False);
    Tcl_SetObjResult(interp, Tcl_NewBooleanObj(!failed));
    return TCL_OK;
}

DLLEXPORT int Nativecursor_Init(Tcl_Interp *interp)
{
    if (Tcl_InitStubs(interp, TCL_VERSION, 0) == NULL ||
        Tk_InitStubs(interp, TK_VERSION, 0) == NULL) {
        return TCL_ERROR;
    }
    if (Tcl_EvalEx(interp, "namespace eval ::nativeui::cursor {}", -1,
                   TCL_EVAL_GLOBAL) != TCL_OK) return TCL_ERROR;
    Tcl_CreateObjCommand(interp, "::nativeui::cursor::native_apply_x11",
                         applyCursor, NULL, NULL);
    return Tcl_PkgProvide(interp, "nativeui::xcursor", "0.1");
}
