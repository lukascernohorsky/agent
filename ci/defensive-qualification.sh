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
expected_commit=b46209b587f208f18e9d1c195e527ac8e924992680b758d183a9779825851baf
expected_tree=6701a4e9d821a9bdd8a636d61fbd9ed0b0ccdad5348ce26da1e9b826b91df0fb
actual_commit=$(git -C "$sdk" rev-parse HEAD)
actual_tree=$(git -C "$sdk" rev-parse 'HEAD^{tree}')
if [ "$actual_commit" != "$expected_commit" ] || [ "$actual_tree" != "$expected_tree" ]; then
    printf '%s\n' "Unexpected libai SDK commit/tree: $actual_commit / $actual_tree" "Expected: $expected_commit / $expected_tree" >&2
    exit 1
fi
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
make CC=gcc CFLAGS="$san" LDFLAGS='-fsanitize=address,undefined' LIBAI_INCLUDE="$sdk/src" LIBAI_ARCHIVE="$report/libai/libai.a" all check-runtime-context check-model-catalog check-model-info check-session-archive check-session-wire check-history-turn-tools check-native-draft check-output-capture
readelf -d build/agent >"$report/sanitized-agent.dynamic"
grep -q 'Shared library: \[libasan.so' "$report/sanitized-agent.dynamic"
grep -q 'Shared library: \[libubsan.so' "$report/sanitized-agent.dynamic"
echo 'PASS: existing no-provider native tests with ASan/UBSan; stack usage reports are baseline only'
