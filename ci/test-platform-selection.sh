#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Regression controls for every platform aggregate and selection input.
set -eu
script="$(dirname "$0")/platform-selection.sh"
run() { "${AGENT_TEST_PLATFORM_SHELL:-sh}" "$script" "$@"; }
expect_fail() {
    if run "$@" >/dev/null 2>&1; then
        printf 'Unexpected acceptance: %s\n' "$*" >&2; exit 1
    fi
}
for group in unix desktop all; do
    [ "$(run select push "refs/heads/tests/agent-platform-qualification-$group-example" "")" = "$group" ]
    [ "$(run select workflow_dispatch refs/heads/main "$group")" = "$group" ]
    case "$group" in
      unix) valid='success success success success skipped skipped'; count=5 ;;
      desktop) valid='skipped skipped skipped skipped success success'; count=2 ;;
      all) valid='success success success success success success'; count=7 ;;
    esac
    result="$(run check "$group" $valid)"
    printf '%s\n' "$result" | grep -qx "AGENT_PLATFORM_QUALIFIED group=$group jobs=$count"
    if [ "$group" = all ]; then
        printf '%s\n' "$result" | grep -qx AGENT_FULL_PLATFORM_QUALIFIED
    elif printf '%s\n' "$result" | grep -q AGENT_FULL_PLATFORM_QUALIFIED; then
        echo 'Partial qualification falsely reported full success' >&2; exit 1
    fi
    for target in 1 2 3 4 5 6; do
        for wrong in success skipped failure cancelled; do
            pos=0
            values=
            for actual in $valid; do
                pos=$((pos + 1))
                if [ "$pos" = "$target" ]; then
                    if [ "$actual" = "$wrong" ]; then values=; break; fi
                    values="$values $wrong"
                else
                    values="$values $actual"
                fi
            done
            [ -z "$values" ] || expect_fail check "$group" $values
        done
    done
done
[ "$(run select push refs/heads/develop "" true)" = all ]
expect_fail select push refs/heads/develop "" false
expect_fail select push refs/heads/develop ""
expect_fail select push refs/heads/main "" true
expect_fail select push refs/heads/main ""
expect_fail select push refs/heads/tests/agent-platform-qualification-unknown-20261231 ""
expect_fail select workflow_dispatch refs/heads/main bogus
expect_fail select pull_request refs/heads/main all
expect_fail check all success success success skipped success success
expect_fail check bogus success success success success success success
echo 'PASS: all three selections, six status positions, incomplete and unexpected results'
