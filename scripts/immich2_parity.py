#!/usr/bin/env python3
"""Drives one app (Immich² or the official Immich app) through the same tour of upstream's screens and takes each
screen in light and dark, so the two can be compared picture by picture (docs/design/parity.md).

    immich2_parity.py tour PACKAGE OUTDIR      log in to the test server and take every screen of the tour
    immich2_parity.py dump                     print the screen's elements (for writing tour steps)
    immich2_parity.py compare DIR_A DIR_B OUT  pair the pictures, mark where they differ, write OUT/report.md

Runs where adb reaches the test emulator (ANDROID_SERIAL), with the test account from the environment
(IMMICH2_TEST_URL, IMMICH2_TEST_EMAIL, IMMICH2_TEST_PASSWORD). Standard library only; compare needs PIL.
"""
import os
import re
import subprocess
import sys
import time
from xml.etree import ElementTree


def adb(*args, check=True):
    r = subprocess.run(["adb", *args], capture_output=True)
    if check and r.returncode:
        raise SystemExit(f"adb {' '.join(args)}: {r.stderr.decode(errors='replace').strip()}")
    return r.stdout


def sh(cmd):
    return adb("shell", cmd).decode(errors="replace")


def nodes():
    """The screen's elements: (label, bounds centre, node), label = text or content-desc."""
    for _ in range(3):
        out = sh("uiautomator dump /sdcard/u.xml >/dev/null 2>&1; cat /sdcard/u.xml")
        if "<hierarchy" in out:
            break
        time.sleep(1)
    else:
        return []
    root = ElementTree.fromstring(out[out.index("<?xml") if "<?xml" in out else out.index("<hierarchy"):])
    found = []
    for n in root.iter("node"):
        label = (n.get("text") or "") or (n.get("content-desc") or "")
        x1, y1, x2, y2 = map(int, re.findall(r"\d+", n.get("bounds", "[0,0][0,0]")))
        found.append((label, ((x1 + x2) // 2, (y1 + y2) // 2), n))
    return found


def find(pattern, timeout=15, cls=None):
    """The first element whose label matches PATTERN (a regex, whole label, case-insensitive)."""
    rx = re.compile(pattern, re.I | re.S)
    end = time.time() + timeout
    while True:
        for label, centre, n in nodes():
            if (cls is None or n.get("class", "").endswith(cls)) and label and rx.fullmatch(label.strip()):
                return centre
        if time.time() > end:
            return None
        time.sleep(1)


def tap(pattern, timeout=15, cls=None, required=True):
    centre = find(pattern, timeout, cls)
    if centre is None:
        if required:
            raise StepMissing(pattern)
        return False
    sh(f"input tap {centre[0]} {centre[1]}")
    time.sleep(1.5)
    return True


def tap_at(x, y):
    sh(f"input tap {x} {y}")
    time.sleep(1.5)


def type_into(index, text):
    """Types TEXT into the INDEX-th text field on the screen."""
    fields = [c for _, c, n in nodes() if n.get("class", "").endswith("EditText")]
    if len(fields) <= index:
        raise StepMissing(f"text field {index}")
    x, y = fields[index]
    sh(f"input tap {x} {y}")
    time.sleep(0.5)
    adb("shell", "input", "text", text.replace(" ", "%s"))
    time.sleep(0.5)


def back():
    sh("input keyevent KEYCODE_BACK")
    time.sleep(1.5)


def swipe_up():
    sh("input swipe 540 1800 540 600 300")
    time.sleep(1.5)


class StepMissing(Exception):
    pass


def settle(seconds=2.5):
    time.sleep(seconds)


def shoot(out, name):
    """The screen in light, then dark (the app follows the system), then back to light."""
    for mode, night in (("light", "no"), ("dark", "yes")):
        sh(f"cmd uimode night {night}")
        settle(2.5)
        png = adb("exec-out", "screencap", "-p")
        with open(os.path.join(out, f"{name}-{mode}.png"), "wb") as fh:
            fh.write(png)
    sh("cmd uimode night no")
    settle(1.5)


def screen_lines():
    lines = []
    for label, centre, n in nodes():
        cls = n.get("class", "").split(".")[-1]
        if label or cls in ("EditText", "Button", "ImageView") or n.get("clickable") == "true":
            lines.append(f"{cls} {label[:80]!r} {centre} {'clickable' if n.get('clickable') == 'true' else ''}")
    return lines


def keep_missing(out, name):
    """Where a step stopped: the screen's elements and its picture, under OUT/missing/ (for fixing the step)."""
    d = os.path.join(out, "missing")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, f"{name}.txt"), "w") as fh:
        fh.write("\n".join(screen_lines()) + "\n")
    with open(os.path.join(d, f"{name}.png"), "wb") as fh:
        fh.write(adb("exec-out", "screencap", "-p"))


def dump():
    print("\n".join(screen_lines()))


PKG = None


def home():
    """The app from a cold start, on its Photos tab."""
    sh(f"am force-stop {PKG}")
    time.sleep(1)
    sh(f"monkey -p {PKG} -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1")
    if not find(r"Photos\nTab 1 of 4", timeout=40):
        raise StepMissing("Photos tab after launch")
    settle(3)


def first_photo():
    """Opens the newest picture in the timeline (the timeline's first clickable tile below the first date)."""
    tiles = [c for label, c, n in nodes()
             if n.get("clickable") == "true" and not label and n.get("class", "").endswith("View") and c[1] > 600]
    if not tiles:
        raise StepMissing("a timeline tile")
    tap_at(135, tiles[0][1])   # a day's row is one element; its first picture is at the left
    if not find("Edit", timeout=10):
        raise StepMissing("the viewer")
    settle(2)


def viewer_menu(item):
    tap_at(1017, 211)   # the viewer's ⋮ (no label)
    tap(re.escape(item))


def album_menu():
    home()
    tap(r"Albums\nTab 3 of 4")
    tap(r"Trip\n.*")
    settle(3)
    tap_at(1017, 206)   # the album's ⋮ (no label)


def section(name):
    def go():
        home()
        tap(r"Logged in as.*")
        tap("Settings")
        if not tap(re.escape(name) + r"\n.*", timeout=4, required=False):
            swipe_up()
            tap(re.escape(name) + r"\n.*")
        settle()
    return go


def library(name):
    def go():
        home()
        tap(r"Library\nTab 4 of 4")
        tap(re.escape(name))
        settle(4)
    return go


# (name, how to reach it from anywhere). Each step starts from a cold start, so one missing step can't derail the rest.
TOUR = [
    ("03-timeline", lambda: home()),
    ("04-account", lambda: (home(), tap(r"Logged in as.*"))),
    ("05-backup", lambda: (home(), tap("Backup"), settle(3))),
    ("06-viewer", lambda: (home(), first_photo())),
    ("07-viewer-details", lambda: (home(), first_photo(), sh("input swipe 540 1600 540 600 400"), settle(3))),
    ("08-viewer-menu", lambda: (home(), first_photo(), tap_at(1017, 211))),   # the viewer's ⋮ (no label)
    ("09-editor", lambda: (home(), first_photo(), tap("Edit"), settle(3))),
    ("10-search", lambda: (home(), tap(r"Search\nTab 2 of 4"))),
    ("11-search-people", lambda: (home(), tap(r"Search\nTab 2 of 4"), tap("People"))),
    ("12-search-location", lambda: (home(), tap(r"Search\nTab 2 of 4"), tap("Location"))),
    ("13-search-camera", lambda: (home(), tap(r"Search\nTab 2 of 4"), tap("Camera"))),
    ("14-search-date", lambda: (home(), tap(r"Search\nTab 2 of 4"), tap("Date"))),
    ("15-search-menu", lambda: (home(), tap(r"Search\nTab 2 of 4"), tap("Show text search menu"))),
    ("16-search-results", lambda: (home(), tap(r"Search\nTab 2 of 4"), tap("Recently added"), settle(3))),
    ("17-albums", lambda: (home(), tap(r"Albums\nTab 3 of 4"))),
    ("18-album", lambda: (home(), tap(r"Albums\nTab 3 of 4"), tap(r"Trip\n.*"), settle(3))),
    ("19-album-options", lambda: (home(), tap(r"Albums\nTab 3 of 4"), tap(r"Trip\n.*"), settle(3),
                                  tap_at(1017, 206))),   # the album's ⋮ (no label)
    ("20-library", lambda: (home(), tap(r"Library\nTab 4 of 4"))),
    ("21-favorites", library("Favorites")),
    ("22-archived", library("Archived")),
    ("23-shared-links", library("Shared links")),
    ("24-trash", library("Trash")),
    ("25-people", library("People")),
    ("26-places", library("Places")),
    ("27-on-this-device", library("On this device")),
    ("28-memories", library("Memories")),
    ("29-folders", library("Folders")),
    ("30-locked-folder", library("Locked Folder")),
    ("31-partners", lambda: (home(), tap(r"Library\nTab 4 of 4"), swipe_up(), tap("Partners"))),
    ("32-settings", lambda: (home(), tap(r"Logged in as.*"), tap("Settings"))),
    ("33-settings-advanced", section("Advanced")),
    ("34-settings-asset-viewer", section("Asset Viewer")),
    ("35-settings-backup", section("Backup")),
    ("36-settings-free-up-space", section("Free Up Space")),
    ("37-settings-language", section("Language")),
    ("38-settings-networking", section("Networking")),
    ("39-settings-notifications", section("Notifications")),
    ("40-settings-preferences", section("Preferences")),
    ("41-settings-photo-grid", section("Photo Grid")),
    ("42-settings-sync-status", section("Sync Status")),
    ("43-settings-whats-new", section("What's new")),
    ("44-logs", lambda: (home(), tap(r"Logged in as.*"), tap("Logs"), settle(3))),
    ("45-licenses", lambda: (home(), tap(r"Logged in as.*"), tap("Licenses"), settle(3))),
    ("46-free-up-space", lambda: (home(), tap(r"Logged in as.*"), tap("Free Up Space"), settle(3))),
    # Part 2: the study's screens the first tour didn't reach (docs/design/parity.md).
    ("47-settings-bottom", lambda: (home(), tap(r"Logged in as.*"), tap("Settings"), swipe_up())),
    ("48-search-videos", lambda: (home(), tap(r"Search\nTab 2 of 4"), tap("Videos"), settle(3))),
    ("49-search-recently-taken", lambda: (home(), tap(r"Search\nTab 2 of 4"), tap("Recently taken"), settle(3))),
    ("50-map", lambda: (home(), tap(r"Library\nTab 4 of 4"), tap("Places"), settle(3),
                        tap_at(540, 560), settle(5))),   # the map header (no label)
    ("51-location", lambda: (home(), first_photo(), viewer_menu("Info"), tap(r"(Location|Add a location)(\n.*)?"))),
    ("52-location-picker", lambda: (home(), first_photo(), viewer_menu("Info"),
                                    tap(r"(Location|Add a location)(\n.*)?"), tap("Choose on map"), settle(5))),
    ("53-slideshow", lambda: (home(), first_photo(), viewer_menu("Slideshow"), settle(1))),
    ("54-profile-picture-crop", lambda: (home(), first_photo(), viewer_menu("Set as profile picture"), settle(3))),
    ("55-create-album", lambda: (home(), tap(r"Albums\nTab 3 of 4"), tap_at(1017, 211))),   # the + (no label)
    ("56-album-add-photos", lambda: (album_menu(), tap("Add photos"), settle(3))),
    ("57-album-add-users", lambda: (album_menu(), tap("Add users"), settle(2))),
    ("58-album-shared-link", lambda: (album_menu(), tap("Create shared link"), settle(2))),
    ("59-trash-menu", lambda: (library("Trash")(), tap_at(1017, 211))),   # the trash's ⋮ (no label)
    ("60-backup-albums", lambda: (home(), tap("Backup"), settle(2), tap("Select"), settle(4))),
    ("61-backup-options", lambda: (home(), tap("Backup"), settle(2), tap("Backup Options"), settle(2))),
    ("62-upload-details", lambda: (home(), tap("Backup"), settle(2), swipe_up(), tap("View Details"), settle(2))),
    ("63-proxy-headers", lambda: (section("Advanced")(), tap(r"Custom proxy headers.*"), settle(2))),
    ("64-free-up-space-scan", lambda: (home(), tap(r"Logged in as.*"), tap("Free Up Space"), settle(2),
                                       tap(r"Custom date(\n.*)?"), tap("Continue"), settle(8))),
    ("65-log-detail", lambda: (home(), tap(r"Logged in as.*"), tap("Logs"), settle(3),
                               tap(r"(?s).*\nat \d\d:\d\d:\d\d.*"), settle(2))),
    ("66-local-album", lambda: (library("On this device")(), tap(r"(?s).*\n\d+ items?"), settle(3))),
    # Last: it turns Advanced → Troubleshooting on for the rest of this tour.
    ("67-troubleshoot", lambda: (section("Advanced")(), tap(r"Troubleshooting(\n.*)?"), home(), first_photo(),
                                 viewer_menu("Troubleshoot"), settle(3))),
]


def login(out):
    """From cleared data: the server step, then the login form, then signed in."""
    sh(f"monkey -p {PKG} -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1")
    if not find("Next", timeout=40):
        raise StepMissing("server URL step")
    settle(2)
    shoot(out, "01-server-url")
    type_into(0, os.environ["IMMICH2_TEST_URL"])
    back()
    tap("Next")
    if not find("Login", timeout=20):
        raise StepMissing("login form")
    settle(2)
    shoot(out, "02-login")
    type_into(0, os.environ["IMMICH2_TEST_EMAIL"])
    type_into(1, os.environ["IMMICH2_TEST_PASSWORD"])
    back()
    tap("Login")
    if not find(r"Photos\nTab 1 of 4", timeout=60):
        raise StepMissing("Photos tab after login")


def tour(pkg, out):
    global PKG
    PKG = pkg
    os.makedirs(out, exist_ok=True)
    sh(f"pm clear {pkg}")
    for perm in ("READ_MEDIA_IMAGES", "READ_MEDIA_VIDEO", "ACCESS_MEDIA_LOCATION", "POST_NOTIFICATIONS"):
        sh(f"pm grant {pkg} android.permission.{perm}")
    sh("cmd uimode night no")
    missing = []
    try:
        login(out)
    except StepMissing as e:
        raise SystemExit(f"parity: {pkg} couldn't log in: {e}")
    only = re.compile(os.environ.get("PARITY_ONLY", ".*"))
    for name, go in TOUR:
        if not only.match(name):
            continue
        try:
            go()
            shoot(out, name)
            print(f"{name}: taken", flush=True)
        except StepMissing as e:
            missing.append(name)
            print(f"{name}: MISSING ({e})", flush=True)
            keep_missing(out, name)
    sh(f"am force-stop {pkg}")
    with open(os.path.join(out, "missing.txt"), "w") as fh:
        fh.write("".join(f"{m}\n" for m in missing))
    return missing


STATUS_BAR = 140   # the phone's clock and icons, not the app: left out of the comparison
CELL = 12
# Upstream's album and search-result headers show a random picture of the album with a slow Ken Burns zoom
# (RandomAssetBackgroundImage), so no two takes match even in one app: that area is left out (grey on the pair).
RANDOM_HEADER = (0, STATUS_BAR, 1080, 1188)
MASKS = {"16-search-results": RANDOM_HEADER, "18-album": RANDOM_HEADER, "19-album-options": RANDOM_HEADER}
# Screens whose top is also kept unboxed at full size (OUT/plain/), so the ² after the wordmark can be judged.
PLAIN = {"03-timeline": (0, 0, 1080, 400)}


def regions(a, b, mask=None):
    """Boxes (x1, y1, x2, y2) around the pixels that differ between two screens of the same size, outside MASK."""
    from PIL import ImageChops
    diff = ImageChops.difference(a.convert("RGB"), b.convert("RGB")).convert("L").point(lambda v: 255 if v > 32 else 0)
    if mask:
        diff.paste(0, mask)
    w, h = diff.size
    cells = set()
    for y in range(STATUS_BAR, h, CELL):
        for x in range(0, w, CELL):
            if diff.crop((x, y, min(x + CELL, w), min(y + CELL, h))).getbbox():
                cells.add((x // CELL, y // CELL))
    boxes, seen = [], set()
    for c in sorted(cells):
        if c in seen:
            continue
        stack, group = [c], []
        seen.add(c)
        while stack:
            cx, cy = stack.pop()
            group.append((cx, cy))
            for dx in (-2, -1, 0, 1, 2):
                for dy in (-2, -1, 0, 1, 2):
                    n = (cx + dx, cy + dy)
                    if n in cells and n not in seen:
                        seen.add(n)
                        stack.append(n)
        xs, ys = [g[0] for g in group], [g[1] for g in group]
        boxes.append((min(xs) * CELL, min(ys) * CELL, (max(xs) + 1) * CELL, (max(ys) + 1) * CELL))
    return boxes


def compare(dir_a, dir_b, out):
    """Pairs DIR_A's and DIR_B's pictures by name, writes each pair side by side with the differences boxed in red,
    and OUT/report.md. Exit 0 when every pair was compared (differences are for a person to judge)."""
    from PIL import Image, ImageDraw
    os.makedirs(out, exist_ok=True)
    names = sorted(set(f for f in os.listdir(dir_a) if f.endswith(".png")) | set(f for f in os.listdir(dir_b) if f.endswith(".png")))
    lines = ["| Screen | Differing regions (x1,y1–x2,y2) |", "|---|---|"]
    for f in names:
        pa, pb = os.path.join(dir_a, f), os.path.join(dir_b, f)
        if not (os.path.exists(pa) and os.path.exists(pb)):
            lines.append(f"| {f} | only in {'the first' if os.path.exists(pa) else 'the second'} |")
            continue
        a, b = Image.open(pa).convert("RGB"), Image.open(pb).convert("RGB")
        if a.size != b.size:
            lines.append(f"| {f} | sizes differ {a.size} {b.size} |")
            continue
        screen = f.rsplit("-", 1)[0]
        mask = MASKS.get(screen)
        boxes = regions(a, b, mask)
        w, h = a.size
        pair = Image.new("RGB", (w * 2 + 24, h), "white")
        pair.paste(a, (0, 0))
        pair.paste(b, (w + 24, 0))
        d = ImageDraw.Draw(pair)
        if mask:
            for off in (0, w + 24):
                d.rectangle((mask[0] + off, mask[1], mask[2] + off - 1, mask[3]), outline="grey", width=6)
        if screen in PLAIN:
            os.makedirs(os.path.join(out, "plain"), exist_ok=True)
            b.crop(PLAIN[screen]).save(os.path.join(out, "plain", f), optimize=True)
        for x1, y1, x2, y2 in boxes:
            d.rectangle((x1, y1, x2, y2), outline="red", width=4)
            d.rectangle((x1 + w + 24, y1, x2 + w + 24, y2), outline="red", width=4)
        pair.resize((pair.width // 2, pair.height // 2)).save(os.path.join(out, f), optimize=True)
        found = 'none' if not boxes else '; '.join(f'{x1},{y1}–{x2},{y2}' for x1, y1, x2, y2 in boxes)
        lines.append(f"| {f} | {found}{' (random header left out)' if mask else ''} |")
    with open(os.path.join(out, "report.md"), "w") as fh:
        fh.write("\n".join(lines) + "\n")
    print("\n".join(lines))
    return 0


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "dump":
        dump()
    elif cmd == "tour" and len(sys.argv) == 4:
        tour(sys.argv[2], sys.argv[3])
    elif cmd == "compare" and len(sys.argv) == 5:
        sys.exit(compare(*sys.argv[2:]))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
