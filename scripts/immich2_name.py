#!/usr/bin/env python3
"""Immich² naming: the app calls itself "Immich²" wherever it shows its own name.

    immich2_name.py i18n OUT_DIR   writes every language of ../i18n with the app's self-references renamed
                                   (codegen.sh feeds OUT_DIR to easy_localization instead of i18n/)
    immich2_name.py check          fails (exit 1) if a user-facing string still names the app "Immich" alone
    immich2_name.py --test         self-test of the rewrite rules

Upstream's i18n/*.json stay untouched so they merge cleanly. Only the keys in APP_KEYS name the app itself;
every other "Immich" means the server or the project ("Immich server", "Buy Immich", "My Immich") and stays.
Some languages write the name in their own script (Kannada, Tamil, Malayalam, ...): TRANSLITERATIONS lists them.

Immich²'s own strings (`immich2_` keys) are in English in i18n/en.json; their translations live in
mobile/i18n-immich2/<language>.json and are merged into the copy. Every language upstream translates (a non-empty
i18n/<language>.json) must have every one of them, with the English text's placeholders, or the check fails.
"""
import json
import re
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
I18N = ROOT / "i18n"
MOBILE = ROOT / "mobile"
OWN_I18N = MOBILE / "i18n-immich2"
OWN_PREFIX = "immich2_"
NAME = "Immich²"

# Translation keys the mobile app shows where "Immich" means the app on the phone.
APP_KEYS = [
    "advanced_settings_proxy_headers_subtitle",
    "background_location_permission_content",
    "backup_controller_page_background_battery_info_message",
    "cleanup_confirm_description",
    "cleanup_step4_summary",
    "immich2_limited_access",
    "immich2_update_available",
    "immich2_update_cant_check",
    "immich2_update_current",
    "immich2_update_downloading",
    "immich2_update_newest",
    "immich2_update_wrong_package",
    "immich2_update_wrong_signer",
    "immich_logo",
    "location_permission_content",
    "manage_media_access_subtitle",
    "notification_enabled_list_tile_content",
    "open_in_immich_body",
    "open_in_immich_title",
    "reset_sqlite_done",
    "whats_new_settings_subtitle",
]

# Keys the mobile app shows where "Immich" means the server, the project or its services: they keep the name.
SERVER_KEYS = [
    "delete_dialog_alert",  # deleted from the server library
    "delete_dialog_alert_local",  # "still available on the Immich server"
    "delete_dialog_alert_local_ios",
    "delete_dialog_alert_local_non_backed_up",  # not backed up to the server
    "empty_trash_confirmation",  # server trash
    "ocr_body",  # the server reads the text in photos
    "passkeys_on_server",
    "passkeys_on_server_description",
    "sync_upload_album_setting_subtitle",  # albums on the server
    "upload_to_immich",  # upload to the server
]

# The name as some languages write it, longest first (so a longer spelling wins over its prefix).
TRANSLITERATIONS = sorted(
    [
        "ইমিচ",  # Bengali
        "इम्मिच",  # Hindi
        "ಇಮ್ಮಿಚ್",  # Kannada
        "ഇമ്മിച്ച്", "ഇമ്മിച്ച", "ഇമ്മിക്ക്", "ഇമ്മിക്ക",  # Malayalam
        "இம்மிச்", "இம்மிக்", "இம்மி",  # Tamil
        "ఇమ్మిచ్",  # Telugu
        "Имих", "Imih",  # Serbian
        "Ιmmich",  # Greek iota + mmich
    ],
    key=len,
    reverse=True,
)

# "Immich" (inflections such as "Immicha" or "Immich를" included) or "immich" as a word, but not part of a host,
# path or identifier ("my.immich.app", "ImmichLogger", "immich_logs"), or a transliteration.
_LATIN = r"(?<![\w./:@-])(?:Immich(?![A-Z0-9_./:@²])|immich(?![\w./:@²-]))"
_PATTERN = re.compile("|".join([_LATIN] + [re.escape(t) for t in TRANSLITERATIONS]))
_DONE = re.compile(re.escape(NAME))


def _combining(ch: str) -> bool:
    return unicodedata.category(ch) in ("Mn", "Mc")


def rename(text: str) -> str:
    """Puts "Immich²" where `text` names the app. A transliteration followed by a vowel sign (a case ending
    fused to the name) is replaced with its whole word, since "²" can't sit between a letter and its sign."""
    out, i = [], 0
    for m in _PATTERN.finditer(text):
        start, end = m.start(), m.end()
        if start < i:
            continue
        if text.startswith("²", end):
            continue
        if m.group(0)[0] not in "Ii" and end < len(text) and _combining(text[end]):
            while end < len(text) and (text[end].isalnum() or _combining(text[end])):
                end += 1
        out.append(text[i:start])
        out.append(NAME)
        i = end
    out.append(text[i:])
    return "".join(out)


