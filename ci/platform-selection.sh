#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Keep group selection and qualification evidence explicit, never infer full
# coverage from selected jobs alone. Linux is a two-member matrix aggregate.
set -eu
fail() { printf '%s\n' "$*" >&2; exit 1; }
case "${1-}" in
  select)
    [ "$#" -eq 4 ] || [ "$#" -eq 5 ] || fail 'Usage: select EVENT REF INPUT [FULL_MARKER]'
    case "$2" in
      push)
        case "$3" in
          refs/heads/tests/agent-platform-qualification-unix-*) echo unix ;;
          refs/heads/tests/agent-platform-qualification-desktop-*) echo desktop ;;
          refs/heads/tests/agent-platform-qualification-all-*) echo all ;;
          refs/heads/develop) [ "${5:-false}" = true ] || fail "No explicit full qualification marker"; echo all ;;
          *) fail "Unrecognized platform qualification ref: $3" ;;
        esac
        ;;
      workflow_dispatch)
        case "$4" in unix|desktop|all) echo "$4" ;; *) fail "Invalid selected group: $4" ;; esac
        ;;
      *) fail "Invalid platform qualification event: $2" ;;
    esac
    ;;
  check)
    [ "$#" -eq 8 ] || fail 'Usage: check GROUP LINUX FREEBSD NETBSD OPENBSD MACOS WINDOWS'
    group=$2
    shift 2
    case "$group" in
      unix) unix=success; desktop=skipped; count=5 ;;
      desktop) unix=skipped; desktop=success; count=2 ;;
      all) unix=success; desktop=success; count=7 ;;
      *) fail "Invalid selected group: $group" ;;
    esac
    # One Linux aggregate represents both configured distro jobs. It is
    # never partially selected: matrix fail-fast is false and both members
    # have identical selection conditions.
    names='linux freebsd netbsd openbsd macos windows'
    for name in $names; do
      actual=$1
      shift
      case "$name" in macos|windows) expected=$desktop ;; *) expected=$unix ;; esac
      printf '%s: expected %s, actual %s\n' "$name" "$expected" "$actual"
      [ "$actual" = "$expected" ] || fail "Platform qualification incomplete: $name"
    done
    printf 'AGENT_PLATFORM_QUALIFIED group=%s jobs=%s\n' "$group" "$count"
    if [ "$group" = all ]; then echo AGENT_FULL_PLATFORM_QUALIFIED; fi
    ;;
  *) fail 'Usage: platform-selection.sh select|check ...' ;;
esac
