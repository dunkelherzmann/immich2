#!/usr/bin/env bash
# Merges an upstream Immich release into the current branch with Immich²'s layout in place: upstream's mobile/ is our
# android/, its native/ our core/ (docs/upstream-merge.md).
#   scripts/immich2-upstream-merge.sh v3.4.4    fetch the tag from upstream if needed, merge it, leave it uncommitted
#   scripts/immich2-upstream-merge.sh --from COMMIT=TAG v4.0.0   say which of our commits already holds upstream TAG
#   scripts/immich2-upstream-merge.sh --check OLD NEW   after resolving, before committing: list upstream files we had
#     edited (HEAD differs from tag OLD) that now read exactly as tag NEW (our edit lost), and files we never edited
#     whose resolved copy isn't tag NEW's (an upstream change, deletion or addition dropped); it also names files we
#     edited that tag NEW deleted and the merge kept, without failing
# Our history starts at a cut (2026-12-18) and shares no commits with upstream. The commit that last merged upstream
# carries an "Upstream-Tag: TAG" trailer; the script grafts TAG onto it as an extra parent, under a replace-ref base only
# this script reads, so git finds the real merge base. The graft is dropped at the end, and so is the merge state: the
# commit gets one parent and no upstream history. Give it the trailer "Upstream-Tag: <the tag merged>".
# Git follows the two moves itself: changes and new files under mobile/ and native/ land in android/ and core/. A file
# that both sides changed can still be left at its old path (git loses the rename when the merge base is far back);
# this script merges each of those three ways into its android/ or core/ counterpart and drops the old path. It ends
# by listing what is left to resolve by hand. It never commits: check, resolve, then `git commit`.
set -euo pipefail
if [ "${1:-}" = --check ] && [ $# = 3 ]; then
  cd "$(git rev-parse --show-toplevel)"
  # One listing per tree: blob and path; the tags' mobile/ and native/ read as our android/ and core/.
  list() { git ls-tree -r "$1" | awk -F'\t' '{split($1,m," "); p=$2; sub(/^mobile\//,"android/",p); sub(/^native\//,"core/",p); print m[3] "\t" p}'; }
  awk -F'\t' -v new="$3" '
    FILENAME==ARGV[1] {old[$2]=$1; next}
    FILENAME==ARGV[2] {nw[$2]=$1; next}
    FILENAME==ARGV[3] {ours[$2]=$1; next}
    { split($1,m," "); idx[$2]=m[2] }
    function say(s) { print s; bad=1 }
    END {
      for (p in ours) {
        if (!(p in old)) continue                 # our own file, or one upstream added after the old tag
        if (ours[p] != old[p]) {                  # an upstream file we had edited
          if ((p in nw) && ours[p] != nw[p] && idx[p] == nw[p]) say("our edit lost: " p " (reads as upstream'"'"'s " new ")")
          if (!(p in nw) && (p in idx)) print "kept our edit of a file upstream deleted: " p " (" new " has no such file: keep it only if we still need it)"
        } else if (!(p in nw)) {                  # unchanged by us, and upstream deleted it
          if (p in idx) say("upstream deletion dropped: " p " (" new " has no such file)")
        } else if (idx[p] != nw[p]) {             # unchanged by us: it must read as the new tag
          say("upstream change dropped: " p " (differs from " new "; we never edited it)")
        }
      }
      for (p in nw) if (!(p in old) && !(p in idx)) say("upstream addition dropped: " p)
      if (!bad) print "no edit of ours lost, no upstream change dropped"
      exit bad }' \
    <(list "$2") <(list "$3") <(git ls-tree -r HEAD | awk -F'\t' '{split($1,m," "); print m[3] "\t" $2}') <(git ls-files -s)
  exit $?
fi
from=
if [ "${1:-}" = --from ]; then from=${2:-}; shift 2 || true; fi
[ $# = 1 ] || { echo "usage: $0 [--from COMMIT=TAG] TAG" >&2; exit 2; }
tag=$1
cd "$(git rev-parse --show-toplevel)"
git diff --quiet HEAD && [ -z "$(git ls-files --others --exclude-standard)" ] ||
  { echo "commit or set aside your changes first" >&2; exit 2; }
fetch_tag() { git rev-parse -q --verify "refs/tags/$1" >/dev/null || git fetch -q upstream "refs/tags/$1:refs/tags/$1"; }
fetch_tag "$tag"

# Graft the last upstream tag merged onto the commit that merged it, seen only through this replace-ref base.
# Refs are shared by every worktree: each run keeps its grafts under its own PID and drops only those.
export GIT_REPLACE_REF_BASE=refs/immich2-upstream-graft/$$/
graft_refs() { git for-each-ref --format='%(refname)' "$GIT_REPLACE_REF_BASE" | while read -r r; do git update-ref -d "$r"; done; }
graft_refs
grafted=
if ! git merge-base HEAD "$tag" >/dev/null; then
  if [ -z "$from" ]; then
    # The newest commit whose trailer block (not just its text) names an Upstream-Tag.
    from=$(git log --format='%H=%(trailers:key=Upstream-Tag,valueonly,separator=%x2C)' HEAD | grep -m1 '=.' || true)
    [ -n "$from" ] || { echo "no Upstream-Tag trailer in our history: pass --from COMMIT=TAG" >&2; exit 2; }
  fi
  commit=$(git rev-parse --verify "${from%%=*}^{commit}"); base=${from#*=}
  fetch_tag "$base"
  base_c=$(git rev-parse --verify "$base^{commit}"); tag_c=$(git rev-parse --verify "$tag^{commit}")
  git replace --graft "$commit" $(git log -1 --format=%P "$commit") "$base_c"
  # Make the old tag a parent of the new one too, so it is the merge base: the result is the new tag plus our edits
  # since the old one. Without it git picks an older common ancestor (v4 branched before v3.4.x) and keeps upstream
  # files that v3.4.3 had and v4.0.0 dropped.
  if [ "$base_c" != "$tag_c" ] && ! git merge-base --is-ancestor "$base_c" "$tag_c"; then
    git replace --graft "$tag_c" $(git log -1 --format=%P "$tag_c") "$base_c"
  fi
  grafted=$commit
  trap graft_refs EXIT
  git merge-base HEAD "$tag" >/dev/null || { echo "still no merge base with $tag after grafting $base" >&2; exit 1; }
  echo "merging against $base (grafted onto ${commit:0:9} and $tag, for this run only)"
fi

log=$(git rev-parse --git-dir)/immich2-upstream-merge.log
git -c merge.directoryRenames=true -c merge.renameLimit=0 merge --no-ff --no-commit "$tag" >"$log" 2>&1 || true
if ! git rev-parse -q --verify MERGE_HEAD >/dev/null; then
  grep -q "Already up to date" "$log" && { echo "$tag: already merged"; exit 0; }
  cat "$log" >&2; echo "$tag: git did not start the merge" >&2; exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"; graft_refs' EXIT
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
if [ -n "$grafted" ]; then
  # Keep the index and files, forget MERGE_HEAD: the commit gets one parent, so no upstream history comes in.
  git merge --quit
  echo "resolve, run --check OLD_TAG $tag, then commit with one parent and the trailer: Upstream-Tag: $tag"
fi
echo "$tag merged, not committed (git's messages: $log)."
[ -z "$(git ls-files mobile native)" ] || echo "still under mobile/ or native/: $(git ls-files mobile native | sort -u | tr '\n' ' ')"
if [ -n "$unmerged" ] || [ ${#by_hand[@]} -gt 0 ]; then
  echo "resolve by hand:"
  [ -z "$unmerged" ] || printf '  %s\n' $unmerged
  [ ${#by_hand[@]} = 0 ] || printf '  %s\n' "${by_hand[@]}"
  exit 1
fi
echo "no conflicts"
