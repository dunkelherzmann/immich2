#!/usr/bin/env python3
"""Refuses an Immich² APK that is not fit to publish: one that asks anything but GitHub for updates, or one that
holds the builder's home folder (an account name in a public file).

    python3 scripts/immich2_release_check.py APK   exit 0 when the APK is fit to publish, 1 (with why) otherwise
    python3 scripts/immich2_release_check.py --test   its own tests (part of scripts/check.sh)

A test build of scripts/immich2-update-test.sh is a release build signed with our key that asks a local mock
(IMMICH2_UPDATE_URL); its compiled Dart (lib/*/libapp.so) holds the mock's address in front of the API path, where a
real build holds https://api.github.com. Every file in the APK is also searched for the home folder, as text and as
UTF-16 (/Users/NAME/, /home/NAME/ and $HOME): the Rust library's paths are remapped to ~ by its build hook and the
Dart plugin registrant's by scripts/build-android.sh. scripts/build-android.sh runs this on every release APK it writes, and the
release steps (docs/design/release.md) run it again on the APK before it is uploaded.
"""
import getpass
import os
import re
import sys
import zipfile

API = b"https://api.github.com"
PATH = b"/repos/dunkelherzmann/immich2/releases/latest"
# The text in front of PATH, back to the first byte that can't be part of a URL.
URL = re.compile(rb"[A-Za-z0-9:./_\-\[\]@%]*" + re.escape(PATH))


def homes(user=None, home=None):
    """The builder's home folder in the spellings a build can leave behind."""
    user = user or getpass.getuser()
    home = (home or os.path.expanduser("~")).rstrip("/\\")
    texts = {f"/Users/{user}/", f"/home/{user}/", home + "/"}
    return sorted({t.encode(enc) for t in texts for enc in ("utf-8", "utf-16-le")})


def problems(apk, home_paths=None):
    """Why the APK must not be published; empty when it may."""
    home_paths = homes() if home_paths is None else home_paths
    leaks = []
    try:
        with zipfile.ZipFile(apk) as z:
            libs = [n for n in z.namelist() if re.fullmatch(r"lib/[^/]+/libapp\.so", n)]
            if not libs:
                return [f"{apk}: no lib/*/libapp.so (not a Flutter release build)"]
            found = []
            for name in libs:
                found += [(name, m.group()) for m in URL.finditer(z.read(name))]
            for name in z.namelist():
                data = z.read(name)
                hits = sum(data.count(h) for h in home_paths)
                if hits:
                    leaks.append(f"{apk}: {name} holds the home folder {hits} time(s)")
    except (OSError, zipfile.BadZipFile) as e:
        return [f"{apk}: can't read it ({e})"]
    if not found:
        return [f"{apk}: its update address isn't in the compiled Dart: can't tell where it asks"] + leaks
    return [
        f"{apk}: {name} asks {url.decode('latin-1')} for updates, not GitHub (a test build?)"
        for name, url in found
        if url != API + PATH
    ] + leaks


def _test():
    import io
    import os
    import tempfile

    def apk(lib_bytes, name="lib/arm64-v8a/libapp.so"):
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w") as z:
            z.writestr(name, lib_bytes)
        f = tempfile.NamedTemporaryFile(suffix=".apk", delete=False)
        f.write(buf.getvalue())
        f.close()
        return f.name

    cases = {
        "real": (b"\0\x07" + API + PATH + b"\0other", True),
        "mock": (b"\0http://127.0.0.1:8786" + PATH + b"\0", False),
        "both": (b"\0" + API + PATH + b"\0http://10.0.2.2:8786" + PATH, False),
        "none": (b"\0nothing here\0", False),
        "http github": (b"\0http://api.github.com" + PATH, False),
    }
    made = []
    try:
        for label, (data, ok) in cases.items():
            made.append(apk(data))
            got = problems(made[-1])
            assert (not got) == ok, f"{label}: {got}"
        made.append(apk(API + PATH, name="assets/flutter_assets/x"))
        assert problems(made[-1]), "an APK without libapp.so passed"
        assert problems("/nonexistent/x.apk"), "a missing file passed"
        mine = homes("tester", "/Users/tester")
        real = b"\0" + API + PATH + b"\0"
        for label, data in {
            "rust path": b"/Users/tester/.cargo/registry/src/x.rs",
            "dart uri": b"file:///Users/tester/Projects/immich2/android/.dart_tool/x.dart",
            "linux home": b"/home/tester/Projects/x",
            "utf-16": "C/Users/tester/x".encode("utf-16-le"),
        }.items():
            made.append(apk(real + data))
            assert problems(made[-1], mine), f"{label}: a home path passed"
        made.append(apk(real + b"/home/runner/work/x ~/.cargo/registry/src/x.rs /Users/testers"))
        assert not problems(made[-1], mine), f"other homes failed: {problems(made[-1], mine)}"
    finally:
        for f in made:
            os.unlink(f)
    print("immich2_release_check: self-test passed")


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        _test()
        sys.exit(0)
    if len(sys.argv) != 2:
        print(__doc__.strip(), file=sys.stderr)
        sys.exit(2)
    why = problems(sys.argv[1])
    for line in why:
        print(f"release check: {line}", file=sys.stderr)
    sys.exit(1 if why else 0)
