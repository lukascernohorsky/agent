CC ?= cc
CFLAGS ?= -O2
PKG_CONFIG ?= pkg-config
LIBAI ?= ../libai
LIBAI_INCLUDE ?= $(LIBAI)/src
LIBAI_ARCHIVE ?= $(LIBAI)/build/libai.a
LIBAI_FIXTURE ?= $(LIBAI)/tests/http_fixture.tcl
PREFIX ?= /usr/local
EXEEXT ?=
AGENT_SOURCES = src/agent.c src/main.c src/session_archive.c src/tui_input.c src/workspace.c
TOKEN_USAGE_CPPFLAGS ?=
# Set TOKEN_USAGE_CPPFLAGS=-DAGENT_ENABLE_TOKEN_USAGE with matching libai headers/archive.
all: build/agent$(EXEEXT)

build/agent$(EXEEXT): $(AGENT_SOURCES) src/agent.h src/session.h src/session_archive.h src/context_display.h src/tui_input.h src/workspace.h $(LIBAI_ARCHIVE) Makefile force-agent-build
	mkdir -p build
	$(CC) $(CPPFLAGS) $(TOKEN_USAGE_CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" $(AGENT_SOURCES) $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o $@

check:
	$(TCLSH) ci/check-native-host.tcl
	$(TCLSH) tests/nativeui-cursor.test
	$(TCLSH) tests/nativeui-appearance.test
	$(TCLSH) tests/tui.test
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc tests/core.c src/agent.c -o build/core$(EXEEXT)
	./build/core$(EXEEXT)
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc tests/session.c -o build/session$(EXEEXT)
	./build/session$(EXEEXT)
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc tests/session_archive.c src/session_archive.c -o build/session-archive$(EXEEXT)
	./build/session-archive$(EXEEXT)
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc tests/history_turn_tools.c -o build/history-turn-tools$(EXEEXT)
	./build/history-turn-tools$(EXEEXT)

# Installation deliberately consumes an already built executable.
install:
	test -f build/agent$(EXEEXT)
	mkdir -p "$(DESTDIR)$(PREFIX)/bin"
	cp build/agent$(EXEEXT) "$(DESTDIR)$(PREFIX)/bin"/

# Optional frontend scripts, independently installable without Tcl/Tk or libai.
install-frontends:
	mkdir -p "$(DESTDIR)$(PREFIX)/share/agent"
	cp ui/agent.tcl ui/terminal.tcl ui/tui.tcl ui/tui-keys.tcl ui/gui.tcl ui/text.tcl ui/session.tcl ui/appearance.tcl "$(DESTDIR)$(PREFIX)/share/agent"/
	mkdir -p "$(DESTDIR)$(PREFIX)/share/agent/nativeui"
	cp ui/nativeui/cursor.tcl ui/nativeui/appearance.tcl ui/nativeui/pkgIndex.tcl ui/nativeui/nativecursor.c ui/nativeui/nativecursor.mk "$(DESTDIR)$(PREFIX)/share/agent/nativeui"/
	@if test -f ui/nativeui/nativecursor.so; then cp ui/nativeui/nativecursor.so "$(DESTDIR)$(PREFIX)/share/agent/nativeui"/; fi

clean:
	rm -rf build
.PHONY: all check clean install install-frontends force-agent-build
force-agent-build:

TCLSH ?= tclsh
PYTHON ?= python3
# Optional Linux PTY qualification; no Python dependency in all/check.
check-tui-pty:
	$(TCLSH) ci/check-native-host.tcl
	$(MAKE) all
	$(PYTHON) tests/tui-pty.py ./build/agent$(EXEEXT) $(TCLSH)
.PHONY: check-tui-pty
build/cache-env$(EXEEXT): tests/cache-env.c Makefile
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra tests/cache-env.c -o $@

integration:
	$(TCLSH) ci/check-native-host.tcl
	$(MAKE) all check build/cache-env$(EXEEXT)
	$(TCLSH) tests/modes-native.tcl ./build/agent$(EXEEXT)
	$(TCLSH) tests/workspace-native.tcl ./build/agent$(EXEEXT)
	$(TCLSH) tests/interactive-status.tcl ./build/agent$(EXEEXT)
	$(TCLSH) "$(LIBAI_FIXTURE)" $(TCLSH) tests/loopback.tcl ./build/agent$(EXEEXT)
	$(TCLSH) "$(LIBAI_FIXTURE)" $(TCLSH) tests/runtime-context-loopback.tcl ./build/agent$(EXEEXT)
	$(TCLSH) "$(LIBAI_FIXTURE)" $(TCLSH) tests/model-catalog-loopback.tcl ./build/agent$(EXEEXT)
	$(TCLSH) "$(LIBAI_FIXTURE)" $(TCLSH) tests/model-info-loopback.tcl ./build/agent$(EXEEXT)
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc -I"$(LIBAI_INCLUDE)" src/agent.c src/session_archive.c tests/session-archive-stream.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/session-archive-stream$(EXEEXT)
	$(TCLSH) tests/session-archive-fixture.tcl $(TCLSH) tests/session-archive-loopback.tcl ./build/agent$(EXEEXT) ./build/session-archive-stream$(EXEEXT)
	$(TCLSH) tests/history-turn-fixture.tcl $(TCLSH) tests/history-turn-loopback.tcl ./build/agent$(EXEEXT)
	$(TCLSH) tests/draft-native-fixture.tcl $(TCLSH) tests/draft-native-loopback.tcl ./build/agent$(EXEEXT)
	$(MAKE) check-native-draft
	$(TCLSH) tests/sampling-fixture.tcl $(TCLSH) tests/sampling-loopback.tcl ./build/agent$(EXEEXT)
	$(TCLSH) tests/response-format-local.tcl ./build/agent$(EXEEXT)
	if ./build/agent$(EXEEXT) --help | grep -q '^Response format: AGENT_RESPONSE_FORMAT='; then \
	    $(TCLSH) tests/response-format-fixture.tcl $(TCLSH) tests/response-format-loopback.tcl ./build/agent$(EXEEXT); \
	fi
	$(TCLSH) -encoding utf-8 tests/stop-local.tcl ./build/agent$(EXEEXT)
	if ./build/agent$(EXEEXT) --help | grep -q '^Stop sequences: AGENT_STOP_1'; then \
	    $(TCLSH) -encoding utf-8 tests/stop-fixture.tcl $(TCLSH) -encoding utf-8 tests/stop-loopback.tcl ./build/agent$(EXEEXT); \
	fi
	$(TCLSH) tests/generation-options.tcl ./build/agent$(EXEEXT) "$(LIBAI_FIXTURE)"
.PHONY: integration

# Verify both configuration transitions without removing build artifacts.
check-token-toggle:
	$(TCLSH) ci/check-native-host.tcl
	$(MAKE) all TOKEN_USAGE_CPPFLAGS=
	$(TCLSH) tests/token-toggle.tcl ./build/agent$(EXEEXT) off
	$(MAKE) all TOKEN_USAGE_CPPFLAGS=-DAGENT_ENABLE_TOKEN_USAGE
	$(TCLSH) tests/token-toggle.tcl ./build/agent$(EXEEXT) on
	if test -n "$(LIBAI_FIXTURE)"; then \
	    AGENT_REQUIRE_OPTIONS=1 AGENT_REQUIRE_TOKEN_USAGE=1 $(TCLSH) tests/generation-options.tcl ./build/agent$(EXEEXT) "$(LIBAI_FIXTURE)"; \
	fi
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc -I"$(LIBAI_INCLUDE)" tests/context_display.c -o build/context-display$(EXEEXT)
	./build/context-display$(EXEEXT)
	$(MAKE) all TOKEN_USAGE_CPPFLAGS=
	$(TCLSH) tests/token-toggle.tcl ./build/agent$(EXEEXT) off
.PHONY: check-token-toggle

# Compile the production CLI against an isolated dispatch fixture. No sockets
# are used and any unplanned request causes the fixture to fail.
check-runtime-context:
	$(TCLSH) ci/check-native-host.tcl
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -Dlibai_ollama_runtime_query=agent_test_runtime_query -Dide_provider_execute=agent_test_provider_execute $(AGENT_SOURCES) tests/runtime_context_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/runtime-context-off$(EXEEXT)
	$(TCLSH) tests/runtime-context-mock.tcl ./build/runtime-context-off$(EXEEXT) off
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -DAGENT_ENABLE_TOKEN_USAGE -Dlibai_ollama_runtime_query=agent_test_runtime_query -Dide_provider_execute=agent_test_provider_execute $(AGENT_SOURCES) tests/runtime_context_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/runtime-context-on$(EXEEXT)
	$(TCLSH) tests/runtime-context-mock.tcl ./build/runtime-context-on$(EXEEXT) on
.PHONY: check-runtime-context

# Exercise the exact production model catalog dispatcher with deterministic
# no-network fixtures, including failed refresh and explicit model changes.
check-model-catalog:
	$(TCLSH) ci/check-native-host.tcl
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -Dide_provider_execute=agent_catalog_provider_execute -Dlibai_ollama_runtime_query=agent_catalog_runtime_query $(AGENT_SOURCES) tests/model_catalog_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/model-catalog-off$(EXEEXT)
	$(TCLSH) tests/model-catalog-mock.tcl ./build/model-catalog-off$(EXEEXT) off
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -DAGENT_ENABLE_TOKEN_USAGE -Dide_provider_execute=agent_catalog_provider_execute -Dlibai_ollama_runtime_query=agent_catalog_runtime_query $(AGENT_SOURCES) tests/model_catalog_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/model-catalog-on$(EXEEXT)
	$(TCLSH) tests/model-catalog-mock.tcl ./build/model-catalog-on$(EXEEXT) on
.PHONY: check-model-catalog

# Test model metadata independently of runtime and chat via exact dispatch.
check-model-info:
	$(TCLSH) ci/check-native-host.tcl
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -Dide_provider_execute=agent_info_provider_execute -Dlibai_ollama_runtime_query=agent_info_runtime_query -Dlibai_ollama_model_context_query=agent_info_model_query $(AGENT_SOURCES) tests/model_info_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/model-info-off$(EXEEXT)
	$(TCLSH) tests/model-info-mock.tcl ./build/model-info-off$(EXEEXT) off
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -DAGENT_ENABLE_TOKEN_USAGE -Dide_provider_execute=agent_info_provider_execute -Dlibai_ollama_runtime_query=agent_info_runtime_query -Dlibai_ollama_model_context_query=agent_info_model_query $(AGENT_SOURCES) tests/model_info_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/model-info-on$(EXEEXT)
	$(TCLSH) tests/model-info-mock.tcl ./build/model-info-on$(EXEEXT) on
.PHONY: check-model-info

check-session-archive:
	$(TCLSH) ci/check-native-host.tcl
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -Dide_provider_execute=agent_archive_provider_execute $(AGENT_SOURCES) tests/session_archive_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/session-archive-off$(EXEEXT)
	$(TCLSH) tests/session-archive-mock.tcl ./build/session-archive-off$(EXEEXT) off
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -DAGENT_ENABLE_TOKEN_USAGE -Dide_provider_execute=agent_archive_provider_execute $(AGENT_SOURCES) tests/session_archive_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/session-archive-on$(EXEEXT)
	$(TCLSH) tests/session-archive-mock.tcl ./build/session-archive-on$(EXEEXT) on
.PHONY: check-session-archive

check-session-wire:
	$(TCLSH) ci/check-native-host.tcl
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -Dide_provider_execute=agent_wire_provider_execute $(AGENT_SOURCES) tests/session_wire_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/session-wire-off$(EXEEXT)
	$(TCLSH) -encoding utf-8 tests/session-wire-mock.tcl ./build/session-wire-off$(EXEEXT) off
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -DAGENT_ENABLE_TOKEN_USAGE -Dide_provider_execute=agent_wire_provider_execute $(AGENT_SOURCES) tests/session_wire_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/session-wire-on$(EXEEXT)
	$(TCLSH) -encoding utf-8 tests/session-wire-mock.tcl ./build/session-wire-on$(EXEEXT) on
.PHONY: check-session-wire

check-history-turn-tools:
	$(TCLSH) ci/check-native-host.tcl
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -Dide_provider_execute=agent_turn_provider_execute $(AGENT_SOURCES) tests/history_turn_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/history-turn-off$(EXEEXT)
	$(TCLSH) tests/history-turn-mock.tcl ./build/history-turn-off$(EXEEXT) off
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -DAGENT_ENABLE_TOKEN_USAGE -Dide_provider_execute=agent_turn_provider_execute $(AGENT_SOURCES) tests/history_turn_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/history-turn-on$(EXEEXT)
	$(TCLSH) tests/history-turn-mock.tcl ./build/history-turn-on$(EXEEXT) on
.PHONY: check-history-turn-tools


# Local draft controls use a provider stub that terminates if reached.
check-native-draft:
	$(TCLSH) ci/check-native-host.tcl
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -Dide_provider_execute=agent_draft_no_request $(AGENT_SOURCES) tests/draft_no_request.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/draft-off$(EXEEXT)
	$(TCLSH) tests/draft-native.tcl ./build/draft-off$(EXEEXT)
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -I"$(LIBAI_INCLUDE)" -DAGENT_ENABLE_TOKEN_USAGE -Dide_provider_execute=agent_draft_no_request $(AGENT_SOURCES) tests/draft_no_request.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/draft-on$(EXEEXT)
	$(TCLSH) tests/draft-native.tcl ./build/draft-on$(EXEEXT)
.PHONY: check-native-draft

# Exercise both compile-time modes and legacy opt-out through an isolated fixture.
check-cache-details:
	$(TCLSH) ci/check-native-host.tcl
	$(MAKE) all TOKEN_USAGE_CPPFLAGS=
	$(MAKE) build/cache-env$(EXEEXT)
	$(TCLSH) tests/cache-local.tcl ./build/agent$(EXEEXT) ./build/cache-env$(EXEEXT)
	$(MAKE) all TOKEN_USAGE_CPPFLAGS=-DAGENT_ENABLE_TOKEN_USAGE
	$(TCLSH) tests/cache-local.tcl ./build/agent$(EXEEXT) ./build/cache-env$(EXEEXT)
	if ./build/agent$(EXEEXT) --help | grep -q '^Cache details: AGENT_CACHE_DETAILS='; then \
	    $(TCLSH) tests/cache-fixture.tcl $(TCLSH) tests/cache-loopback.tcl ./build/agent$(EXEEXT); \
	fi
	$(MAKE) all TOKEN_USAGE_CPPFLAGS=
.PHONY: check-cache-details

# Production CLI output collection, both compile-time token modes.
check-output-capture:
	$(TCLSH) ci/check-native-host.tcl
	mkdir -p build
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc -I"$(LIBAI_INCLUDE)" -Dide_provider_execute=agent_output_provider_execute $(AGENT_SOURCES) tests/output_capture_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/output-capture-off$(EXEEXT)
	$(TCLSH) tests/output-capture-mock.tcl ./build/output-capture-off$(EXEEXT)
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=c17 -Wall -Wextra -Isrc -I"$(LIBAI_INCLUDE)" -DAGENT_ENABLE_TOKEN_USAGE -Dide_provider_execute=agent_output_provider_execute $(AGENT_SOURCES) tests/output_capture_mock.c $(LIBAI_ARCHIVE) $(LDFLAGS) `$(PKG_CONFIG) --libs libcurl` -o build/output-capture-on$(EXEEXT)
	$(TCLSH) tests/output-capture-mock.tcl ./build/output-capture-on$(EXEEXT)
.PHONY: check-output-capture
