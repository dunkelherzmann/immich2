#!/usr/bin/env python3
"""Mockup of Immich²'s "Server → phone" page (SPECIFICATION.md §3) in upstream Immich v3.4.2's own look.

dunkelherzmann's rule: Immich² keeps upstream's UI and wording, so every part here is an upstream widget (Settings cards,
the account dialog, Free Up Space's intro box and Stepper, CleanupPreview's timeline, the multiselect pill and
bottom sheet, the download button and Download page, ImmichToast), measured from upstream's source and the runtime
pictures in the study (.investigation/runtime/*.png). Writes one SVG per state and theme
(server-to-phone-<state>-<light|dark>.svg, 412×915 dp) and an overview per theme. Thumbnails are abstract shapes.

    python3 design/server-to-phone-mockup.py            # writes the SVGs next to this file
    design/render-server-to-phone.sh                    # renders them to PNG (headless Edge, 2x)
"""
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
W, H = 412, 915
_fonts = HERE.parent / "mobile/fonts/GoogleSans"
if not _fonts.exists():
    _fonts = Path.home() / "Projects/immich2/mobile/fonts/GoogleSans"
FONT_DIR = "../mobile/fonts/GoogleSans" if (HERE.parent / "mobile/fonts/GoogleSans").exists() else _fonts.as_uri()

TOKENS = {
    "light": dict(primary="#4150AF", onPrimary="#FFFFFF", primaryContainer="#DFE0FF",
                  onPrimaryContainer="#3A4379", secondaryContainer="#E0E1F9", onSecondaryContainer="#434559",
                  surface="#FBF8FF", surfaceContainerLow="#F5F2FA", surfaceContainer="#EFEDF4",
                  surfaceContainerHigh="#E9E7EF", surfaceContainerHighest="#E4E1E9", onSurface="#221F20",
                  onSurfaceVariant="#46464F", outline="#767680", outlineVariant="#C7C5D0", error="#BA1A1A",
                  errorContainer="#FFDAD6", onErrorContainer="#93000A", scrim="rgba(0,0,0,0.32)",
                  tileSel="#E0E1F9", statusFg="#221F20", inverseSurface="#303034",
                  inverseOnSurface="#F2EFF7", warnContainer="#FFE0B2", onWarnContainer="#5D3A00", avatar="#E8590C", dark=False),
    "dark": dict(primary="#ACCBFA", onPrimary="#00315D", primaryContainer="#204876",
                 onPrimaryContainer="#D4E3FF", secondaryContainer="#3D4758", onSecondaryContainer="#D8E3F8",
                 surface="#111318", surfaceContainerLow="#191C20", surfaceContainer="#1D2024",
                 surfaceContainerHigh="#272A2F", surfaceContainerHighest="#32353A", onSurface="#E1E2E9",
                 onSurfaceVariant="#C3C6CF", outline="#8D9199", outlineVariant="#43474E", error="#FFB4AB",
                 errorContainer="#93000A", onErrorContainer="#FFDAD6", scrim="rgba(0,0,0,0.5)",
                 tileSel="#273041", statusFg="#E1E2E9", inverseSurface="#E1E2E9",
                 inverseOnSurface="#2E3035", warnContainer="#4E3300", onWarnContainer="#FFDDB3", avatar="#E8590C", dark=True),
}

# ---------------------------------------------------------------- primitives

def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def text(x, y, s, size=14, fill="#000", weight=400, anchor="start", opacity=None):
    op = f' opacity="{opacity}"' if opacity is not None else ""
    return (f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" fill="{fill}" '
            f'text-anchor="{anchor}"{op}>{esc(s)}</text>')


def rect(x, y, w, h, fill, rx=0, stroke=None, sw=1, extra=""):
    st = f' stroke="{stroke}" stroke-width="{sw}"' if stroke else ""
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}"{st} {extra}/>'


