#!/usr/bin/env bash
# Tests scripts/immich2-upstream-merge.sh on a throwaway repo: an upstream with tags v1 and v2 (its app under mobile/),
# and our history cut from v1 (the app under android/, trailer Upstream-Tag: v1).
#   1. A run keeps another run's graft refs (refs/immich2-upstream-graft/OTHER/...) and leaves none of its own.
#   2. --check v1 v2 names a file we edited that v2 deleted and the merge kept.
set -euo pipefail
script=$(cd "$(dirname "$0")" && pwd)/immich2-upstream-merge.sh
repo=$(mktemp -d "${TMPDIR:-/tmp}/immich2-merge-test.XXXXXX")
trap 'rm -rf "$repo"' EXIT
cd "$repo"
git init -q -b main
g() { git -c user.name=test -c user.email=test@immich2.test "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

# Upstream: v1, then v2 changes a.txt and deletes gone.txt.
git checkout -q --orphan upstream
mkdir mobile
lines=$(seq 1 20)  # long enough for git to see the move from mobile/ to android/
printf '%s\n' "$lines" > mobile/a.txt; printf '%s\n' "$lines" > mobile/gone.txt
g add -A; g commit -q -m v1; g tag v1
printf '%s\nupstream\n' "$lines" > mobile/a.txt; git rm -q mobile/gone.txt
g add -A; g commit -q -m v2; g tag v2

# Ours: v1's tree under android/, with our edit to gone.txt, no shared history.
git checkout -q --orphan main
git read-tree --empty && rm -rf mobile
mkdir android
printf '%s\n' "$lines" > android/a.txt; printf '%s\nours\n' "$lines" > android/gone.txt
g add -A; g commit -q -m "cut" -m "Upstream-Tag: v1"
git branch -q -D upstream

# Another run's graft, as a second worktree would have it mid-merge.
other=refs/immich2-upstream-graft/other-run/$(git rev-parse HEAD)
git update-ref "$other" "$(git rev-parse v1)"

out=$(bash "$script" v2 2>&1) || true
git rev-parse -q --verify "$other" >/dev/null || fail "a run deleted another run's graft ref $other"
left=$(git for-each-ref --format='%(refname)' refs/immich2-upstream-graft/ | grep -vF "$other" || true)
[ -z "$left" ] || fail "a run left its own graft refs: $left"
grep -q 'merging against v1' <<<"$out" || fail "no graft-based merge: $out"
[ "$(tail -1 android/a.txt)" = upstream ] || fail "upstream's change to a.txt was not merged"
grep -qx '  android/gone.txt.*' <<<"$out" || fail "the merge did not list our edited file upstream deleted: $out"
git add android/gone.txt  # resolved: keep our edit

check=$(bash "$script" --check v1 v2 2>&1) || true
grep -qF 'android/gone.txt' <<<"$check" || fail "--check is silent on our edit of a file upstream deleted: $check"
echo "upstream merge: per-run graft refs, and --check lists our kept edit of an upstream-deleted file"
