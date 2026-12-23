CC ?= cc
CFLAGS ?= -O2
PKG_CONFIG ?= pkg-config
LIBAI ?= ../libai
PREFIX ?= /usr/local
all: build/agent

build/agent: src/main.c src/agent.c src/agent.h src/session.h $(LIBAI)/build/libai.a
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I$(LIBAI)/src src/agent.c src/main.c $(LIBAI)/build/libai.a $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o $@

check:
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc tests/core.c src/agent.c -o build/core
	./build/core
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc tests/session.c -o build/session
	./build/session

install: all
	mkdir -p $(DESTDIR)$(PREFIX)/bin
	cp build/agent $(DESTDIR)$(PREFIX)/bin/

clean:
	rm -rf build
.PHONY: all check clean install

TCLSH ?= tclsh
integration: all check
	$(TCLSH) $(LIBAI)/tests/http_fixture.tcl $(TCLSH) tests/loopback.tcl ./build/agent
.PHONY: integration