# Monochrome line icons on a 24-unit grid, drawn here for the mockup (final icons: Material icons, as upstream).
ICONS = {
    "back": '<path d="M15 4.5L7.5 12l7.5 7.5"/>',
    "warn": '<path d="M12 3.5L2.8 19.5h18.4z"/><path d="M12 10v4.5"/><circle cx="12" cy="17" r=".6" fill="currentColor"/>',
    "retry": '<path d="M18.5 12a6.5 6.5 0 1 1-1.9-4.6"/><path d="M18.5 4.5v4h-4"/>',
    "lock": '<rect x="5" y="10.5" width="14" height="10" rx="2"/><path d="M8 10.5V8a4 4 0 0 1 8 0v2.5"/>',
    "people": '<circle cx="9" cy="8.5" r="3.2"/><path d="M3.5 19.5a5.5 5.5 0 0 1 11 0"/><circle cx="16.5" cy="9.5" r="2.6"/><path d="M16 14.2a4.6 4.6 0 0 1 4.8 5.3"/>',
    "trash": '<path d="M4.5 7h15M9.5 7V4.5h5V7M6.5 7l1 13h9l1-13"/>',
    "sdcard": '<path d="M7 3.5h8.5l3.5 3.5v13.5H7z"/><path d="M10 3.5v4M12.5 3.5v4M15 3.5v4"/>',
    "fingerprint": '<path d="M7.5 18.5c1.3-2 1.8-4.2 1.8-6.5a2.7 2.7 0 0 1 5.4 0c0 3-.6 5.7-1.9 8"/><path d="M5 15.5c.6-1.2.8-2.3.8-3.5a6.2 6.2 0 0 1 12.4 0c0 1.7-.2 3.4-.6 5"/><path d="M12 12c0 3.3-.9 6.2-2.6 8.5"/>',
    "photoaccess": '<rect x="3.5" y="3.5" width="17" height="17" rx="3"/><path d="M3.5 16l5-5 4 4 2.5-2.5 5.5 5.5"/><circle cx="15.5" cy="8.5" r="1.6"/>',
    "refresh": '<path d="M19 12a7 7 0 1 1-2.05-4.95"/><path d="M19 4v4.5h-4.5"/>',
    "selectall": '<rect x="3.5" y="3.5" width="17" height="17" rx="3"/><path d="M8 12.2l2.8 2.8L16.2 9"/>',
    "info": '<circle cx="12" cy="12" r="9"/><path d="M12 11v6"/><circle cx="12" cy="7.6" r=".6" fill="currentColor"/>',
    "menu": '<path d="M4 7h16M4 12h16M4 17h16"/>',
    "download": '<path d="M12 4v11M7 10.5l5 5 5-5M5 20h14"/>',
    "pause": '<path d="M9 6v12M15 6v12"/>',
    "close": '<path d="M6 6l12 12M18 6L6 18"/>',
    "wifi": '<path d="M2.5 9a14 14 0 0 1 19 0M5.5 12.3a9.5 9.5 0 0 1 13 0M8.6 15.6a5 5 0 0 1 6.8 0"/><circle cx="12" cy="19" r="1" fill="currentColor"/>',
    "wifioff": '<path d="M2.5 9a14 14 0 0 1 19 0M5.5 12.3a9.5 9.5 0 0 1 13 0M8.6 15.6a5 5 0 0 1 6.8 0"/><circle cx="12" cy="19" r="1" fill="currentColor"/><path d="M3 3l18 18"/>',
    "cloudoff": '<path d="M7 18h10.5a4 4 0 0 0 .6-7.95A6 6 0 0 0 6.6 9.2 4.5 4.5 0 0 0 7 18z"/><path d="M3 3l18 18"/>',
    "check": '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
    "checkcircle": '<circle cx="12" cy="12" r="9"/><path d="M7.8 12.3l2.9 2.9 5.5-5.6"/>',
    "folder": '<path d="M3.5 7a2 2 0 0 1 2-2h4l2 2.5h7a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2z"/>',
    "charging": '<rect x="6" y="4.5" width="12" height="16" rx="2.5"/><path d="M10 2.5h4"/><path d="M12.8 8l-2.6 4.5h3.6l-2.6 4.5"/>',
    "album": '<rect x="3.5" y="3.5" width="17" height="17" rx="3"/><path d="M3.5 16l5-5 4 4 2.5-2.5 5.5 5.5"/><circle cx="15.5" cy="8.5" r="1.6"/>',
    "archive": '<rect x="3.5" y="4" width="17" height="5" rx="1.5"/><path d="M5 9v9a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V9M10 13h4"/>',
    "chevdown": '<path d="M7 10l5 5 5-5"/>',
    "chevright": '<path d="M10 7l5 5-5 5"/>',
    "edit": '<path d="M4 20l1-4L16 5l3 3L8 19z"/>',
    "settings": '<circle cx="12" cy="12" r="3"/><path d="M21.55 11.06 L21.55 12.94 L19.08 14.15 L18.53 15.49 L19.42 18.09 L18.09 19.42 L15.49 18.53 L14.15 19.08 L12.94 21.55 L11.06 21.55 L9.85 19.08 L8.51 18.53 L5.91 19.42 L4.58 18.09 L5.47 15.49 L4.92 14.15 L2.45 12.94 L2.45 11.06 L4.92 9.85 L5.47 8.51 L4.58 5.91 L5.91 4.58 L8.51 5.47 L9.85 4.92 L11.06 2.45 L12.94 2.45 L14.15 4.92 L15.49 5.47 L18.09 4.58 L19.42 5.91 L18.53 8.51 L19.08 9.85z"/>',
    "cloudup": '<path d="M7 18h10.5a4 4 0 0 0 .6-7.95A6 6 0 0 0 6.6 9.2 4.5 4.5 0 0 0 7 18z"/><path d="M12 16v-5.5M9.5 13l2.5-2.5 2.5 2.5"/>',
    "clean": '<path d="M14 3l-3 7M6 21l1.5-8h9L18 21zM5 21h14"/>',
    "s2p": '<path d="M8 11h7.5a3 3 0 0 0 .4-6A4.5 4.5 0 0 0 7.4 4.6 3.3 3.3 0 0 0 8 11z"/><rect x="8.5" y="13" width="7" height="9" rx="1.5"/><path d="M12 8.5v7.2M10 13.8l2 2 2-2"/>',
    "logs": '<rect x="5" y="3.5" width="14" height="17" rx="2"/><path d="M9 8h6M9 12h6M9 16h4"/>',
    "logout": '<path d="M10 5H6a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h4M14 8l4 4-4 4M18 12H9"/>',
    "live": '<circle cx="12" cy="12" r="3"/><circle cx="12" cy="12" r="6.2" stroke-dasharray="1.6 2.2"/><circle cx="12" cy="12" r="9.2"/>',
    "search": '<circle cx="10.5" cy="10.5" r="6"/><path d="M15 15l5.5 5.5"/>',
    "photos": '<rect x="3.5" y="3.5" width="17" height="17" rx="3"/><path d="M3.5 16l5-5 4 4 2.5-2.5 5.5 5.5"/>',
    "albums": '<rect x="6" y="6" width="14" height="14" rx="2.5"/><path d="M4 16V6a2 2 0 0 1 2-2h10"/>',
    "library": '<path d="M5 4v16M9.5 4v16M14 5l5 15"/>',
    "backupcloud": '<path d="M7 18h10.5a4 4 0 0 0 .6-7.95A6 6 0 0 0 6.6 9.2 4.5 4.5 0 0 0 7 18z"/><path d="M9.5 13.2l2 2 3.5-3.6"/>',
}


def icon(name, x, y, size=24, color="#000", sw=1.8, opacity=None):
    s = size / 24
    op = f' opacity="{opacity}"' if opacity is not None else ""
    return (f'<g transform="translate({x},{y}) scale({s})" fill="none" stroke="{color}" stroke-width="{sw}" '
            f'stroke-linecap="round" stroke-linejoin="round" style="color:{color}"{op}>{ICONS[name]}</g>')


# ------------------------------------------------------------ thumbnails (abstract, no people)

PALETTE = [
    ("#9EC5E8", "#E8D7B0", "#6A8F5A"), ("#F2B880", "#C46D5E", "#5B3A47"), ("#B7D3C4", "#7FA99B", "#3F5E57"),
    ("#C9C3E6", "#8F86C2", "#4C4675"), ("#F4E3B2", "#E3A857", "#8C5A2B"), ("#A9D6E5", "#61A5C2", "#2C7DA0"),
    ("#E7C6C6", "#B98989", "#6D4C4C"), ("#D4E09B", "#9CB380", "#4E6A43"), ("#CFD8DC", "#90A4AE", "#455A64"),
    ("#FFD6A5", "#FF9F68", "#A0522D"), ("#BDE0FE", "#A2D2FF", "#4D7EA8"), ("#E2ECE9", "#A3C4BC", "#55747D"),
]
_clip = [0]


