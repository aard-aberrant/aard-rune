#!/bin/sh
# Speed against master and the latest tag: tests/bench/run.sh
# Needs LuaJIT, Python 3 and git with master and the tags fetched. Older
# versions are unpacked from git into a temporary folder; the code tested is
# the working copy. On master itself, the commit before stands for master.
cd "$(dirname "$0")/../.." || exit 2
OLD=$(mktemp -d) || exit 2
trap 'rm -rf "$OLD"' EXIT
trap 'exit 130' INT TERM

head=$(git rev-parse HEAD) || exit 2
master=$(git rev-parse -q --verify origin/master || git rev-parse -q --verify master) || { echo "no master here: git fetch origin master"; exit 2; }
name=master
[ "$master" = "$head" ] && { master=$(git rev-parse -q --verify HEAD^) || exit 2; name=before; }
# the highest version tag, other than one on this very commit
tag=$(for t in $(git tag --list 'v*' --sort=-v:refname); do
  [ "$(git rev-parse "$t^{commit}")" = "$head" ] || { echo "$t"; break; }
done)

unpack() { mkdir "$OLD/$1" && git archive "$2" | tar -x -C "$OLD/$1" || exit 2; }
unpack "$name" "$master"
set -- "$name=$OLD/$name"
if [ -n "$tag" ]; then unpack "$tag" "$tag"; set -- "$@" "$tag=$OLD/$tag"
else echo "no version tag to compare with"; fi
python3 tests/bench/compare.py . "$@"
