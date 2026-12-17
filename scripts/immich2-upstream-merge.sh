#!/usr/bin/env bash
# Merges an upstream Immich release into the current branch with Immich²'s layout in place: upstream's mobile/ is our
# android/, its native/ our core/ (docs/upstream-merge.md).
#   scripts/immich2-upstream-merge.sh v3.4.4    fetch the tag from upstream if needed, merge it, leave it uncommitted
# Git follows the two moves itself: changes and new files under mobile/ and native/ land in android/ and core/. A file
# that both sides changed can still be left at its old path (git loses the rename when the merge base is far back);
# this script merges each of those three ways into its android/ or core/ counterpart and drops the old path. It ends
# by listing what is left to resolve by hand. It never commits: check, resolve, then `git commit`.
set -euo pipefail
[ $# = 1 ] || { echo "usage: $0 TAG" >&2; exit 2; }
tag=$1
cd "$(git rev-parse --show-toplevel)"
git diff --quiet HEAD && [ -z "$(git ls-files --others --exclude-standard)" ] ||
  { echo "commit or set aside your changes first" >&2; exit 2; }
git rev-parse -q --verify "refs/tags/$tag" >/dev/null || git fetch -q upstream "refs/tags/$tag:refs/tags/$tag"

log=$(git rev-parse --git-dir)/immich2-upstream-merge.log
git -c merge.directoryRenames=true -c merge.renameLimit=0 merge --no-ff --no-commit "$tag" >"$log" 2>&1 || true
if ! git rev-parse -q --verify MERGE_HEAD >/dev/null; then
  grep -q "Already up to date" "$log" && { echo "$tag: already merged"; exit 0; }
  cat "$log" >&2; echo "$tag: git did not start the merge" >&2; exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
by_hand=()
for old in $(git ls-files mobile native | sort -u); do
  case $old in
    mobile/*) new=android/${old#mobile/} ;;
    *) new=core/${old#native/} ;;
  esac
  if ! git cat-file -e "HEAD:$new" 2>/dev/null; then
    # Not in our tree under its new path (we removed or renamed it): decide by hand.
    by_hand+=("$old (no $new on our side)")
    continue
  fi
  git show "HEAD:$new" >"$work/ours"
  if git cat-file -e ":1:$old" 2>/dev/null; then git show ":1:$old" >"$work/base"; else : >"$work/base"; fi
  if git cat-file -e ":3:$old" 2>/dev/null; then
    git show ":3:$old" >"$work/theirs"
  elif git cat-file -e ":0:$old" 2>/dev/null; then
    git show ":0:$old" >"$work/theirs"
  else
    # Upstream deleted it: follow it if we never changed the file, else keep ours and say so.
    git rm -q --cached -- "$old"; rm -f -- "$old"
    if cmp -s "$work/ours" "$work/base"; then
      git rm -q -- "$new"
    else
      by_hand+=("$new (upstream deleted $old; ours, changed, kept)")
    fi
    continue
  fi
  git rm -q --cached -- "$old"; rm -f -- "$old"
  if git merge-file -q -L ours -L base -L "$tag" "$work/ours" "$work/base" "$work/theirs"; then
    cp "$work/ours" "$new"; git add -- "$new"
  else
    cp "$work/ours" "$new"
    by_hand+=("$new (conflict markers from $old)")
  fi
done
find mobile native -type d -empty -delete 2>/dev/null || true

unmerged=$(git diff --name-only --diff-filter=U)
echo "$tag merged, not committed (git's messages: $log)."
[ -z "$(git ls-files mobile native)" ] || echo "still under mobile/ or native/: $(git ls-files mobile native | sort -u | tr '\n' ' ')"
if [ -n "$unmerged" ] || [ ${#by_hand[@]} -gt 0 ]; then
  echo "resolve by hand:"
  [ -z "$unmerged" ] || printf '  %s\n' $unmerged
  [ ${#by_hand[@]} = 0 ] || printf '  %s\n' "${by_hand[@]}"
  exit 1
fi
echo "no conflicts"