def thumb(x, y, w, h, i, rx=0):
    a, b, c = PALETTE[i % len(PALETTE)]
    kind = (i * 7 + 3) % 4
    _clip[0] += 1
    cid = f"c{_clip[0]}"
    out = [f'<clipPath id="{cid}"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}"/></clipPath>',
           f'<g clip-path="url(#{cid})">', rect(x, y, w, h, a)]
    if kind == 0:   # hills and sun
        out.append(f'<circle cx="{x + w * .72}" cy="{y + h * .3}" r="{w * .11}" fill="#FFF6D8" opacity=".9"/>')
        out.append(f'<path d="M{x} {y + h * .7} Q{x + w * .3} {y + h * .45} {x + w * .6} {y + h * .65} T{x + w} {y + h * .55} V{y + h} H{x}z" fill="{b}"/>')
        out.append(f'<path d="M{x} {y + h * .85} Q{x + w * .5} {y + h * .7} {x + w} {y + h * .88} V{y + h} H{x}z" fill="{c}"/>')
    elif kind == 1:  # horizon over water
        out.append(rect(x, y + h * .55, w, h * .45, b))
        out.append(rect(x, y + h * .55, w, 2, "#FFFFFF", extra='opacity=".5"'))
        out.append(f'<path d="M{x + w * .1} {y + h * .55} L{x + w * .35} {y + h * .3} L{x + w * .55} {y + h * .55}z" fill="{c}"/>')
    elif kind == 2:  # still life of shapes
        out.append(rect(x, y + h * .68, w, h * .32, c))
        out.append(f'<circle cx="{x + w * .38}" cy="{y + h * .55}" r="{w * .17}" fill="{b}"/>')
        out.append(rect(x + w * .58, y + h * .32, w * .2, h * .38, "#FFFFFF", rx=3, extra='opacity=".55"'))
    else:            # city blocks
        for k, (bx, bh) in enumerate([(.05, .5), (.25, .7), (.47, .42), (.65, .62), (.82, .5)]):
            out.append(rect(x + w * bx, y + h * (1 - bh), w * .16, h * bh, c if k % 2 else b))
    out.append("</g>")
    return "".join(out)


def shadow_text(x, y, s, size=12, weight=500, anchor="end"):
    return (f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" fill="#fff" text-anchor="{anchor}" '
            f'style="paint-order:stroke" stroke="rgba(0,0,0,.4)" stroke-width="2.6">{esc(s)}</text>')

def status_bar(t, net="wifi"):
    c = t["statusFg"]
    out = [text(20, 22, "12:30", 14, c, 500)]
    if net == "wifi":
        out.append(icon("wifi", W - 78, 7, 18, c, 2.2))
    else:  # mobile data only
        out.append(f'<path d="M{W - 76} 22 L{W - 60} 22 L{W - 60} 8 z" fill="{c}"/>')
        out.append(text(W - 82, 21, "5G", 11, c, 600, "end"))
    out.append(rect(W - 50, 9, 22, 12, "none", 3, c, 1.6))
    out.append(rect(W - 48, 11, 14, 8, c, 1.5))
    out.append(rect(W - 27, 13, 2, 4, c, 1))
    return "".join(out)

def gesture_bar(t, fill=None):
    out = [rect(0, 891, W, 24, fill or t["surfaceContainer"])]
    out.append(rect(W / 2 - 54, 902, 108, 4, t["onSurface"], 2, extra='opacity=".45"'))
    return "".join(out)



# Upstream Material icons used below, drawn as line icons for the mockup (the app uses Flutter's Icons.*).
ICONS.update({
    "arrow_back": '<path d="M20 12H4.5M10.5 5.5L4 12l6.5 6.5"/>',
    "cloud_outlined": '<path d="M7 18.5h10.5a4 4 0 0 0 .6-7.95A6 6 0 0 0 6.6 9.7 4.4 4.4 0 0 0 7 18.5z"/>',
    "cloud_download": '<path d="M7 18.5h10.5a4 4 0 0 0 .6-7.95A6 6 0 0 0 6.6 9.7 4.4 4.4 0 0 0 7 18.5z"/><path d="M12 10v5.5M9.5 13l2.5 2.5 2.5-2.5"/>',
    "preview": '<rect x="3.5" y="3.5" width="17" height="17" rx="2"/><path d="M3.5 7.5h17"/><path d="M6.5 14.5s2-3 5.5-3 5.5 3 5.5 3-2 3-5.5 3-5.5-3-5.5-3z"/><circle cx="12" cy="14.5" r="1.2" fill="currentColor"/>',
    "play_circle": '<circle cx="12" cy="12" r="9"/><path d="M10 8.5v7l5.5-3.5z"/>',
    "downloading": '<path d="M12 7v8M8.5 11.5L12 15l3.5-3.5M8 19h8"/>',
    "download_done": '<path d="M5 19.5h14M6.5 11l4 4 7.5-7.5"/>',
    "video_file": '<path d="M6 3.5h8l4.5 4.5v12.5H6z"/><path d="M14 3.5V8h4.5"/><path d="M10 11.5v5l4-2.5z"/>',
    "wrench": '<path d="M14.5 4a5 5 0 0 0 4.9 6.3L20 10l-9.5 9.5a2 2 0 0 1-2.8-2.8L17.2 7.2"/>',
    "image": '<rect x="4" y="4" width="16" height="16" rx="2"/><path d="M4 16l4.5-4.5 3.5 3.5 2.5-2.5L20 18"/>',
    "language": '<circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.5 2.5 3.5 5.5 3.5 8.5s-1 6-3.5 8.5c-2.5-2.5-3.5-5.5-3.5-8.5s1-6 3.5-8.5z"/>',
    "bell": '<path d="M6.5 16.5V11a5.5 5.5 0 0 1 11 0v5.5l1.5 1.5H5z"/><path d="M10 20h4"/>',
    "orange_info": '<circle cx="12" cy="12" r="9.5" fill="currentColor" stroke="none"/><path d="M12 11v5.5" stroke="#fff"/><circle cx="12" cy="8" r=".7" fill="#fff" stroke="#fff"/>',
    "check_filled": '<circle cx="12" cy="12" r="10" fill="currentColor" stroke="none"/><path d="M7.8 12.3l2.9 2.9 5.5-5.6" stroke="#fff"/>',
    "error_outline": '<circle cx="12" cy="12" r="9"/><path d="M12 7.5v5.5"/><circle cx="12" cy="16.3" r=".6" fill="currentColor"/>',
    "build": '<path d="M14.7 6.3a4 4 0 0 0 5 5L21 10a5.5 5.5 0 0 1-7.6-6.9l-.2.1 3 3-2.1 2.1-3-3A5.5 5.5 0 0 0 9.7 11.8L3.6 17.9a1.6 1.6 0 0 0 2.3 2.3l6.1-6.1a5.5 5.5 0 0 0 6.9-1.4"/>',
    "brush": '<path d="M10 3h4v8h-4z"/><path d="M6 11h12v3H6z"/><path d="M6.5 14l-1 7h13l-1-7"/><path d="M10 21v-3M14 21v-3"/>',
    "interests": '<path d="M7 3.5l3.8 6.5H3.2z"/><circle cx="7" cy="16.5" r="3.5"/><rect x="13.5" y="13" width="7" height="7"/><path d="M17 10.5l-2.6-2.5a1.7 1.7 0 0 1 2.6-2.2 1.7 1.7 0 0 1 2.6 2.2z"/>',
    "mosaic": '<rect x="4" y="4" width="7" height="16" rx="1"/><rect x="13" y="4" width="7" height="7" rx="1"/><rect x="13" y="13" width="7" height="7" rx="1"/>',
    "check_circle_ok": '<circle cx="12" cy="12" r="9"/><path d="M7.8 12.3l2.9 2.9 5.5-5.6"/>',
})

