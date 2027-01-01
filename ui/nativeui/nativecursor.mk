# SPDX-License-Identifier: Apache-2.0
# Optional X11 native cursor module; never a prerequisite of ordinary GUI,
# CLI, headless builds or tests. Select matching Tcl/Tk toolkit pkg-config
# modules (e.g. tcl8.6 tk8.6 or tcl9.0 tk9.0).
CC ?= cc
PKG_CONFIG ?= pkg-config
TCL_PC ?= tcl
TK_PC ?= tk
DL_LIBS ?= -ldl
CFLAGS ?= -O2

nativecursor.so: nativecursor.c nativecursor.mk
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -fPIC -shared \
	    `$(PKG_CONFIG) --cflags $(TCL_PC) $(TK_PC) x11` \
	    -o $@ nativecursor.c $(LDFLAGS) \
	    `$(PKG_CONFIG) --libs $(TCL_PC) $(TK_PC) x11` $(DL_LIBS)

clean:
	rm -f nativecursor.so
.PHONY: clean
