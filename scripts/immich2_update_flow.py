#!/usr/bin/env python3
"""Drives Immich²'s self-update on the test emulator (scripts/immich2-update-test.sh runs it; SPECIFICATION.md,
"Updating itself"). Uses the parity tour's adb helpers (immich2_parity.py) and its test account from the environment.

    immich2_update_flow.py refused OUTDIR   log in; the check at start offers the mock's release; Update downloads
                                            an APK signed with another key and refuses it; the app stays as it was
    immich2_update_flow.py update OUTDIR    Settings ▸ Check for updates offers the release; Update downloads,
                                            checks and hands it to Android, which asks to allow installs from
                                            Immich² and then to update it
    immich2_update_flow.py newest OUTDIR    after the update: still signed in; Check for updates says it's the newest
Pictures of each screen, light and dark, go to OUTDIR.
"""
import os
import re
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import immich2_parity as p  # noqa: E402

PKG = "com.dnklhrzmnn.immich2"
p.PKG = PKG


def version():
    out = p.sh(f"dumpsys package {PKG}")
    m = re.search(r"versionName=(\S+)", out)
    return m.group(1) if m else None


def need(pattern, what, timeout=30):
    if not p.find(pattern, timeout=timeout):
        p.dump()
        raise SystemExit(f"update test: {what} didn't appear ({pattern})")


def settings_row():
    p.home()
    p.tap(r"Logged in as.*")
    p.tap("Settings")
    for _ in range(3):
        if p.find(r"Check for updates\n.*", timeout=3):
            break
        p.swipe_up()
    need(r"Check for updates\nImmich² .*", "the Check for updates row")


def refused(out):
    p.sh(f"pm clear {PKG}")
    for perm in ("READ_MEDIA_IMAGES", "READ_MEDIA_VIDEO", "ACCESS_MEDIA_LOCATION", "POST_NOTIFICATIONS"):
        p.sh(f"pm grant {PKG} android.permission.{perm}")
    p.sh("cmd uimode night no")
    before = version()
    p.login(out)
    # The check at start: a release build checks once a day, and this one never has.
    need(r"Immich² 3\.4\.3-immich2\.1 is available", "the offer at start", timeout=40)
    p.settle(2)
    p.shoot(out, "update-1-offer")
    p.tap("Update")
    need(r"The update couldn.t be checked", "the refusal", timeout=120)
    p.settle(1)
    p.shoot(out, "update-2-refused")
    if not p.find(r".*isn.t signed with Immich².s key.*", timeout=3):
        p.dump()
        raise SystemExit("update test: the refusal doesn't name the signing key")
    p.tap("Ok")
    after = version()
    if after != before:
        raise SystemExit(f"update test: the refused update changed the app ({before} → {after})")
    print(f"refused: an APK signed with another key was refused; still {after}", flush=True)


def update(out):
    before = version()
    settings_row()
    p.shoot(out, "update-3-settings")
    p.tap(r"Check for updates\n.*")
    need(r"Immich² 3\.4\.3-immich2\.1 is available", "the offer from Settings")
    p.tap("Update")
    if p.find(r"Downloading Immich² .*", timeout=10):
        p.shoot(out, "update-4-downloading")
    # Android's own prompts: first allowing installs from Immich² (once), then the update itself.
    end = time.time() + 180
    allowed = False
    while time.time() < end:
        labels = [label for label, _, _ in p.nodes()]
        text = "\n".join(labels)
        if not allowed and re.search(r"isn.t allowed to install unknown apps|not allowed to install unknown apps", text):
            p.shoot(out, "update-5-android-allow")
            p.tap("Settings")
            p.tap(r"Allow from this source", timeout=10)
            p.back()
            allowed = True
            continue
        if re.search(r"Do you want to update this app\?|update this app", text, re.I):
            p.shoot(out, "update-6-android-update")
            p.tap(r"Update", cls="Button")
            break
        time.sleep(1)
    else:
        p.dump()
        raise SystemExit("update test: Android's install prompt didn't appear")
    for _ in range(60):
        after = version()
        if after != before:
            break
        time.sleep(2)
    if after != "3.4.3-immich2.1":
        raise SystemExit(f"update test: the app is still {after} (was {before})")
    print(f"update: {before} → {after} through Android's installer", flush=True)


def newest(out):
    p.home()  # still signed in: Photos opens without the login form
    settings_row()
    if not p.find(r"Check for updates\nImmich² 3\.4\.3-immich2\.1", timeout=5):
        raise SystemExit("update test: Settings doesn't show the new version")
    p.tap(r"Check for updates\n.*")
    need(r"Immich² 3\.4\.3-immich2\.1 is the newest version", "the up-to-date answer")
    p.settle(1)
    p.shoot(out, "update-7-newest")
    p.tap("Ok")
    print("newest: signed in after the update, and the check says it's the newest", flush=True)


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("refused", "update", "newest"):
        raise SystemExit(__doc__)
    os.makedirs(sys.argv[2], exist_ok=True)
    {"refused": refused, "update": update, "newest": newest}[sys.argv[1]](sys.argv[2])