FS = 0.5   # GoogleSans average glyph width, in em


def wrap(s, width, size):
    """Splits s into lines that fit width dp at size (an estimate of GoogleSans' widths)."""
    per = max(8, int(width / (size * FS)))
    lines, cur = [], ""
    for word in s.split():
        if cur and len(cur) + 1 + len(word) > per:
            lines.append(cur)
            cur = word
        else:
            cur = f"{cur} {word}".strip()
    if cur:
        lines.append(cur)
    return lines


def para(x, y, s, width, size=14, fill="#000", weight=400, lh=20, opacity=None, anchor="start"):
    """Returns (svg, bottom y) for wrapped text whose first baseline is y."""
    out = []
    for k, line in enumerate(wrap(s, width, size)):
        out.append(text(x, y + k * lh, line, size, fill, weight, anchor, opacity))
    n = len(wrap(s, width, size))
    return "".join(out), y + (n - 1) * lh


# ------------------------------------------------------------ upstream widgets

def sub_app_bar(t, title, center=False):
    """Upstream's AppBar on surface: back arrow and the title in primary (settings sub-pages: centerTitle false,
    runtime/03-prelogin-settings.png; CleanupPreview and DownloadInfo: centred)."""
    out = [rect(0, 0, W, 96, t["surface"]), icon("arrow_back", 16, 60, 24, t["primary"], 2)]
    if center:
        out.append(text(W / 2, 79, title, 20, t["primary"], 600, "middle"))
    else:
        out.append(text(72, 79, title, 20, t["primary"], 600))
    return "".join(out)


def elevated(t, x, y, w, label, ic=None, h=48, bg=None, fg=None):
    bg, fg = bg or t["primary"], fg or t["onPrimary"]
    out = [f'<rect x="{x}" y="{y + 1}" width="{w}" height="{h}" rx="{h / 2}" fill="#000" opacity=".12"/>',
           rect(x, y, w, h, bg, h / 2)]
    tw = len(label) * 14 * FS + (28 if ic else 0)
    sx = x + (w - tw) / 2
    if ic:
        out.append(icon(ic, sx, y + h / 2 - 10, 20, fg, 2))
        sx += 28
    out.append(text(sx, y + h / 2 + 5, label, 14, fg, 600))
    return "".join(out)


def outlined(t, x, y, w, label, ic=None, h=48):
    out = [rect(x + .5, y + .5, w - 1, h - 1, "none", h / 2, t["outline"], 1)]
    tw = len(label) * 14 * FS + (28 if ic else 0)
    sx = x + (w - tw) / 2
    if ic:
        out.append(icon(ic, sx, y + h / 2 - 10, 20, t["primary"], 2))
        sx += 28
    out.append(text(sx, y + h / 2 + 5, label, 14, t["primary"], 600))
    return "".join(out)


def switch(t, x, y, on=False):
    """M3 switch, 52×32; x,y is its top left."""
    if on:
        return rect(x, y, 52, 32, t["primary"], 16) + f'<circle cx="{x + 36}" cy="{y + 16}" r="12" fill="{t["onPrimary"]}"/>'
    return (rect(x + 1, y + 1, 50, 30, t["surfaceContainerHighest"], 15, t["outline"], 2)
            + f'<circle cx="{x + 16}" cy="{y + 16}" r="8" fill="{t["outline"]}"/>')


def orange_box(t, x, y, w, msg):
    """Free Up Space's 'nothing found' box: orange at 0.1, radius 8, Icons.info in orange, bodyMedium."""
    body, by = para(x + 48, y + 26, msg, w - 60, 14, t["onSurface"], 400, 20)
    h = by - y + 20
    return rect(x, y, w, h, "rgba(255,152,0,0.12)", 8) + icon("orange_info", x + 12, y + 12, 24, "#FF9800", 2) + body, y + h


def step_circle(t, cx, cy, n, state):
    """Stepper circle, as Free Up Space styles it: complete = primary with a check, current = onSurface 0.6,
    disabled = onSurface 0.38."""
    if state == "complete":
        return (f'<circle cx="{cx}" cy="{cy}" r="12" fill="{t["primary"]}"/>'
                + icon("check", cx - 8, cy - 8, 16, t["onPrimary"], 2.6))
    op = .6 if state == "current" else .38
    return (f'<circle cx="{cx}" cy="{cy}" r="12" fill="{t["onSurface"]}" opacity="{op}"/>'
            + text(cx, cy + 4.5, str(n), 12, t["surface"], 600, "middle"))


def step_title(t, x, y, label, state, sub=None, sub_color=None):
    col = {"complete": t["primary"], "current": t["onSurface"]}.get(state, t["onSurface"])
    op = .38 if state == "disabled" else None
    out = [text(x, y, label, 18, col, 600, opacity=op)]
    if sub:
        out.append(text(x, y + 22, sub, 14, sub_color or t["primary"], 500))
    return "".join(out)


INTRO = ("Find the photos and videos on the server that aren't on this phone, and download the ones you choose "
         "into DCIM/Immich2, in a folder for each server album. Your copies on the server stay as they are.")
NOTES = [
    "The first scan fingerprints every photo on this phone and can take some minutes.",
    "Not included: trash, locked folder, partners, others' shared albums, external libraries.",
    "A photo in several albums is saved once, in the first one.",
    "Photos on a missing SD card or only in the cloud are listed as missing.",
]