def names_app_alone(text: str) -> bool:
    """True when `text` still names the app without the ²."""
    return any(not text.startswith("²", m.end()) for m in _PATTERN.finditer(text))


def _flat(d, prefix=""):
    for k, v in d.items():
        if isinstance(v, dict):
            yield from _flat(v, prefix + k + ".")
        else:
            yield prefix + k, v


def _rewrite(d: dict) -> dict:
    out = {}
    for k, v in d.items():
        if isinstance(v, dict):
            out[k] = _rewrite(v)
        elif k in APP_KEYS and isinstance(v, str):
            out[k] = rename(v)
        else:
            out[k] = v
    return out


def _own(name: str) -> dict:
    """Immich²'s own translations for one language file name ({} when it has none)."""
    f = OWN_I18N / name
    return json.loads(f.read_text(encoding="utf-8")) if f.exists() else {}


def _merged(f: Path) -> dict:
    data = json.loads(f.read_text(encoding="utf-8"))
    data.update(_own(f.name))
    return data


def write_i18n(out_dir: Path) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    for old in out_dir.glob("*.json"):
        old.unlink()
    for f in sorted(I18N.glob("*.json")):
        (out_dir / f.name).write_text(json.dumps(_rewrite(_merged(f)), ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def _placeholders(text: str) -> set:
    """The ICU argument names in `text`: {count}, {albums, plural, ...} (not the branch texts such as {# album})."""
    return set(re.findall(r"\{(\w+)\s*[,}]", text))


def _paths(text: str) -> list:
    """The public DCIM destination must be the same in every language."""
    return re.findall(r"DCIM(?:/\u2060?Immich2)?", text)


def _own_problems():
    """Immich²'s own keys: present in every translated language, with English's placeholders, and nothing else."""
    problems = []
    en = json.loads((I18N / "en.json").read_text(encoding="utf-8"))
    own_en = {k: v for k, v in en.items() if k.startswith(OWN_PREFIX)}
    for f in sorted(OWN_I18N.glob("*.json")):
        if not (I18N / f.name).exists():
            problems.append(f"{f.relative_to(ROOT)}: no i18n/{f.name} upstream")
    for f in sorted(I18N.glob("*.json")):
        if f.name == "en.json" or not json.loads(f.read_text(encoding="utf-8")):
            continue  # English holds the originals; an empty upstream file shows English everywhere
        own = _own(f.name)
        where = f"mobile/i18n-immich2/{f.name}"
        for k in own:
            if k not in own_en:
                problems.append(f"{where}: {k} is not an {OWN_PREFIX} key of i18n/en.json")
        for k, v in own_en.items():
            t = own.get(k)
            if not isinstance(t, str) or not t.strip():
                problems.append(f"{where}: {k} missing")
            elif _placeholders(t) != _placeholders(v):
                problems.append(f"{where}: {k} has {sorted(_placeholders(t))}, English {sorted(_placeholders(v))}")
            elif _paths(t) != _paths(v):
                problems.append(f"{where}: {k} has the paths {_paths(t)}, English {_paths(v)}")
    return problems


# Dart and Android sources the app shows text from; generated code is checked through the i18n rewrite instead.
_SOURCE_GLOBS = [
    ("mobile/lib", "**/*.dart"),
    ("mobile/android/app/src/main/kotlin", "**/*.kt"),
    ("mobile/android/app/src/main/res", "values*/*.xml"),
    ("mobile/android/app", "build.gradle"),
    ("mobile/android/app/src", "*/AndroidManifest.xml"),
]
# String literals that name the server or the project, or are not shown to people (file:line text → reason).
_SOURCE_ALLOWED = [
    "Log in to your Immich server",  # widget text: the server
    "DCIM/Immich",  # upstream's download folder (a path, not a label)
    "Immich::",  # SharedPreferences file names
    "is based on Immich by the Immich team",  # the upstream credit on the licences page
]
_LITERAL = re.compile(r"""(['"])((?:\\.|(?!\1).)*)\1""")


def _source_problems():
    problems = []
    for base, pattern in _SOURCE_GLOBS:
        for path in sorted((ROOT / base).glob(pattern)):
            if path.name.endswith((".g.dart", ".gr.dart", ".freezed.dart", ".drift.dart")):
                continue
            for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                stripped = line.strip()
                if stripped.startswith(("//", "*", "import ", "package ")):
                    continue
                if path.name == "AndroidManifest.xml":
                    texts = re.findall(r'android:(?:label|description)="([^"]*)"', line)
                elif path.suffix == ".xml":
                    texts = re.findall(r">([^<]*)<", line)
                else:
                    texts = [m.group(2) for m in _LITERAL.finditer(line)]
                for t in texts:
                    if not names_app_alone(t) or any(a in t for a in _SOURCE_ALLOWED):
                        continue
                    # identifiers and paths such as 'ImmichLogger' or 'immich_logs' are not names shown to people
                    if not re.search(r"(^|[\s(])Immich($|[\s.,!?:;)'’-])", t):
                        continue
                    problems.append(f"{path.relative_to(ROOT)}:{n}: {t!r}")
    return problems


def _i18n_problems():
    problems = []
    for f in sorted(I18N.glob("*.json")):
        flat = dict(_flat(_rewrite(_merged(f))))
        for k in APP_KEYS:
            v = flat.get(k)
            if isinstance(v, str) and names_app_alone(v):
                problems.append(f"i18n/{f.name}: {k}: {v!r}")
    # Every translation key the app uses that names "Immich" in English must be classified as app or server.
    used = _used_keys()
    en = dict(_flat(json.loads((I18N / "en.json").read_text(encoding="utf-8"))))
    for k, v in sorted(en.items()):
        if k in used and isinstance(v, str) and names_app_alone(v) and k not in APP_KEYS and k not in SERVER_KEYS:
            problems.append(f"i18n/en.json: {k} names Immich but is in neither APP_KEYS nor SERVER_KEYS: {v!r}")
    return problems


def _used_keys():
    words = set()
    for path in (MOBILE / "lib").glob("**/*.dart"):
        if "generated" in path.parts:
            continue
        words.update(re.findall(r"[a-z][a-z0-9_]+", path.read_text(encoding="utf-8")))
    return words


def check() -> int:
    problems = _own_problems() + _i18n_problems() + _source_problems()
    gradle = (MOBILE / "android/app/build.gradle").read_text(encoding="utf-8")
    if f'resValue "string", "app_name", "{NAME}"' not in gradle:
        problems.append(f"mobile/android/app/build.gradle: app_name is not {NAME}")
    for p in problems:
        print(p)
    print(f"name check: {'FAILED, ' + str(len(problems)) + ' place(s)' if problems else 'ok'}")
    return 1 if problems else 0


def _test() -> int:
    cases = {
        "Open photos in Immich": "Open photos in Immich²",
        "Immich found 3 assets": "Immich² found 3 assets",
        "Allow the Immich app": "Allow the Immich² app",
        "Immich²": "Immich²",
        "Immicha": "Immich²a",
        "Immich를 재시작": "Immich²를 재시작",
        "https://my.immich.app/x": "https://my.immich.app/x",
        "ImmichLogger": "ImmichLogger",
        "ইমিচ-এর": "Immich²-এর",
        "ഇമ്മിച്ചിൽ ഫോട്ടോകൾ": "Immich² ഫോട്ടോകൾ",
        "ಫೋಟೋಗಳನ್ನು ತೆರೆಯಿರಿ ಇಮ್ಮಿಚ್": "ಫೋಟೋಗಳನ್ನು ತೆರೆಯಿರಿ Immich²",
        "شعار immich": "شعار Immich²",
    }
    bad = [(a, rename(a), b) for a, b in cases.items() if rename(a) != b]
    plurals = {
        "{count} of {all}": {"count", "all"},
        "{count} in {albums, plural, one {# album} other {# albums}}": {"count", "albums"},
        "{albums, plural, one {{count} in # album} other {# albums}}": {"albums", "count"},
    }
    bad += [(a, _placeholders(a), b) for a, b in plurals.items() if _placeholders(a) != b]
    bad += [(a, "still names", "") for a in cases.values() if names_app_alone(a)]
    for b in bad:
        print("FAIL", b)
    print("self-test:", "FAILED" if bad else "ok")
    return 1 if bad else 0


if __name__ == "__main__":
    if sys.argv[1:2] == ["i18n"] and len(sys.argv) == 3:
        write_i18n(Path(sys.argv[2]))
    elif sys.argv[1:] == ["check"]:
        sys.exit(check())
    elif sys.argv[1:] == ["--test"]:
        sys.exit(_test())
    else:
        sys.exit(__doc__)
