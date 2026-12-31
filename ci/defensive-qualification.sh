#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Explicit Linux lane for an ordinary, clean Agent checkout. No provider.
set -eu
[ "$#" -eq 2 ] || { echo 'usage: sh ci/defensive-qualification.sh SDK_CHECKOUT NEW_ABSOLUTE_REPORT_DIR' >&2; exit 2; }
sdk=$(cd "$1" && pwd)
case "$2" in /*) ;; *) echo 'absolute report path required' >&2; exit 2;; esac
report=$2
case "$report" in *[!A-Za-z0-9_./-]*) echo 'simple path required' >&2; exit 2;; esac
mkdir "$report"
test "$(git -C "$sdk" rev-parse HEAD)" = 8bb5a4c44005720d4872d210a0c3a549f3d91899199c7d9d30f677b616e9c18f
test "$(git -C "$sdk" rev-parse 'HEAD^{tree}')" = ea70c6de82bd78a4f8dc44b97e90d328b5da5eec5d9a0144fbd85a4e2e33983e
test ! -e build || { echo 'qualification requires a fresh Agent checkout' >&2; exit 2; }
export LC_ALL=C
ulimit -c 0
gcc --version >"$report/compiler.txt"
# Separate optimized production frames for both token settings.
# Baseline measurements, not a whole-call-chain proof or a release claim.
for mode in off on; do
    mkdir "$report/$mode"
    opt=; [ "$mode" = off ] || opt=-DAGENT_ENABLE_TOKEN_USAGE
    for src in agent main session_archive; do
        gcc -std=c17 -O2 -Wall -Wextra -Wframe-larger-than=32768 -Wstack-usage=65536 -fstack-usage -fstack-protector-strong -D_FORTIFY_SOURCE=2 $opt -I"$sdk/src" -c "src/$src.c" -o "$report/$mode/$src.o"
        test -s "$report/$mode/$src.su"
    done
    awk -F '\t' 'NF!=3 || $2 !~ /^[0-9]+$/ || ($3!="static" && $3!="dynamic,bounded") {bad=1; next} {print} END{if(bad) exit 1}' "$report/$mode/"*.su >"$report/stack-$mode.tsv"
done
san='-O1 -g -fno-omit-frame-pointer -fstack-protector-strong -fsanitize=address,undefined -fno-sanitize-recover=all'
export ASAN_OPTIONS=detect_leaks=1:halt_on_error=1
export UBSAN_OPTIONS=halt_on_error=1
# Exact instrumented libai SDK; no network provider is contacted by the
# selected Agent mocks or ordinary native tests.
make -C "$sdk" all CC=gcc BUILD_DIR="$report/libai" CFLAGS="$san"
make CC=gcc CFLAGS="$san" LDFLAGS='-fsanitize=address,undefined' check
make CC=gcc CFLAGS="$san" LDFLAGS='-fsanitize=address,undefined' LIBAI_INCLUDE="$sdk/src" LIBAI_ARCHIVE="$report/libai/libai.a" all check-runtime-context check-model-catalog check-model-info check-session-archive check-history-turn-tools check-native-draft check-output-capture
readelf -d build/agent >"$report/sanitized-agent.dynamic"
grep -q 'Shared library: \[libasan.so' "$report/sanitized-agent.dynamic"
grep -q 'Shared library: \[libubsan.so' "$report/sanitized-agent.dynamic"
echo 'PASS: existing no-provider native tests with ASan/UBSan; stack usage reports are baseline only'