def intro_box(t, y):
    """Free Up Space's intro box: surfaceContainerLow, radius 12, primary border at 0.25, bodyMedium, 16 padding."""
    body, by = para(32, y + 16 + 15, INTRO, W - 64, 14, t["onSurface"], 400, 20)
    h = by - (y + 16) + 22
    return (rect(16, y, W - 32, h, t["surfaceContainerLow"], 12, t["primary"], 1, 'stroke-opacity=".25"') + body,
            y + h)


def page(t, step1, step2, s1_sub=None, s1_sub_color=None, content1=None, content2=None):
    """The Server → phone settings page: app bar, intro box, then a Stepper (Scan, Download) like Free Up Space's.
    content1/content2: callables (y) -> (svg, bottom) for the open step."""
    out = [sub_app_bar(t, "Server → phone")]
    box, y = intro_box(t, 104)
    out.append(box)
    cx = 36
    y1 = y + 32
    out.append(step_circle(t, cx, y1, 1, step1))
    out.append(step_title(t, 60, y1 + 6, "Scan", step1, s1_sub, s1_sub_color))
    y = y1 + (36 if s1_sub else 22)
    line_top = y1 + 18
    if content1:
        svg, y = content1(y + 8)
        out.append(svg)
    y2 = y + 32
    out.append(rect(cx - .5, line_top, 1, y2 - 18 - line_top, t["outlineVariant"]))
    out.append(step_circle(t, cx, y2, 2, step2))
    out.append(step_title(t, 60, y2 + 6, "Download", step2))
    y = y2 + 22
    if content2:
        svg, y = content2(y + 8)
        out.append(svg)
    return "".join(out)


def notes_and_switch(t, y, archived=False):
    out = []
    for n in NOTES:
        svg, by = para(60, y + 14, n, W - 60 - 24, 14, t["onSurface"], 400, 20, opacity=.84)
        out.append(svg)
        y = by + 12
    # SettingsSwitchListTile (dense, padding 20, bodyLarge w500); here inside the step, aligned to its text
    out.append(text(60, y + 30, "Include archived", 16, t["onSurface"], 500))
    out.append(switch(t, W - 24 - 52, y + 10, archived))
    return "".join(out), y + 52


def content_scan(t, button="Scan", ic="search", extra=None):
    def f(y):
        svg, y = notes_and_switch(t, y)
        out = [svg]
        if extra:
            s, y = extra(y + 12)
            out.append(s)
        out.append(elevated(t, 60, y + 12, W - 60 - 24, button, ic))
        return "".join(out), y + 60
    return f


def spinner(t, cx, cy, r, sw=3, color=None, frac=.7):
    color = color or t["primary"]
    a = 2 * math.pi * frac
    ex, ey = cx + r * math.sin(a), cy - r * math.cos(a)
    return (f'<path d="M{cx} {cy - r} A{r} {r} 0 1 1 {ex:.2f} {ey:.2f}" fill="none" stroke="{color}" '
            f'stroke-width="{sw}" stroke-linecap="round"/>')


def content_scanning(t):
    def f(y):
        svg, y = notes_and_switch(t, y)
        out = [svg, spinner(t, W / 2 + 18, y + 30, 14, 3)]
        line, by = para(W / 2 + 18, y + 70, "Fingerprinting: 1,240 of 5,300", W - 84, 14,
                        t["onSurface"], 400, 20, opacity=.84, anchor="middle")
        out.append(line)
        out.append(text(W / 2 + 18, by + 34, "Cancel", 14, t["primary"], 600, "middle"))
        return "".join(out), by + 44
    return f


def content_download(t, warnings=()):
    def f(y):
        out = []
        svg, by = para(60, y + 14, "Open the list, select the photos and videos you want and tap Download.",
                       W - 84, 14, t["onSurface"], 400, 20, opacity=.84)
        out.append(svg)
        y = by + 16
        for w in warnings:
            box, y = orange_box(t, 60, y, W - 84, w)
            out.append(box)
            y += 12
        out.append(outlined(t, 60, y, W - 84, "Preview", "preview"))
        return "".join(out), y + 48
    return f


# ------------------------------------------------------------ the timeline grid (CleanupPreview's Timeline)

COLS, GAP = 4, 2
TW = (W - (COLS - 1) * GAP) / COLS


def tl_tile(t, x, y, i, sel=None, badge=None):
    """Upstream ThumbnailTile: cloud_outlined at bottom right (server only); selected: tile fill, image inset 6,
    radius 15, check_circle_rounded top left."""
    w = TW
    out = []
    ins = 0
    if sel:
        out.append(rect(x, y, w, w, t["tileSel"]))
        ins = 6
        out.append(thumb(x + ins, y + ins, w - 2 * ins, w - 2 * ins, i, rx=15))
    else:
        out.append(thumb(x, y, w, w, i))
    out.append(icon("cloud_outlined", x + w - 10 - 16 - ins, y + w - 6 - 16 - ins, 16, "#fff", 2.2))
    if badge:
        out.append(shadow_text(x + w - 10 - 16 - 3 - ins, y + 6 + 13 + ins, badge, 12, 700))
        out.append(icon("play_circle", x + w - 10 - 16 - ins, y + 6 + ins, 16, "#fff", 2))
    if sel is True:
        out.append(f'<circle cx="{x + 3 + 12}" cy="{y + 3 + 12}" r="12" fill="{t["tileSel"]}"/>')
        out.append(icon("check_filled", x + 3, y + 3, 24, t["primary"], 2.4))
    return "".join(out)


def day_header(t, y, label, state):
    """Day header (labelLarge 15) with the bulk-select button at the right: check_circle_outline_rounded 26 in
    onSurfaceSecondary, or check_circle_rounded in primary when the whole day is selected."""
    out = [text(12, y + 41, label, 15, t["onSurface"], 500)]
    cx, cy = W - 36, y + 35
    if state == "all":
        out.append(icon("check_filled", cx - 13, cy - 13, 26, t["primary"], 2.4))
    else:
        out.append(icon("check_circle_ok", cx - 13, cy - 13, 26, t["onSurface"], 1.8, opacity=.55))
    return "".join(out)


DAYS = [("Fri, Nov 6, 2026", 4, (None, "0:42", None, None)), ("Thu, Nov 5, 2026", 3, (None, None, "2:15")),
        ("Mon, Nov 2, 2026", 8, (None,) * 3 + ("0:08",) + (None,) * 4), ("Sat, Oct 31, 2026", 5, (None,) * 5),
        ("Fri, Oct 30, 2026", 6, (None,) * 6)]


