#!/usr/bin/env bash
# Checks that stopping scripts/emulator.sh by killing it (as stopping a task does: SIGKILL to its whole process group)
# keeps what the phone wrote just before. A killed emulator used to lose its last seconds of writes, so the app's
# database could miss a sync step the server had already been told about (bugs.md, the deleted photo still listed).
#   scripts/emulator-stop-test.sh                         on the Mac's emulator
#   scripts/linux.sh scripts/emulator-stop-test.sh        on the Linux worker's
#   EMULATOR_SH=/path/to/old/emulator.sh scripts/emulator-stop-test.sh   the same against another copy (it should fail)
# Writes and removes one file, /data/local/tmp/immich2-stop-test, on the test AVD; nothing else.
set -euo pipefail
. "$(dirname "$0")/env.sh"
[ "${IMMICH2_PHASE:-}" != build ] || exit 0   # nothing to build (scripts/linux.sh's first phase)
emu=${EMULATOR_SH:-$IMMICH2_ROOT/scripts/emulator.sh}
serial=emulator-5584 file=/data/local/tmp/immich2-stop-test mark="stop-test-$$-$RANDOM"
log=$(mktemp)
trap 'rm -f "$log"' EXIT
listed() { adb devices | awk -v s="$serial" '$1 == s { found = 1 } END { exit !found }'; }

# 1. A run that writes the mark, then waits to be stopped; started as the leader of a process group of its own.
python3 -c 'import os, sys; os.setpgid(0, 0); os.execvp(sys.argv[1], sys.argv[1:])' \
  "$emu" -- sh -c "adb shell 'echo $mark > $file' && echo WRITTEN && sleep 900" >"$log" 2>&1 &
run=$!
for _ in $(seq 1 1800); do grep -q WRITTEN "$log" && break; kill -0 $run 2>/dev/null || break; sleep 1; done
grep -q WRITTEN "$log" || { cat "$log" >&2; echo "stop test: the mark was never written" >&2; exit 1; }
sleep 1

# 2. Killed outright, the whole group at once.
kill -KILL -- -$run
for _ in $(seq 1 60); do listed || break; sleep 1; done
if listed; then echo "stop test: the emulator still runs 60 s after its run was killed" >&2; exit 1; fi

# 3. Booted again: the mark must be there.
got=$("$emu" -- sh -c "echo FOUND:\$(adb shell cat $file 2>/dev/null); adb shell rm -f $file" | sed -n 's/^FOUND://p' | tr -d '\r')
if [ "$got" = "$mark" ]; then
  echo "stop test: PASS (what the phone wrote before the kill is still there)"
else
  echo "stop test: FAIL (wrote '$mark' before the kill, found '${got:-nothing}' after)" >&2
  exit 1
fi
