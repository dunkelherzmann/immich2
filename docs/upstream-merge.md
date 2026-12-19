# Merging a later upstream release

Immich² follows our repo layout, not upstream's. Upstream keeps the Flutter app in `mobile/` and the Rust library
in `native/`. Here the app is in `android/` (its Gradle project in `android/android/`) and the library in `core/`.
Everything else (`server/`, `web/`, `open-api/`, `i18n/` and the rest) is where upstream has it.

The move was made as pure renames in one commit, so git can tell `android/` and `core/` are upstream's folders under
new names. When an upstream release is merged, git carries its changes to `mobile/` and `native/` over:

- a file upstream changed gets the change in its `android/` or `core/` copy;
- a file upstream added under `mobile/` or `native/` is put in `android/` or `core/` (git's directory rename
  detection);
- a file upstream deleted is deleted here too, unless we changed it.

## How to merge a release

On a branch of its own, with nothing uncommitted:

```bash
scripts/immich2-upstream-merge.sh v4.0.1
```

The script fetches the tag from `upstream` if it isn't here yet and merges it with directory renames turned on and no
rename limit. It leaves the merge uncommitted.

Our history starts at a cut made on 2026-12-18 and shares no commit with upstream, so git can't find a merge base by
itself. The commit that last merged upstream carries an `Upstream-Tag: v4.0.0` trailer. For its own run, the script
grafts that tag onto that commit as an extra parent, and makes it a parent of the new tag too, under a replace-ref base
that no other git command reads. Each run keeps its grafts under its own process ID and drops only those, so two runs in two worktrees don't remove each other's. The old tag is then the merge base, so the result is the new tag plus our edits since
the old one. Without the second graft git picks an older common ancestor (v4 branched off before v3.4.x) and keeps
upstream files that v3.4.3 had and v4.0.0 dropped. The grafts go at the end, and so does the merge state: commit the result with one parent
and the trailer `Upstream-Tag: <the tag merged>`, so upstream's older history stays out. Without a trailer, say which
commit holds which tag once: `--from 1d90822ff=v3.4.3` (that commit has v3.4.3's tree). Now and then git loses track of a file that both sides changed and
leaves upstream's version at the old `mobile/` or `native/` path. That happens most when the merge base is far back.
The script merges each such file three ways into its `android/` or `core/` copy and drops the old path. If upstream
deleted a file we never changed, the script deletes it too.

At the end the script lists what is left to resolve by hand: git's own conflicts, files with conflict markers from
that three-way merge, and files upstream deleted that we had changed. Nothing is left under `mobile/` or `native/`.
Then:

1. Resolve what it lists, then run `scripts/immich2-upstream-merge.sh --check OLD_TAG NEW_TAG`. It lists every
   upstream file we had edited whose resolved copy is byte for byte the new tag's (our edit was lost: put it back
   unless upstream's change makes it moot), and every file we never edited whose copy isn't the new tag's (the merge
   missed an upstream change, deletion or addition: take upstream's copy). It also names, without failing, each file
   we had edited that the new tag deleted and the merge kept: keep it only if we still need it. The upstream files we edit on purpose are listed in `docs/design/two-way-sync.md`. Keep
   the CRLF endings of upstream files that have them.
2. If upstream changed a path that our scripts or docs name, update it. For example, a new folder under `mobile/`
   that `scripts/` builds from.
3. `git commit` with the `Upstream-Tag:` trailer, then run `scripts/check.sh`, the device test and the release build, as for any change. Land it with
   `land.sh`.

With a merge base in reach (before the cut, or with the graft in place), the same by hand:

```bash
git -c merge.directoryRenames=true -c merge.renameLimit=0 merge --no-commit v3.4.4
git ls-files mobile native   # must print nothing before you commit
```

## How this was proved

Upstream v3.4.3 was merged into Immich² in commit `051f076` (`chore: move onto upstream Immich v3.4.3`). That merge
was replayed on a scratch branch. The branch started from its first parent (`073b458`) and the move was made there
first. `scripts/immich2-upstream-merge.sh v3.4.3` reported no conflicts. The result matched `051f076` file for file:
`git diff -M 051f076 <result>` showed only the 1,439 renames, each 100% similar, with no line changed. Upstream's
v3.4.3 edits (the version in `pubspec.yaml`, the Fastfile and the iOS `Info.plist`) arrived in `android/`.

v3.4.3 added no files under `mobile/`, so the script was also tried on `v4.0.0-rc.3` without committing. Its 28 new
files under `mobile/` (passkey screens, drift schemas v36 and v37 and more) landed in `android/`, its 33 under
`native/` in `core/`. The script merged the four files git left at their old paths into `android/`; one came out with
conflict markers to resolve by hand. Two Rust files that upstream deleted and we never changed went too. <!-- humanize: ok -->
Nothing stayed under `mobile/` or `native/`. Most of that trial's conflicts were in `server/` and `web/`. They come
from upstream's own history: v4 branched off before v3.4.x, so they have nothing to do with the move.

v4.0.0 was merged across the cut with `--from 1d90822ff=v3.4.3`. A first try grafted only our side, so git merged
against an older ancestor: `--check v3.4.3 v4.0.0` later found 25 upstream changes and 4 deletions it had dropped,
v4's removal of the native passkey code among them. Redone with v3.4.3 as the merge base, 16 files were left to resolve:
7 we never changed took upstream's side and 9 kept our edits (paths under `android/` and `core/`, the Immich² hooks,
the README). `--check` then flagged one file, the comment in `core/crates/native_core_ffi/rust-toolchain.toml`, where
upstream's new wording is right (v4 moved Rust to the root `mise.toml`). The branch carries the first try's commit
`ca3f0e5bd` and the correction after it.

`scripts/immich2-upstream-merge-test.sh` runs the script on a throwaway repo: a run leaves another run's grafts alone,
and `--check` names a kept edit of a file upstream deleted.