def timeline(t, y0, selected=(), bottom=891, hidden=()):
    """selected: set of (day index, item index); a day with every item selected gets the filled header button."""
    out = [text(12, y0 + 58, "November", 24, t["onSurface"], 500)]
    y = y0 + 70
    i = 0
    for d, (label, n, badges) in enumerate(DAYS):
        if y > bottom:
            break
        keep = [k for k in range(n) if (d, k) not in hidden]
        if not keep:
            i += n
            continue
        if label.startswith("Sat, Oct"):
            out.append(text(12, y + 58, "October", 24, t["onSurface"], 500))
            y += 70
        allsel = all((d, k) in selected for k in range(n))
        out.append(day_header(t, y, label, "all" if allsel and n else "none"))
        y += 69
        for pos, k in enumerate(keep):
            r, c = divmod(pos, COLS)
            sel = True if (d, k) in selected else (False if selected else None)
            out.append(tl_tile(t, c * (TW + GAP), y + r * (TW + GAP), i + k, sel,
                               badges[k] if k < len(badges) else None))
        i += n
        y += ((len(keep) + COLS - 1) // COLS) * (TW + GAP)
    return "".join(out)


def preview_page(t, count, selected=(), sheet=False, fab=None, toast=None, hidden=()):
    out = [rect(0, 0, W, H, t["surface"]), timeline(t, 96, selected, hidden=hidden)]
    if selected:
        out.append(rect(0, 0, W, 96, t["surface"]))
    else:
        out.append(sub_app_bar(t, f"Not on this phone ({count})", center=True))
    if selected:
        # MultiSelectStatusButton: primary pill at top left (left 25), ✕ and the count in titleMedium
        n = len(selected)
        label = str(n)
        pw = 24 + 24 + 8 + len(label) * 10 + 20
        out.append(f'<rect x="25" y="{40 + 6}" width="{pw}" height="44" rx="22" fill="{t["primary"]}"/>')
        out.append(icon("close", 25 + 18, 40 + 6 + 10, 24, t["onPrimary"], 2.4))
        out.append(text(25 + 18 + 24 + 8, 40 + 6 + 29, label, 18, t["onPrimary"], 600))
    if sheet:
        out.append(bottom_sheet(t))
    if fab:
        out.append(download_fab(t, fab))
    if toast:
        out.append(immich_toast(t, *toast))
    return "".join(out)


def bottom_sheet(t):
    """BaseBottomSheet at its minimum (0.23 of the screen): surfaceContainer card, top radius 18, drag handle,
    the action row (ImmichColumnButton: 24 icon, 8 gap, label 14/w500) and a divider."""
    top = round(H * (1 - .23))
    out = [f'<path d="M0 {top + 18} A18 18 0 0 1 18 {top} H{W - 18} A18 18 0 0 1 {W} {top + 18} V{H} H0z" '
           f'fill="{t["surfaceContainer"]}" filter="url(#sh)"/>',
           rect(W / 2 - 16, top + 16, 32, 6, t["outlineVariant"], 3)]
    bx, by = 16, top + 38
    out.append(icon("download", bx + 45 - 12, by + 12, 24, t["onSurface"], 2))
    out.append(text(bx + 45, by + 12 + 24 + 8 + 14, "Download", 14, t["onSurface"], 500, "middle"))
    out.append(rect(16, by + 76, W - 32, 1, t["outlineVariant"]))
    return "".join(out)


def download_fab(t, state):
    """DownloadStatusFloatingButton, bottom right: radius 20, 1 dp outlineVariant border, surfaceBright (light) or
    surfaceContainer (dark), Badge.count in primary."""
    x, y = W - 16 - 56, 891 - 16 - 56
    bg = t["surfaceContainer"] if t["dark"] else t["surface"]
    out = [f'<rect x="{x}" y="{y + 2}" width="56" height="56" rx="20" fill="#000" opacity=".15"/>',
           rect(x, y, 56, 56, bg, 20, t["outlineVariant"], 1)]
    cx, cy = x + 28, y + 28
    if state == "running":
        out.append(spinner(t, cx, cy, 15.5, 2, frac=.75))
        out.append(icon("downloading", cx - 14, cy - 14, 28, t["primary"], 2.2))
        count = "10"
    else:
        out.append(icon("download_done", cx - 14, cy - 14, 28, "#81C784" if t["dark"] else "#66BB6A", 2.4))
        count = "10"
    out.append(f'<circle cx="{x + 52}" cy="{y + 4}" r="10" fill="{t["primary"]}"/>')
    out.append(text(x + 52, y + 8.5, count, 11, t["onPrimary"], 600, "middle"))
    return "".join(out)


def immich_toast(t, kind, msg):
    """ImmichToast: 300 wide, centred, 150 dp above the bottom edge, surfaceContainer, radius 16, 1 dp outline at
    0.5, icon + 12 + text 14/w600."""
    col = {"success": "#4E8C7C", "error": "#F0A29C", "info": t["primary"]}[kind]
    tcol = {"error": "#DC3055", "success": "#4E8C7C"}.get(kind, t["onSurface"])
    ic = {"success": "check_filled", "error": "error_outline", "info": "info"}[kind]
    lines = wrap(msg, 300 - 48 - 36, 14)
    h = 24 + 20 * len(lines)
    x, y = (W - 300) / 2, H - 150 - h
    out = [f'<rect x="{x}" y="{y + 2}" width="300" height="{h}" rx="16" fill="#000" opacity=".12"/>',
           rect(x, y, 300, h, t["surfaceContainer"], 16, t["outline"], 1, 'stroke-opacity=".5"'),
           icon(ic, x + 24, y + h / 2 - 12, 24, col, 2)]
    for k, ln in enumerate(lines):
        out.append(text(x + 24 + 36, y + 12 + 15 + k * 20, ln, 14, tcol, 600))
    return "".join(out)


def wordmark(t, x, y, h, kind):
    """Upstream's wordmark image (design/immich-<kind>-<theme>.png) followed by Immich2Mark, the ² at the letters'
    top (mobile/lib/widgets/common/immich2_mark.dart)."""
    theme = "dark" if t["dark"] else "light"
    ratio = 3038 / 742 if kind == "logo-inline" else 2587 / 645
    w = h * ratio
    mark = "#ACCBFA" if t["dark"] else "#4251B0"
    return (f'<image href="immich-{kind}-{theme}.png" x="{x}" y="{y}" width="{w:.1f}" height="{h}"/>'
            + text(x + w + 1, y + h * .62, "²", h * .75, mark, 700))


# ------------------------------------------------------------ states

def st_settings(t):
    out = [rect(0, 0, W, 96, t["surface"]), icon("arrow_back", 16, 60, 24, t["primary"], 2),
           text(72, 79, "Settings", 20, t["primary"], 600)]
    cards = [("build", "Advanced", "Advanced user's settings"),
             ("image", "Asset Viewer", "Manage your gallery viewer settings"),
             ("cloudup", "Backup", "Manage upload settings"),
             ("brush", "Free Up Space", "Free up device storage"),
             ("cloud_download", "Server → phone", "Download what's only on the server"),
             ("language", "Language", "Change the app's language"),
             ("wifi", "Networking", "Manage the server endpoint settings"),
             ("bell", "Notifications", "Adjust your notification preferences"),
             ("interests", "Preferences", "Manage the app's preferences"),
             ("mosaic", "Photo Grid", "Photo grid layout settings")]
    y = 120
    for ic, title, sub in cards:
        out.append(rect(16, y, W - 32, 72, t["surfaceContainer"], 16))
        out.append(rect(32, y + 8, 56, 56, "rgba(0,0,0,0.26)" if t["dark"] else "rgba(255,255,255,0.39)", 16))
        out.append(icon(ic, 48, y + 24, 24, t["primary"], 2))
        out.append(text(104, y + 32, title, 18, t["primary"], 600))
        out.append(text(104, y + 53, sub, 14, t["onSurface"], 400))
        y += 80
    return "".join(out)


def st_account(t):
    """Upstream's account dialog (ImmichAppBarDialog) over the timeline; the new row sits after Free Up Space."""
    out = [rect(0, 0, W, H, t["surface"]), timeline(t, 96), rect(0, 0, W, 96, t["surface"]),
           wordmark(t, 20, 56, 30, "logo-inline"), rect(0, 0, W, H, t["scrim"])]
    x, y, w = 16, 40, W - 32
    dlg_bg = t["surfaceContainerHigh"]
    rows = [("logs", "App Logs"), ("brush", "Free Up Space"), ("cloud_download", "Server → phone"),
            ("settings", "Settings"), ("logout", "Sign Out")]
    h = 56 + 246 + 8 + len(rows) * 48 + 50
    out.append(rect(x, y, w, h, dlg_bg, 20))
    out.append(icon("close", x + 8 + 14, y + 18, 20, t["onSurfaceVariant"], 2))
    out.append(wordmark(t, W / 2 - 34, y + 20, 16, "text"))
    bx, by = x + 12, y + 56
    out.append(rect(bx, by, w - 24, 246, t["surface"], 10))
    # profile
    out.append(f'<circle cx="{bx + 38}" cy="{by + 38}" r="22" fill="{t["avatar"]}"/>')
    out.append(text(bx + 38, by + 44, "T", 18, "#fff", 600, "middle"))
    out.append(text(bx + 76, by + 34, "Test User", 18, t["primary"], 500))
    out.append(text(bx + 76, by + 54, "test@example.com", 12, t["onSurface"], 400, opacity=.7))
    out.append(rect(bx, by + 78, w - 24, 4, t["surfaceContainer"]))
    out.append(text(bx + 16, by + 106, "Server Storage", 14, t["onSurface"], 500))
    out.append(rect(bx + 16, by + 118, w - 56, 10, t["primary"], 5, extra='opacity=".2"'))
    out.append(rect(bx + 16, by + 118, (w - 56) * .32, 10, t["primary"], 5))
    out.append(text(bx + 16, by + 148, "52.1 GiB of 160 GiB used", 12, t["onSurface"], 400))
    out.append(rect(bx, by + 162, w - 24, 4, t["surfaceContainer"]))
    for k, (a, b) in enumerate([("App Version", "3.4.2"), ("Server Version", "3.4.2")]):
        out.append(text(bx + 16, by + 192 + k * 26, a, 12, t["primary"], 500))
        out.append(text(bx + w - 40, by + 192 + k * 26, b, 12, t["onSurface"], 400, "end"))
    ry = by + 246 + 8
    for ic, label in rows:
        new = label == "Server → phone"
        out.append(icon(ic, x + 30, ry + 14, 20, t["onSurface"], 2))
        out.append(text(x + 30 + 40 + 16, ry + 29, label, 14, t["onSurface"], 500))
        ry += 48
    out.append(text(W / 2, ry + 24, "Documentation  •  GitHub  •  Licenses", 12, t["onSurface"], 400, "middle"))
    return "".join(out)


def st_page(t):
    return page(t, "current", "disabled", content1=content_scan(t))


def st_scanning(t):
    return page(t, "current", "disabled", "Scanning", t["onSurface"], content1=content_scanning(t))


def st_result(t):
    return page(t, "complete", "current", "Found 134 assets (2.3 GB)", content2=content_download(t))


def st_preview(t):
    return preview_page(t, 134)


SEL = {(0, 0), (0, 1), (0, 2), (0, 3), (1, 1), (2, 0), (2, 1), (2, 4), (2, 5), (2, 6)}


def st_selecting(t):
    return preview_page(t, 134, SEL, sheet=True)


def st_downloading(t):
    return preview_page(t, 134, fab="running")


def st_download_info(t):
    out = [rect(0, 0, W, H, t["surface"]), sub_app_bar(t, "Download", center=True)]
    rows = [("Downloading", "PXL_20261106_091512.jpg", .62, False), ("Downloading", "PXL_20261106_091840.mp4", .18, False),
            ("Download paused", "PXL_20261106_101203.jpg", .0, False),
            ("Waiting to retry", "PXL_20261105_174455.jpg", .35, False),
            ("Download failed", "PXL_20261102_120019.jpg", .0, False),
            ("Download complete", "PXL_20261102_115930.jpg", 1, True),
            ("Download complete", "PXL_20261102_115802.jpg", 1, True)]
    y = 100
    for status, name, p, done in rows:
        out.append(f'<rect x="16" y="{y + 1.5}" width="{W - 32}" height="92" rx="16" fill="#000" opacity=".08"/>')
        out.append(rect(16, y, W - 32, 92, t["surfaceContainerLow"], 16))
        out.append(icon("video_file", 32, y + 34, 24, t["onSurfaceVariant"], 1.8))
        out.append(text(72, y + 30, status, 14, t["onSurface"], 500))
        out.append(text(72, y + 50, name, 12, t["onSurface"], 500))
        bw = W - 32 - 72 - 56 - 40
        out.append(rect(72, y + 60, bw, 8, t["primary"], 4, extra='opacity=".2"'))
        if p:
            out.append(rect(72, y + 60, bw * p, 8, t["primary"], 4))
        out.append(text(72 + bw + 8, y + 68, f"{round(p * 100)}%", 11, t["onSurface"], 500))
        bx, byy = W - 16 - 16 - 40, y + 26
        if done:
            out.append(icon("download_done", bx + 8, byy + 8, 24, t["primary"], 2.2))
        else:
            out.append(f'<circle cx="{bx + 20}" cy="{byy + 20}" r="20" fill="{t["error"]}" opacity=".78"/>')
            out.append(icon("close", bx + 8, byy + 8, 24, t["onPrimary"] if not t["dark"] else "#690005", 2.2))
        y += 100
    out.append(rect(0, 815, W, 76, t["surface"]))
    out.append(rect(0, 815, W, 1, t["outlineVariant"]))
    out.append(outlined(t, W - 16 - 100, 815 + 18, 100, "Clear all", h=40))
    return "".join(out)


def st_done(t):
    return preview_page(t, 125, fab="done", toast=("success", "9 downloaded to DCIM/Immich2, in 3 albums"),
                        hidden=SEL - {(2, 6)})


def st_nothing(t):
    def c1(y):
        out = [elevated(t, 60, y + 4, W - 84, "Rescan", "search")]
        box, by = orange_box(t, 60, y + 68, W - 84, "No assets to show")
        return "".join(out) + box, by
    return page(t, "current", "disabled", "Found 0 assets", t["onSurface"], content1=c1)


LIMITED = ("Immich² needs access to all photos and videos to compare this phone with the server. With access to "
           "selected photos only, it would list photos that are already here.")


def st_limited(t):
    def extra(y):
        return orange_box(t, 60, y, W - 84, LIMITED)
    return page(t, "current", "disabled", content1=content_scan(t, "Grant permission", None, extra))


def st_warnings(t):
    ws = ["12 photos on this phone couldn't be read (an SD card or cloud storage), so the list may show some that "
          "are already here.",
          "4 photos on this phone aren't fingerprinted yet, so the list may show some that are already here. Scan "
          "again to finish them."]
    return page(t, "complete", "current", "Found 134 assets (2.3 GB)", content2=content_download(t, ws))


def st_unreachable(t):
    body = page(t, "current", "disabled", content1=content_scan(t, "Retry", "refresh"))
    return body + immich_toast(t, "error", "Can't reach the server at photos.example.com. Check the connection "
                                           "and try again.")


def st_no_space(t):
    return preview_page(t, 134, SEL, sheet=True,
                        toast=("error", "Not enough space on this phone: 310 MB needed, 120 MB free. Free some "
                                        "space or choose fewer items."))


STATES = [
    ("1-settings", "1 · Settings: the new row after Free Up Space", st_settings),
    ("2-account", "2 · Account dialog: the new row after Free Up Space", st_account),
    ("3-page", "3 · Server → phone page, before a scan", st_page),
    ("4-scanning", "4 · Scanning", st_scanning),
    ("5-result", "5 · Scan done: result and Preview", st_result),
    ("6-preview", "6 · Preview: the missing items", st_preview),
    ("7-selecting", "7 · Selecting (day check-circle, long-press, tap)", st_selecting),
    ("8-downloading", "8 · Downloading (upstream's download button)", st_downloading),
    ("9-download-info", "9 · Download page (tap the download button)", st_download_info),
    ("10-done", "10 · Done", st_done),
    ("11-nothing-missing", "11 · Nothing missing", st_nothing),
    ("12-limited-access", "12 · Only selected photos allowed", st_limited),
    ("13-warnings", "13 · Result with warnings", st_warnings),
    ("14-unreachable", "14 · Server unreachable", st_unreachable),
    ("15-no-space", "15 · Not enough space", st_no_space),
]


def style_block():
    faces = "".join(
        f"@font-face{{font-family:GS;src:url('{FONT_DIR}/GoogleSans-{n}.ttf');font-weight:{w}}}"
        for n, w in (("Regular", 400), ("Medium", 500), ("SemiBold", 600), ("Bold", 700)))
    return (f"<style>{faces} text{{font-family:GS,Roboto,'Helvetica Neue',Arial,sans-serif}}</style>"
            '<defs><filter id="sh" x="-5%" y="-10%" width="110%" height="120%">'
            '<feDropShadow dx="0" dy="-1" stdDeviation="2" flood-opacity=".18"/></filter></defs>')


def frame_inner(theme, fn):
    t = TOKENS[theme]
    body = fn(t)
    gb = t["surfaceContainer"] if fn in (st_selecting, st_no_space) else t["surface"]
    if fn is st_account:
        gb = None
    out = rect(0, 0, W, H, t["surface"]) + body
    if gb:
        out += gesture_bar(t, gb)
    else:
        out += rect(W / 2 - 54, 902, 108, 4, t["onSurface"], 2, extra='opacity=".45"')
    return out + status_bar(t)


def write_frame(name, theme, fn):
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">'
           f'{style_block()}{frame_inner(theme, fn)}</svg>')
    out = HERE / f"server-to-phone-{name}-{theme}.svg"
    out.write_text(svg)
    return out


