#!/usr/bin/env python3
"""Drives Immich²'s self-update on the test emulator (scripts/immich2-update-test.sh runs it; SPECIFICATION.md,
"Updating itself"). Uses the parity tour's adb helpers (immich2_parity.py) and its test account from the environment.

    immich2_update_flow.py refused OUTDIR   log in; the check at start offers the mock's release; Update downloads
                                            an APK signed with another key and refuses it; the app stays as it was
    immich2_update_flow.py update OUTDIR    Settings ▸ Check for updates offers the release; Update downloads,
                                            checks and hands it to Android, which asks to allow installs from
                                            Immich² and then to update it
    immich2_update_flow.py spanish OUTDIR   the Settings row, the offer and the refusal again, in Spanish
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
NEW = os.environ["IMMICH2_TEST_VERSION"] + "-immich2.1"  # the mock's release, set by immich2-update-test.sh
NEW_RE = re.escape(NEW)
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
    # The check at start (a release build checks once a day, and this one never has) can cover the Photos tab.
    offer = rf"Immich² {NEW_RE} is available"
    p.login(out, signed_in=rf"Photos\nTab 1 of 4|{offer}")
    need(offer, "the offer at start", timeout=40)
    p.settle(2)
    p.shoot(out, "update-1-offer")
    p.tap("Update")
    need(r"The update couldn.t be checked", "the refusal", timeout=120)
    p.settle(1)
    p.shoot(out, "update-2-refused")
    if not p.find(r".*isn.t signed with Immich².s key.*", timeout=3):
        p.dump()
        raise SystemExit("update test: the refusal doesn't name the signing key")
    p.tap("OK")
    after = version()
    if after != before:
        raise SystemExit(f"update test: the refused update changed the app ({before} → {after})")
    print(f"refused: an APK signed with another key was refused; still {after}", flush=True)


def allow_installs():
    """Android's Install unknown apps page: turns on Allow from this source, then goes back if Android doesn't."""
    need(r"Allow from this source", "Android's Allow from this source switch", timeout=10)
    for _ in range(3):
        switches = [n for _, _, n in p.nodes() if n.get("class", "").endswith("Switch")]
        if switches and switches[0].get("checked") == "true":
            break
        row = [c for label, c, n in p.nodes() if n.get("clickable") == "true" and n.get("class", "").endswith("View")
               and abs(c[1] - p.find(r"Allow from this source", timeout=3)[1]) < 40]
        p.tap_at(*(row[0] if row else p.find(r"Allow from this source", timeout=3)))
        p.settle(2)
        if not p.find(r"Install unknown apps", timeout=1):
            return  # Android went back to its installer by itself
    else:
        p.dump()
        raise SystemExit("update test: Allow from this source didn't turn on")
    p.back()


def update(out):
    before = version()
    settings_row()
    p.shoot(out, "update-3-settings")
    p.tap(r"Check for updates\n.*")
    need(r"Checking GitHub for a newer version…", "the checking dialog", timeout=5)
    p.shoot(out, "update-0-checking")
    need(rf"Immich² {NEW_RE} is available", "the offer from Settings")
    p.settle(2)  # a tap while the dialog is still opening is lost
    p.tap("Update")
    # The moving progress bar keeps uiautomator from reading the screen, so the picture is taken by time.
    time.sleep(4)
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
            allow_installs()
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
    if after != NEW:
        raise SystemExit(f"update test: the app is still {after} (was {before})")
    print(f"update: {before} → {after} through Android's installer", flush=True)


def spanish(out):
    """The Settings row, the offer and the refusal in Spanish (Android's per-app language), then back to English."""
    p.sh(f"cmd locale set-app-locales {PKG} --locales es-ES")
    try:
        p.sh(f"am force-stop {PKG}")
        p.launch()
        need(r"Fotos\n.*", "the Photos tab in Spanish", timeout=40)
        p.settle(3)
        p.tap(r"Sesión iniciada como.*")
        p.tap("Ajustes")
        for _ in range(3):
            if p.find(r"Buscar actualizaciones\n.*", timeout=3):
                break
            p.swipe_up()
        need(r"Buscar actualizaciones\nImmich² .*", "the Spanish Check for updates row")
        p.shoot(out, "update-es-1-settings")
        p.tap(r"Buscar actualizaciones\n.*")
        need(r"Buscando una versión más reciente en GitHub…", "the Spanish checking dialog", timeout=5)
        p.shoot(out, "update-es-0-checking")
        need(rf"Immich² {NEW_RE} está disponible", "the Spanish offer")
        p.settle(1)
        p.shoot(out, "update-es-2-offer")
        p.tap("Actualizar")
        need(r"No se pudo comprobar la actualización", "the Spanish refusal", timeout=120)
        p.settle(1)
        p.shoot(out, "update-es-3-refused")
        p.tap("Aceptar")
    finally:
        p.sh(f"cmd locale set-app-locales {PKG} --locales en-US")
    print("spanish: the row, the offer and the refusal in Spanish", flush=True)


def newest(out):
    p.home()  # still signed in: Photos opens without the login form
    settings_row()
    if not p.find(rf"Check for updates\nImmich² {NEW_RE}", timeout=5):
        raise SystemExit("update test: Settings doesn't show the new version")
    p.tap(r"Check for updates\n.*")
    need(rf"Immich² {NEW_RE} is the newest version", "the up-to-date answer")
    p.settle(1)
    p.shoot(out, "update-7-newest")
    p.tap("OK")
    print("newest: signed in after the update, and the check says it's the newest", flush=True)


if __name__ == "__main__":
    steps = {"refused": refused, "spanish": spanish, "update": update, "newest": newest}
    if len(sys.argv) != 3 or sys.argv[1] not in steps:
        raise SystemExit(__doc__)
    os.makedirs(sys.argv[2], exist_ok=True)
    steps[sys.argv[1]](sys.argv[2])
