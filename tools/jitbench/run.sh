#!/usr/bin/env bash
# Lunar vs LuaJIT on your config: boots a copy of the config in Rune's test
# engine (no game, no login, nothing sent anywhere), replays corpus.txt and
# times each case on both engines, then prints the medians side by side.
#
#   tools/jitbench/run.sh [RUNE_REPO] [COUNT]
#
#   RUNE_REPO  the Rune source tree (default ~/dev/go/rune); not modified -
#              the benchmark goes in with go test -overlay
#   COUNT      runs of the whole suite per engine (default 5); the table
#              shows each case's median
#   BENCHTIME  per case and run, go test's -benchtime (default 1s)
#   PROFILE    one case (e.g. gmcp/vitals-same): profile it on both engines
#              instead of the table (see below)
#
# Needs Go, rsync, and LuaJIT's static library (what make build-jit uses).
# Writes jitbench-lunar.txt and jitbench-luajit.txt (go test's raw output,
# benchstat reads them) into the current directory. Takes ~5-10 min at the
# defaults.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
config=$(cd "$here/../.." && pwd)
repo=$(cd "${1:-$HOME/dev/go/rune}" && pwd)
count=${2:-5}
benchtime=${BENCHTIME:-1s}
out=$PWD

test -f "$repo/lua/engine.go" || { echo "not a Rune tree: $repo" >&2; exit 1; }
test -f "$here/corpus.txt" || { echo "missing $here/corpus.txt (make_corpus.py builds it)" >&2; exit 1; }

# Everything in a temp dir: a config copy (map saves land there, not in
# your map), a HOME and state dir so nothing writes to your real ones
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
rsync -a --exclude .git "$config/" "$tmp/cfg/"
mkdir -p "$tmp/home" "$tmp/state/rune"
printf '{"Replace":{"%s/lua/zz_config_bench_test.go":"%s/config_bench_test.go"}}\n' "$repo" "$here" > "$tmp/overlay.json"

env_vars=(HOME="$tmp/home" XDG_STATE_HOME="$tmp/state" RUNE_BENCH_CONFIG="$tmp/cfg" RUNE_BENCH_CORPUS="$here/corpus.txt")

jit=(env CGO_ENABLED=1 CC="${CC:-clang}")

echo "== what the config does with the corpus (the two should match)"
for e in lunar luajit; do
  flags=(); pre=()
  [ "$e" = luajit ] && { flags=(-tags luajit); pre=("${jit[@]}"); }
  printf '%-7s ' "$e"
  (cd "$repo" && env "${env_vars[@]}" ${pre[@]+"${pre[@]}"} go test ${flags[@]+"${flags[@]}"} -overlay="$tmp/overlay.json" ./lua \
     -run '^$' -bench 'ZZConfig/sanity' -benchtime=1x -v) | grep -o 'one session:.*' \
     || { echo "sanity failed for $e" >&2; exit 1; }
done

# PROFILE=<case> (e.g. gmcp/vitals-same, as the table names it): just that
# case on both engines under Go's CPU profiler; prints where the time goes
# and keeps jitbench-<engine>.pprof here. C time (LuaJIT itself) shows up
# as runtime.cgocall / _ExternalCode - Go can't see inside it
if [ -n "${PROFILE:-}" ]; then
  for e in lunar luajit; do
    flags=(); pre=()
    [ "$e" = luajit ] && { flags=(-tags luajit); pre=("${jit[@]}"); }
    echo "== $e: $PROFILE under the profiler"
    (cd "$repo" && env "${env_vars[@]}" ${pre[@]+"${pre[@]}"} go test ${flags[@]+"${flags[@]}"} -overlay="$tmp/overlay.json" ./lua \
       -run '^$' -bench "ZZConfig/$PROFILE\$" -benchtime="${BENCHTIME:-5s}" -timeout 0 \
       -o "$tmp/$e.test" -cpuprofile "$out/jitbench-$e.pprof") | grep '^Benchmark'
    echo "-- $e: functions by their own time"
    CC="${CC:-clang}" go tool pprof -top -nodecount=25 "$tmp/$e.test" "$out/jitbench-$e.pprof" | sed -n '/flat%/,$p'
    echo "-- $e: functions by time including what they call"
    CC="${CC:-clang}" go tool pprof -top -cum -nodecount=40 "$tmp/$e.test" "$out/jitbench-$e.pprof" | sed -n '/flat%/,$p'
  done
  exit 0
fi

bench='ZZConfig'
echo "== lunar: $count runs"
(cd "$repo" && env "${env_vars[@]}" go test -overlay="$tmp/overlay.json" ./lua \
   -run '^$' -bench "$bench" -benchtime="$benchtime" -count="$count" -timeout 0) | tee "$out/jitbench-lunar.txt" | grep -c '^Benchmark' | sed 's/^/   results: /'
echo "== luajit: $count runs"
(cd "$repo" && env "${env_vars[@]}" "${jit[@]}" go test -tags luajit -overlay="$tmp/overlay.json" ./lua \
   -run '^$' -bench "$bench" -benchtime="$benchtime" -count="$count" -timeout 0) | tee "$out/jitbench-luajit.txt" | grep -c '^Benchmark' | sed 's/^/   results: /'

# The medians, side by side
awk '
function fmt(ns) {
  if (ns >= 1e6) return sprintf("%.1f ms", ns / 1e6)
  if (ns >= 1e3) return sprintf("%.1f us", ns / 1e3)
  return sprintf("%.0f ns", ns)
}
function median(key,   n, i, j, t, a) {
  n = cnt[key]
  for (i = 1; i <= n; i++) a[i] = v[key, i]
  for (i = 2; i <= n; i++) { t = a[i]; for (j = i - 1; j >= 1 && a[j] > t; j--) a[j + 1] = a[j]; a[j + 1] = t }
  return n % 2 ? a[(n + 1) / 2] : (a[n / 2] + a[n / 2 + 1]) / 2
}
FNR == 1 { eng = (FILENAME ~ /luajit/) ? "J" : "L" }
/^BenchmarkZZConfig\// {
  name = $1; sub(/^BenchmarkZZConfig\//, "", name); sub(/-[0-9]+$/, "", name)
  if (name == "sanity") next
  if (!(name in seen)) { seen[name] = 1; order[++norder] = name }
  k = eng SUBSEP name; v[k, ++cnt[k]] = $3
  for (i = 4; i < NF; i++) if ($(i + 1) == "ns/event") { ke = "E" eng SUBSEP name; v[ke, ++cnt[ke]] = $i }
}
END {
  printf "\n%-26s %12s %12s %8s   %s\n", "case (median per op)", "lunar", "luajit", "speedup", "per event (lunar -> luajit)"
  printf "%-26s %12s %12s %8s\n", "--------------------------", "------------", "------------", "-------"
  for (i = 1; i <= norder; i++) {
    n = order[i]; l = median("L" SUBSEP n); j = median("J" SUBSEP n)
    ev = ""
    if (cnt["EL" SUBSEP n] && cnt["EJ" SUBSEP n]) ev = fmt(median("EL" SUBSEP n)) " -> " fmt(median("EJ" SUBSEP n))
    printf "%-26s %12s %12s %7.1fx   %s\n", n, fmt(l), fmt(j), (j > 0 ? l / j : 0), ev
  }
}' "$out/jitbench-lunar.txt" "$out/jitbench-luajit.txt"