def write_overview(theme):
    gap, per_row, top = 24, 5, 64
    cw = W + gap
    rows = (len(STATES) + per_row - 1) // per_row
    tw, th = 24 + per_row * cw, top + rows * (H + 56) + 8
    page_bg = "#F3F3F5" if theme == "light" else "#0A0B0D"
    fg = "#222" if theme == "light" else "#ddd"
    parts = [rect(0, 0, tw, th, page_bg),
             text(24, 38, f"Immich² · Server → phone · in upstream Immich's look ({theme})", 20, fg, 600)]
    for k, (name, label, fn) in enumerate(STATES):
        r, c = divmod(k, per_row)
        ox, oy = 24 + c * cw, top + r * (H + 56) + 26
        parts.append(text(ox, oy - 10, label, 14, fg, 600))
        parts.append(f'<svg x="{ox}" y="{oy}" width="{W}" height="{H}" viewBox="0 0 {W} {H}">'
                     f'{frame_inner(theme, fn)}</svg>')
        parts.append(rect(ox - .5, oy - .5, W + 1, H + 1, "none", 0, "#888", 1))
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{tw}" height="{th}" viewBox="0 0 {tw} {th}">'
           f'{style_block()}{"".join(parts)}</svg>')
    out = HERE / f"server-to-phone-overview-{theme}.svg"
    out.write_text(svg)
    return out, tw, th


if __name__ == "__main__":
    for theme in ("light", "dark"):
        for name, _, fn in STATES:
            print(write_frame(name, theme, fn))
        p, tw, th = write_overview(theme)
        print(p, tw, th)
