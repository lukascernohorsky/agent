CC ?= cc
CFLAGS ?= -O2
PKG_CONFIG ?= pkg-config
LIBAI ?= ../libai
LIBAI_INCLUDE ?= $(LIBAI)/src
LIBAI_ARCHIVE ?= $(LIBAI)/build/libai.a
LIBAI_FIXTURE ?= $(LIBAI)/tests/http_fixture.tcl
PREFIX ?= /usr/local
TOKEN_USAGE_CPPFLAGS ?=
# Set TOKEN_USAGE_CPPFLAGS=-DAGENT_ENABLE_TOKEN_USAGE with matching libai headers/archive.
all: build/agent

build/agent: src/main.c src/agent.c src/agent.h src/session.h src/context_display.h $(LIBAI_ARCHIVE) Makefile force-agent-build
	mkdir -p build
	$(CC) $(CPPFLAGS) $(TOKEN_USAGE_CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" src/agent.c src/main.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o $@

check:
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc tests/core.c src/agent.c -o build/core
	./build/core
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc tests/session.c -o build/session
	./build/session

# Installation deliberately consumes an already built executable.
install:
	test -f build/agent
	mkdir -p "$(DESTDIR)$(PREFIX)/bin"
	cp build/agent "$(DESTDIR)$(PREFIX)/bin"/

clean:
	rm -rf build
.PHONY: all check clean install force-agent-build
force-agent-build:

TCLSH ?= tclsh
integration: all check
	$(TCLSH) tests/interactive-status.tcl ./build/agent
	$(TCLSH) "$(LIBAI_FIXTURE)" $(TCLSH) tests/loopback.tcl ./build/agent
.PHONY: integration

# Verify both configuration transitions without removing build artifacts.
check-token-toggle:
	$(MAKE) all TOKEN_USAGE_CPPFLAGS=
	printf '/usage\n/context\n/quit\n' | ./build/agent ollama http://127.0.0.1:1/api/chat test --interactive 2>build/token-toggle.log
	grep -F 'Token usage support not compiled in' build/token-toggle.log
	grep -F 'Last measured input budget used: unknown (token usage support not compiled in)' build/token-toggle.log
	$(MAKE) all TOKEN_USAGE_CPPFLAGS=-DAGENT_ENABLE_TOKEN_USAGE
	printf '/usage\n/context\n/quit\n' | ./build/agent ollama http://127.0.0.1:1/api/chat test --interactive 2>build/token-toggle.log
	grep -F 'Token usage unavailable' build/token-toggle.log
	grep -F 'Last measured input budget used: unknown' build/token-toggle.log
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc -I"$(LIBAI_INCLUDE)" tests/context_display.c -o build/context-display
	./build/context-display
	$(MAKE) all TOKEN_USAGE_CPPFLAGS=
	printf '/usage\n/context\n/quit\n' | ./build/agent ollama http://127.0.0.1:1/api/chat test --interactive 2>build/token-toggle.log
	grep -F 'Token usage support not compiled in' build/token-toggle.log
	grep -F 'Last measured input budget used: unknown (token usage support not compiled in)' build/token-toggle.log
.PHONY: check-token-toggle
