#!/bin/sh
# The module tests, all at once: tests/run.sh [code folder, default this repo]
# Needs LuaJIT (apt install luajit), or LUAJIT=/path/to/luajit.
# Each scenario is its own process with its own empty config folder; your
# private/ is never read.
T=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "${1:-$T/..}" && pwd) || exit 2
LUA=${LUAJIT:-luajit}
command -v "$LUA" >/dev/null || { echo "LuaJIT not found: apt install luajit, or set LUAJIT"; exit 2; }
TMP=$(mktemp -d) || exit 2
trap 'rm -rf "$TMP"' EXIT
trap 'exit 130' INT TERM

start() {   # start <file> <scenario> [folder]
  dir=${3:-$TMP/$1_$2}
  mkdir -p "$dir"
  ( "$LUA" "$T/unit/$1.lua" "$T" "$ROOT" "$2" "$dir" >"$TMP/$1_$2.out" 2>&1
    echo $? >"$TMP/$1_$2.rc" ) &
  names="$names $1_$2"
}
names=
for s in plan login su alerts travel camp; do start small $s; done
for s in owned map import dt spup player save lines writes; do start data $s; done
for s in cp affects moons where target defer hunt; do start reply $s; done
for s in typed defer files; do start braces $s; done
for s in check1 check2 check3 commands; do start routes $s; done
# A full disk: SMALL_DISK is an empty folder on a disk of a few MB (CI mounts one)
[ -n "$SMALL_DISK" ] && start data full "$SMALL_DISK"
wait

bad=0
for x in $names; do
  if [ "$(cat "$TMP/$x.rc")" = 0 ]; then echo "ok    $x: $(tail -1 "$TMP/$x.out" | sed 's/^.*: \([0-9]* checks\)/\1/')"
  else bad=$((bad + 1)); echo "FAIL  $x"; sed 's/^/      /' "$TMP/$x.out"; fi
done
[ -n "$SMALL_DISK" ] || echo "skip  data_full: no SMALL_DISK"
[ $bad = 0 ] && echo "all passed" || { echo "$bad failed"; exit 1; }
