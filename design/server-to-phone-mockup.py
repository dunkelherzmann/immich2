#!/usr/bin/env python3
"""Rough mockup of Immich²'s "Server → phone" screen (SPECIFICATION.md §3).

Writes one SVG per state and theme (server-to-phone-<state>-<light|dark>.svg, 412×915 dp) and an annotated
overview per theme (server-to-phone-overview-<theme>.svg) whose numbered tags are the rows of references.md.
Arrangement and proportions only; colours are upstream's Material 3 tokens (ColorScheme.fromSeed of #4150AF /
#ACCBFA with primary overridden, mobile/lib/theme/color_scheme.dart). Thumbnails are abstract shapes.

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


def tile(t, x, y, w, i, sel=None, badge=None, ring=None, edited=False):
    """sel: None (no circle), False (empty circle: tap to select), True (selected)."""
    out = []
    if sel:
        out.append(rect(x, y, w, w, t["tileSel"]))
        out.append(thumb(x + 7, y + 7, w - 14, w - 14, i, rx=10))
    else:
        out.append(thumb(x, y, w, w, i))
    ins = 7 if sel else 0   # a selected tile's image is inset: keep its badges inside the image
    if badge == "video":
        out.append(shadow_text(x + w - 8 - ins, y + 19 + ins, "0:42"))
    elif badge == "video2":
        out.append(shadow_text(x + w - 8 - ins, y + 19 + ins, "2:15"))
    elif badge == "live":
        out.append(icon("live", x + w - 25 - ins, y + 6 + ins, 18, "#fff", 1.9))
    if edited:
        out.append(f'<circle cx="{x + w - 17 - ins}" cy="{y + w - 17 - ins}" r="10" fill="rgba(0,0,0,.35)"/>')
        out.append(icon("edit", x + w - 24 - ins, y + w - 24 - ins, 14, "#fff", 2))
    if badge == "differs":   # saved, but the file differs from the server's copy
        out.append(f'<circle cx="{x + w - 17}" cy="{y + w - 17}" r="11" fill="#F9A825"/>')
        out.append(icon("warn", x + w - 25, y + w - 26, 16, "#3E2700", 2.2))
    if sel is True:
        out.append(f'<circle cx="{x + 17}" cy="{y + 17}" r="11" fill="{t["primary"]}" stroke="#fff" stroke-width="1.5"/>')
        out.append(icon("check", x + 10, y + 10, 14, t["onPrimary"], 2.6))
    elif sel is False:
        out.append(f'<circle cx="{x + 15}" cy="{y + 15}" r="9.5" fill="rgba(0,0,0,.12)" stroke="#fff" stroke-width="1.8"/>')
    if ring is not None:
        cx, cy, r = x + w / 2, y + w / 2, 17
        out.append(rect(x, y, w, w, "rgba(0,0,0,.38)"))
        out.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="rgba(255,255,255,.35)" stroke-width="3.5"/>')
        if ring == "done":
            out.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="#fff" stroke-width="3.5"/>')
            out.append(icon("check", cx - 9, cy - 9, 18, "#fff", 2.6))
        elif ring == "paused":
            out.append(icon("pause", cx - 8, cy - 8, 16, "#fff", 2.4))
        elif ring == "retrying":
            out.append(icon("retry", cx - 9, cy - 9, 18, "#fff", 2.4))
        elif ring == "failed":
            out.append(f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="#BA1A1A" stroke="#fff" stroke-width="2"/>')
            out.append(text(cx, cy + 7, "!", 20, "#fff", 700, "middle"))
        elif ring > 0:
            a = 2 * math.pi * ring
            ex, ey = cx + r * math.sin(a), cy - r * math.cos(a)
            large = 1 if ring > .5 else 0
            out.append(f'<path d="M{cx} {cy - r} A{r} {r} 0 {large} 1 {ex:.2f} {ey:.2f}" fill="none" stroke="#fff" stroke-width="3.5" stroke-linecap="round"/>')
    return "".join(out)


GAP = 3
TW = (W - 3 * GAP) / 4


def grid(t, y, items):
    out = []
    for k, it in enumerate(items):
        r, c = divmod(k, 4)
        out.append(tile(t, c * (TW + GAP), y + r * (TW + GAP), TW, **it))
    rows = (len(items) + 3) // 4
    return "".join(out), y + rows * (TW + GAP)


def month_header(t, y, label, state):
    """state: 'all' (every item of the month selected), 'some', 'none', None (no select button)."""
    out = [text(16, y + 30, label, 20, t["onSurface"], 500)]
    cx, cy = W - 28, y + 23
    if state == "all":
        out.append(f'<circle cx="{cx}" cy="{cy}" r="11" fill="{t["primary"]}"/>')
        out.append(icon("check", cx - 7, cy - 7, 14, t["onPrimary"], 2.6))
    elif state is not None:
        out.append(icon("checkcircle", cx - 13, cy - 13, 26, t["onSurfaceVariant"], 1.7))
    return "".join(out)


# ------------------------------------------------------------ chrome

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


def app_bar(t, title, actions=(), back=True, disabled=(), tonal=True):
    """Upstream's app bar (runtime/19-backup-page.png): ‹ chevron, centred title and icons in primary.
    On Immich²'s own screen the bar is tonal (surfaceContainer, as M3's scrolled bar) so it stands apart."""
    out = [rect(0, 0, W, 96, t["surfaceContainer"] if tonal else t["surface"])]
    if back:
        out.append(icon("back", 12, 52, 26, t["primary"], 2.2))
    out.append(text(W / 2, 72, title, 22, t["primary"], 500, "middle"))
    x = W - 16 - 24
    for a in reversed(actions):
        out.append(icon(a, x, 52, 24, t["onSurface"] if a in disabled else t["primary"], 2,
                        opacity=.38 if a in disabled else None))
        x -= 48
    return "".join(out)


def bottom_row(t, left=None, download=None):
    """The screen's bottom button row: what's chosen, Download, and ☰ in the last slot."""
    y = 811
    out = [rect(0, y, W, 80, t["surfaceContainer"])]
    if left:
        out.append(text(16, y + 45, left, 16, t["onSurface"] if download == "on" else t["onSurfaceVariant"], 500))
    if download:
        bx, bw = 236, 120
        if download == "on":
            out.append(rect(bx, y + 20, bw, 40, t["primary"], 20))
            out.append(icon("download", bx + 16, y + 30, 20, t["onPrimary"], 2))
            out.append(text(bx + 44, y + 45, "Download", 14, t["onPrimary"], 500))
        else:
            out.append(rect(bx, y + 20, bw, 40, t["onSurface"], 20, extra='opacity=".12"'))
            out.append(icon("download", bx + 16, y + 30, 20, t["onSurface"], 2, opacity=.38))
            out.append(text(bx + 44, y + 45, "Download", 14, t["onSurface"], 500, opacity=.38))
    out.append(icon("menu", W - 16 - 24, y + 28, 24, t["onSurface"]))
    return "".join(out)


def gesture_bar(t, fill=None):
    out = [rect(0, 891, W, 24, fill or t["surfaceContainer"])]
    out.append(rect(W / 2 - 54, 902, 108, 4, t["onSurface"], 2, extra='opacity=".45"'))
    return "".join(out)


def _label_width(label, size=14):
    return len(label) * size * .52


def filled_button(t, x, y, w, label, ic=None, h=40, tonal=False):
    bg, fg = (t["secondaryContainer"], t["onSecondaryContainer"]) if tonal else (t["primary"], t["onPrimary"])
    out = [rect(x, y, w, h, bg, h / 2)]
    if ic:
        tw = _label_width(label) + 28
        sx = x + (w - tw) / 2
        out.append(icon(ic, sx, y + (h - 20) / 2, 20, fg, 2))
        out.append(text(sx + 28, y + h / 2 + 5, label, 14, fg, 500))
    else:
        out.append(text(x + w / 2, y + h / 2 + 5, label, 14, fg, 500, "middle"))
    return "".join(out)


def outlined_button(t, x, y, w, label, ic=None, h=40):
    out = [rect(x + .5, y + .5, w - 1, h - 1, "none", h / 2, t["outline"], 1)]
    if ic:
        tw = _label_width(label) + 28
        sx = x + (w - tw) / 2
        out.append(icon(ic, sx, y + (h - 20) / 2, 20, t["primary"], 2))
        out.append(text(sx + 28, y + h / 2 + 5, label, 14, t["primary"], 500))
    else:
        out.append(text(x + w / 2, y + h / 2 + 5, label, 14, t["primary"], 500, "middle"))
    return "".join(out)


def text_button(t, x, y, label, color=None, anchor="start"):
    return text(x, y, label, 14, color or t["primary"], 500, anchor)


def chips(t, y, selected="All"):
    out, x = [], 16
    for label in ("All", "Photos", "Videos", "Album"):
        on = label == selected
        w = _label_width(label) + 32 + (20 if on else 0) + (20 if label == "Album" else 0)
        out.append(rect(x, y, w, 32, t["secondaryContainer"] if on else t["surface"], 8,
                        None if on else t["outlineVariant"]))
        tx = x + 16
        if on:
            out.append(icon("check", x + 10, y + 7, 18, t["onSecondaryContainer"], 2.2))
            tx += 20
        out.append(text(tx, y + 21, label, 14, t["onSecondaryContainer"] if on else t["onSurfaceVariant"], 500))
        if label == "Album":
            out.append(icon("chevdown", x + w - 28, y + 7, 18, t["onSurfaceVariant"], 2))
        x += w + 8
    return "".join(out)


def summary(t, y, line1, line2, line3):
    out = [text(16, y + 24, line1, 16, t["onSurface"], 600),
           text(16, y + 46, line2, 14, t["onSurfaceVariant"]),
           text(16, y + 66, line3, 12, t["onSurfaceVariant"])]
    out.append(icon("info", W - 40, y + 8, 24, t["onSurfaceVariant"]))
    return "".join(out)


# ------------------------------------------------------------ states

def list_items(selected_nov=(0, 2, 3, 5, 6), sel_dec=True, select_mode=True):
    dec = []
    for k in range(6):
        dec.append(dict(i=k, sel=(True if sel_dec else False) if select_mode else None,
                        badge={1: "video", 4: "live"}.get(k), edited=(k == 3)))
    nov = []
    for k in range(12):
        s = (k in selected_nov) if select_mode else None
        nov.append(dict(i=k + 6, sel=s, badge={2: "video2", 7: "live"}.get(k)))
    return dec, nov


def state_empty(t):
    o = [app_bar(t, "Server → phone")]   # its own Check now button is the only one here
    a = [(64, 3), (64, 4)]
    cy = 300
    o.append(f'<circle cx="{W / 2}" cy="{cy}" r="72" fill="{t["primaryContainer"]}"/>')
    o.append(icon("s2p", W / 2 - 44, cy - 44, 88, t["onPrimaryContainer"], 1.3))
    o.append(text(W / 2, cy + 126, "Photos only on the server", 24, t["onSurface"], 500, "middle"))
    for k, line in enumerate(("Immich² compares the server's photos and",
                              "videos with every photo on this phone and",
                              "lists the ones missing here. You choose",
                              "what to download.")):
        o.append(text(W / 2, cy + 160 + k * 22, line, 15, t["onSurfaceVariant"], 400, "middle"))
    o.append(filled_button(t, W / 2 - 84, cy + 258, 168, "Check now", "refresh", 48))
    o.append(text(W / 2, cy + 330, "The first check takes some minutes.", 13, t["onSurfaceVariant"], 400, "middle"))
    o.append(icon("info", W / 2 - 98, cy + 358, 18, t["primary"], 2))
    o.append(text_button(t, W / 2 - 74, cy + 372, "What the check leaves out"))
    a += [(cy, 6), (cy + 170, 21), (cy + 282, 6), (cy + 326, 29), (cy + 367, 5)]
    o.append(bottom_row(t))
    a += [(851, 14)]
    return o, a, "wifi"


def step(t, y, n, state, title, sub=None, last=False):
    out = []
    cx = 36
    if state == "done":
        out.append(f'<circle cx="{cx}" cy="{y + 12}" r="12" fill="{t["primary"]}"/>')
        out.append(icon("check", cx - 8, y + 4, 16, t["onPrimary"], 2.6))
    elif state == "active":
        out.append(f'<circle cx="{cx}" cy="{y + 12}" r="12" fill="none" stroke="{t["primary"]}" stroke-width="2.5" stroke-dasharray="44 32" transform="rotate(-60 {cx} {y + 12})"/>')
        out.append(text(cx, y + 17, str(n), 13, t["primary"], 600, "middle"))
    else:
        out.append(f'<circle cx="{cx}" cy="{y + 12}" r="12" fill="{t["surfaceContainerHighest"]}"/>')
        out.append(text(cx, y + 17, str(n), 13, t["onSurfaceVariant"], 600, "middle"))
    out.append(text(64, y + 17, title, 16, t["onSurface"], 500 if state == "active" else 400))
    if sub:
        out.append(text(64, y + 39, sub, 13, t["onSurfaceVariant"]))
    if not last:
        out.append(rect(cx - 1, y + 30, 2, 40, t["outlineVariant"]))
    return "".join(out)


def state_checking(t):
    o = [app_bar(t, "Server → phone", ("refresh",), disabled=("refresh",))]
    a = [(64, 3)]
    o.append(text(16, 136, "Checking the server and this phone", 20, t["onSurface"], 500))
    y = 166
    o.append(step(t, y, 1, "done", "Synced with the server", "41,822 photos and videos on the server"))
    o.append(step(t, y + 76, 2, "done", "Read this phone's gallery", "5,300 photos and videos on this phone"))
    o.append(step(t, y + 152, 3, "active", "Fingerprinting photos on this phone", "1,240 of 5,300", last=True))
    by = y + 152 + 54
    o.append(rect(64, by, W - 80, 4, t["secondaryContainer"], 2))
    o.append(rect(64, by, (W - 80) * 1240 / 5300, 4, t["primary"], 2))
    for k, line in enumerate(("It looks at every folder on this phone, not only",
                              "the backed-up ones. The first check takes some",
                              "minutes and uses battery; later checks only look",
                              "at new photos.")):
        o.append(text(64, by + 30 + k * 19, line, 13, t["onSurfaceVariant"]))
    a += [(178, 7), (330, 7), (by + 40, 29)]
    o.append(outlined_button(t, 64, by + 124, W - 80, "Cancel"))
    a += [(by + 144, 7)]
    o.append(bottom_row(t))
    a += [(851, 14)]
    return o, a, "wifi"


def list_body(t, y0, sel_dec=True, select_mode=True, nov_sel=(0, 2, 3, 5, 6), rings=None):
    dec, nov = list_items(nov_sel, sel_dec, select_mode)
    if rings:
        for idx, r in rings.items():
            (dec[idx] if idx < 6 else nov[idx - 6])["ring"] = r
    hs = ("all" if sel_dec else "none") if select_mode else None
    out = [month_header(t, y0, "December 2026", hs)]
    g, y = grid(t, y0 + 46, dec)
    out.append(g)
    out.append(month_header(t, y + 4, "November 2026", "some" if select_mode else None))
    g, _ = grid(t, y + 50, nov)
    out.append(g)
    return "".join(out), y + 4


def state_list(t):
    o = [app_bar(t, "Server → phone", ("refresh", "selectall"))]
    a = [(64, 3), (64, 4)]
    o.append(summary(t, 96, "134 on the server, not on this phone", "128 photos, 6 videos · 2.3 GB",
                     "Checked today at 07:12"))
    a += [(118, 8), (118, 5)]
    o.append(chips(t, 178))
    a += [(194, 9)]
    body, hy2 = list_body(t, 218)
    o.append(body)
    a += [(241, 10), (300, 12), (380, 11), (hy2 + 23, 10)]
    o.append(bottom_row(t, "24 selected · 310 MB", "on"))
    a += [(851, 13), (851, 14)]
    return o, a, "wifi"


def card_h(kind):
    return 118 if kind == "downloading" else 136   # a note line sits between the bar and the buttons


def progress_card(t, y, kind):
    """kind: downloading, wifi (waiting for Wi-Fi), charging (waiting for charging), paused. Card buttons have no icons."""
    h = card_h(kind)
    out = [rect(12, y, W - 24, h, t["surfaceContainerHigh"], 16)]
    head = {"downloading": ("download", t["primary"], "Downloading 3 of 24 · 41 MB of 310 MB"),
            "wifi": ("wifioff", t["onSurfaceVariant"], "Waiting for Wi-Fi · 3 of 24 downloaded"),
            "charging": ("charging", t["onSurfaceVariant"], "Waiting for charging · 3 of 24 downloaded"),
            "paused": ("pause", t["onSurfaceVariant"], "Paused · 3 of 24 downloaded")}[kind]
    out.append(icon(head[0], 28, y + 16, 22, head[1], 2))
    out.append(text(60, y + 33, head[2], 15, t["onSurface"], 500))
    out.append(rect(28, y + 50, W - 56, 4, t["secondaryContainer"], 2))
    out.append(rect(28, y + 50, (W - 56) * 41 / 310, 4, t["primary"] if kind == "downloading" else t["outline"], 2))
    note = {"wifi": "Goes on by itself on Wi-Fi.", "charging": "Goes on by itself when the phone charges.",
            "paused": "Nothing is lost: Resume goes on where it stopped."}.get(kind)
    if note:
        out.append(text(28, y + 74, note, 13, t["onSurfaceVariant"]))
    first = "Resume" if kind == "paused" else "Pause"
    by = y + h - 44
    if kind == "paused":
        out.append(filled_button(t, W - 28 - 96 - 8 - 100, by, 100, first, None, 36))
    else:
        out.append(outlined_button(t, W - 28 - 96 - 8 - 100, by, 100, first, None, 36))
    out.append(outlined_button(t, W - 28 - 96, by, 96, "Cancel", None, 36))
    return "".join(out)


DL_SUMMARY = ("134 on the server, not on this phone", "128 photos, 6 videos · 2.3 GB", "Checked today at 07:12")


def state_downloading(t, kind="downloading"):
    o = [app_bar(t, "Server → phone", ("refresh", "selectall"), disabled=("refresh", "selectall"))]
    a = [(64, 3)]
    o.append(progress_card(t, 104, kind))
    a += {"downloading": [(140, 15)], "wifi": [(140, 17)], "charging": [(140, 17)], "paused": [(140, 32)]}[kind]
    d = card_h(kind) - 118
    o.append(summary(t, 222 + d, *DL_SUMMARY))
    a += [(246 + d, 8)]
    o.append(chips(t, 304 + d))
    a += [(320 + d, 9)]
    if kind == "downloading":
        rings = {0: "done", 1: "done", 2: "done", 3: .62, 4: 0, 5: 0, 6: 0, 8: 0, 9: 0, 11: 0, 12: 0}
    elif kind == "paused":
        rings = {0: "done", 1: "done", 2: "done", 3: "paused", 4: "paused", 5: "paused", 6: "paused",
                 8: "paused", 9: "paused", 11: "paused", 12: "paused"}
    else:   # waiting: still queued, so the empty track, not the paused mark
        rings = {0: "done", 1: "done", 2: "done", 3: 0, 4: 0, 5: 0, 6: 0, 8: 0, 9: 0, 11: 0, 12: 0}
    body, _ = list_body(t, 344 + d, select_mode=False, rings=rings)
    o.append(body)
    a += [(440 + d, 16)]
    o.append(bottom_row(t))
    a += [(851, 14)]
    return o, a, "mobile" if kind == "wifi" else "wifi"


def state_wifi(t):
    return state_downloading(t, "wifi")


def state_paused(t):
    return state_downloading(t, "paused")


def state_done(t):
    o = [app_bar(t, "Server → phone", ("refresh", "selectall"))]
    a = [(64, 3)]
    y = 104
    o.append(rect(12, y, W - 24, 112, t["surfaceContainerHigh"], 16))
    o.append(icon("checkcircle", 28, y + 16, 22, t["primary"], 2))
    o.append(text(60, y + 33, "24 downloaded to DCIM/Immich2", 15, t["onSurface"], 500))
    o.append(text(60, y + 54, "In the phone's gallery as the album Immich2", 13, t["onSurfaceVariant"]))
    o.append(filled_button(t, 28, y + 66, 150, "Show in gallery", None, 36, tonal=True))
    o.append(text_button(t, W - 32, y + 89, "Remove these copies", None, "end"))
    a += [(140, 18)]
    o.append(summary(t, 222, "110 on the server, not on this phone", "106 photos, 4 videos · 2.0 GB",
                     "Checked today at 07:12"))
    o.append(chips(t, 304))
    _, nov = list_items((), False, True)
    nov = [it for k, it in enumerate(nov) if k not in (0, 2, 3, 5, 6)]   # the ones chosen in 3-list are gone
    o.append(month_header(t, 344, "November 2026", "none"))
    g, _ = grid(t, 390, nov)
    o.append(g)
    o.append(bottom_row(t, "Nothing selected", "off"))
    a += [(851, 13), (851, 14)]
    return o, a, "wifi"


def state_error(t):
    o = [app_bar(t, "Server → phone", ("refresh", "selectall"))]
    a = [(64, 3)]
    y = 104
    o.append(rect(12, y, W - 24, 132, t["errorContainer"], 16))
    o.append(icon("cloudoff", 28, y + 16, 22, t["onErrorContainer"], 2))
    o.append(text(60, y + 33, "Can't reach the server at", 15, t["onErrorContainer"], 500))
    o.append(text(60, y + 54, "photos.example.net.", 15, t["onErrorContainer"], 500))
    o.append(text(60, y + 75, "Check the connection and try again.", 14, t["onErrorContainer"]))
    o.append(outlined_button(t, W - 28 - 120, y + 86, 120, "Try again", None, 36)
             .replace(t["primary"], t["onErrorContainer"]).replace(t["outline"], t["onErrorContainer"]))
    a += [(140, 20)]
    o.append(summary(t, 242, "134 on the server, not on this phone", "128 photos, 6 videos · 2.3 GB",
                     "Last result: yesterday at 21:40"))
    o.append(chips(t, 324))
    body, _ = list_body(t, 364, sel_dec=False, nov_sel=())
    o.append(body)
    o.append(bottom_row(t, "Nothing selected", "off"))
    a += [(288, 8), (851, 14)]
    return o, a, "wifi"


def switch(t, x, y, on):
    if on:
        return (rect(x, y, 52, 32, t["primary"], 16) +
                f'<circle cx="{x + 36}" cy="{y + 16}" r="12" fill="{t["onPrimary"]}"/>' +
                icon("check", x + 29, y + 9, 14, t["primary"], 2.6))
    return (rect(x + 1, y + 1, 50, 30, t["surfaceContainerHighest"], 15, t["outline"], 2) +
            f'<circle cx="{x + 16}" cy="{y + 16}" r="8" fill="{t["outline"]}"/>')


def state_settings(t):
    o, _, net = state_list(t)
    a = [(64, 3)]
    o.append(rect(0, 0, W, H, t["scrim"]))
    top = 400
    o.append(f'<path d="M0 {top + 28} a28 28 0 0 1 28 -28 H{W - 28} a28 28 0 0 1 28 28 V{H} H0z" fill="{t["surfaceContainerLow"]}"/>')
    o.append(rect(W / 2 - 16, top + 12, 32, 4, t["onSurfaceVariant"], 2, extra='opacity=".4"'))
    o.append(text(24, top + 58, "Server → phone settings", 20, t["onSurface"], 500))
    rows = [("wifi", "Only on Wi-Fi", "On mobile data, wait for Wi-Fi", True),
            ("charging", "Only while charging", "Otherwise, wait for the charger", False),
            ("folder", "Folder", "DCIM/Immich2", None),
            ("album", "Keep server albums", "One folder per server album", False),
            ("archive", "Include archived", "List archived photos too", False)]
    y = top + 78
    for ic, title, sub, on in rows:
        o.append(icon(ic, 24, y + 20, 24, t["onSurfaceVariant"]))
        o.append(text(64, y + 28, title, 16, t["onSurface"]))
        o.append(text(64, y + 49, sub, 14, t["onSurfaceVariant"]))
        if on is None:
            o.append(icon("chevright", W - 48, y + 20, 24, t["onSurfaceVariant"]))
        else:
            o.append(switch(t, W - 24 - 52, y + 16, on))
        y += 72
    o.append(rect(24, y + 4, W - 48, 1, t["outlineVariant"]))
    o.append(text(24, y + 30, "Backup keeps its own Wi-Fi and charging settings.", 13, t["onSurfaceVariant"]))
    a += [(top + 52, 19), (top + 112, 17), (top + 184, 17), (top + 256, 19), (top + 328, 19), (top + 400, 19)]
    return o, a, net


def state_entry_dialog(t):
    o = [rect(0, 32, W, 64, t["surface"]),
         '<image href="immich-logo.svg" x="16" y="50" width="28" height="28"/>',
         # upstream's wordmark is primary-coloured (runtime/10-timeline.png); the ² sits tight against the "h"
         f'<text x="52" y="73" font-size="24" font-weight="600" fill="{t["primary"]}">immich'
         f'<tspan font-size="14" dy="-9" dx="-3">²</tspan></text>',
         icon("backupcloud", W - 92, 52, 26, t["primary"], 2),
         f'<circle cx="{W - 34}" cy="64" r="17" fill="{t["avatar"]}"/>',
         text(W - 34, 70, "T", 15, "#fff", 600, "middle")]
    a = []
    dec, nov = list_items((), False, False)
    o.append(text(16, 130, "December 2026", 20, t["onSurface"], 500))
    g, _ = grid(t, 146, dec + nov)
    o.append(g)
    o.append(rect(0, 811, W, 80, t["surfaceContainer"] if t["dark"] else t["surface"]))
    for k, (ic, lab) in enumerate((("photos", "Photos"), ("search", "Search"), ("albums", "Albums"), ("library", "Library"))):
        cx = W / 8 + k * W / 4
        if k == 0:
            o.append(rect(cx - 32, 823, 64, 32, t["secondaryContainer"], 16))
        o.append(icon(ic, cx - 12, 827, 24, t["onSurface"]))
        o.append(text(cx, 873, lab, 12, t["onSurface"], 500, "middle"))
    o.append(rect(0, 0, W, H, t["scrim"]))
    x, y, w = 20, 120, W - 40
    o.append(rect(x, y, w, 520, t["surfaceContainerHigh"], 28))
    o.append(icon("close", x + 16, y + 16, 24, t["onSurface"]))
    o.append(f'<circle cx="{x + 44}" cy="{y + 86}" r="24" fill="{t["avatar"]}"/>')
    o.append(text(x + 44, y + 93, "T", 18, "#fff", 600, "middle"))
    o.append(text(x + 80, y + 80, "Test User", 16, t["onSurface"], 500))
    o.append(text(x + 80, y + 101, "test@immich2.test", 14, t["onSurfaceVariant"]))
    rows = [("settings", "Settings", False), ("clean", "Free up space", False),
            ("s2p", "Server → phone", True), ("logs", "App logs", False), ("logout", "Sign out", False)]
    ry = y + 132
    for ic, lab, new in rows:
        if new:
            a += [(ry + 20, 1)]
        o.append(icon(ic, x + 24, ry + 8, 24, t["onSurfaceVariant"]))
        o.append(text(x + 64, ry + 26, lab, 15, t["onSurface"], 500))
        ry += 56
    o.append(rect(x + 24, ry + 8, w - 48, 1, t["outlineVariant"]))
    o.append(text(x + 24, ry + 40, "Storage on the server", 13, t["onSurfaceVariant"]))
    o.append(rect(x + 24, ry + 52, w - 48, 6, t["secondaryContainer"], 3))
    o.append(rect(x + 24, ry + 52, (w - 48) * .42, 6, t["primary"], 3))
    o.append(text(x + w / 2, y + 496, "Immich² 3.4.2 · Server 3.4.2", 12, t["onSurfaceVariant"], 400, "middle"))
    a += [(64, 21), (y + 492, 21)]
    return o, a, "wifi"


def backup_card(t, y, title, sub, right=None, rsub=None, button=None, h=88, sel_line=None, details=False):
    """Upstream's backup page card (runtime/22-backup-after-select.png): title, grey text, figure + "assets" on the right."""
    out = [rect(12, y, W - 24, h, t["surfaceContainerLow"], 18, t["outlineVariant"], 1)]
    out.append(text(28, y + 32, title, 18, t["onSurface"], 500))
    for k, line in enumerate(sub):
        out.append(text(28, y + 54 + k * 19, line, 14, t["onSurfaceVariant"]))
    if sel_line:
        out.append(text(28, y + 54 + len(sub) * 19 + 6, sel_line, 14, t["primary"], 500))
    if right:
        out.append(text(W - 46, y + 44, right, 28, t["onSurface"], 600, "middle"))
        out.append(text(W - 46, y + 64, rsub, 14, t["onSurface"], 500, "middle"))
    if button:
        out.append(filled_button(t, W - 28 - 92, y + 30, 92, button, None, 40))
    if details:
        out.append(rect(12, y + h - 48, W - 24, 1, t["outlineVariant"]))
        out.append(text(28, y + h - 18, "View Details", 15, t["onSurface"], 500))
        out.append(icon("chevright", W - 50, y + h - 36, 24, t["onSurface"]))
    return "".join(out)


def state_entry_backup(t):
    o = [app_bar(t, "Backup", ("settings",), tonal=False)]
    y = 104
    o.append(backup_card(t, y, "Backup Albums", ["Albums to be backed up"], button="Select", h=100,
                         sel_line="Selected: Camera"))
    o.append(backup_card(t, y + 108, "Total", ["All unique photos and videos from", "selected albums"], "165",
                         "assets", h=96))
    o.append(backup_card(t, y + 212, "Backup", ["Backed up photos and videos"], "153", "assets", h=80))
    o.append(backup_card(t, y + 300, "Remainder", ["Remaining photos and videos to", "back up from selection"],
                         "12", "assets", h=144, details=True))
    o.append(backup_card(t, y + 452, "Server → phone", ["Photos and videos on the server", "that aren't on this phone"],
                         "134", "assets", h=144, details=True))
    a = [(y + 498, 2), (y + 570, 2)]
    o.append(rect(16, y + 610, W - 32, 1, t["outlineVariant"]))
    ey = y + 622
    o.append(rect(12, ey, W - 24, 80, t["surfaceContainerLow"], 18, t["primary"], 1, extra='opacity=".9"'))
    o.append(f'<circle cx="{60}" cy="{ey + 40}" r="20" fill="{t["secondaryContainer"]}"/>')
    o.append(icon("cloudup", 48, ey + 28, 24, t["primary"], 2))
    o.append(text(96, ey + 47, "Enable Backup", 20, t["primary"], 500))
    o.append(switch(t, W - 28 - 52, ey + 24, False))
    o.append(icon("info", W / 2 - 66, ey + 96, 20, t["primary"], 2))
    o.append(text(W / 2 - 38, ey + 112, "View Details", 15, t["primary"], 500))
    return o, a, "wifi"


def tooltip(t, x, y, label, anchor="start", size=13):
    """M3 plain tooltip (the long-press label on Android)."""
    w = _label_width(label, size) + 20
    x0 = x if anchor == "start" else (x - w if anchor == "end" else x - w / 2)
    return rect(x0, y, w, 28, t["inverseSurface"], 4) + text(x0 + 10, y + 19, label, size, t["inverseOnSurface"], 400)


def wrap(s, n):
    out, line = [], ""
    for wd in s.split():
        if line and len(line) + 1 + len(wd) > n:
            out.append(line)
            line = wd
        else:
            line = f"{line} {wd}".strip()
    return out + [line]


def state_labels(t):
    o, _, net = state_list(t)
    a = [(64, 31)]
    o.append(tooltip(t, W - 66, 100, "Check now", "end"))
    o.append(tooltip(t, W - 10, 134, "Select all", "end"))
    tx = 3 * (TW + GAP)
    o.append(tooltip(t, W - 6, 264 + TW + 6, "Edited on the server: the original is downloaded", "end", 12))
    hy = 218 + 46 + 2 * (TW + GAP) + 4
    o.append(tooltip(t, W - 46, hy + 9, "Select all in November", "end"))
    o.append(tooltip(t, W - 8, 811 - 36, "Menu", "end"))
    a += [(264 + TW + 20, 31), (hy + 23, 31), (790, 31)]
    return o, a, net


def state_labels_dl(t):
    o, _, net = state_downloading(t)
    a = [(64, 31)]
    o.append(tooltip(t, W - 48, 226, "What the check leaves out", "end"))
    ty = 344 + 46
    o.append(tooltip(t, 8, ty + TW - 10, "Saved and checked", "start"))
    o.append(tooltip(t, W - 8, ty + TW / 2 + 22, "Downloading", "end"))
    o.append(tooltip(t, TW + GAP + 8, ty + TW + GAP + TW / 2 + 22, "Waiting", "start"))
    a += [(240, 31), (ty + TW, 31), (ty + TW / 2 + 36, 31), (ty + TW + GAP + TW / 2 + 36, 31)]
    return o, a, net


def state_menu(t):
    o, _, net = state_list(t)
    a = [(64, 26)]
    items = [("refresh", "Check now"), ("selectall", "Select all"), ("settings", "Server → phone settings…"),
             ("info", "What the check leaves out")]
    mw, mh = 268, 16 + 48 * len(items)
    mx, my = W - 12 - mw, 811 - 6 - mh
    o.append(rect(mx + 1, my + 3, mw, mh, "rgba(0,0,0,.18)", 6))
    o.append(rect(mx, my, mw, mh, t["surfaceContainer"], 6))
    for k, (ic, lab) in enumerate(items):
        iy = my + 8 + k * 48
        o.append(icon(ic, mx + 14, iy + 12, 24, t["onSurfaceVariant"]))
        o.append(text(mx + 52, iy + 30, lab, 15, t["onSurface"]))
    a += [(my + 20, 26), (my + 116, 19), (my + 164, 25)]
    return o, a, net


def state_info(t):
    o, _, net = state_list(t)
    o.append(rect(0, 0, W, H, t["scrim"]))
    x, y, w = 20, 104, W - 40
    body = []
    yy = y + 80
    sections = [
        ("Not listed", [("trash", "Photos in the server's trash"), ("lock", "The locked folder"),
                        ("people", "Partners' photos, and other people's photos in shared albums"),
                        ("folder", "External libraries: the server has no fingerprint for them"),
                        ("archive", "Archived photos, unless Include archived is on")]),
        ("Listed, though you may have them", [
            ("sdcard", "Photos on an SD card that isn't in the phone"),
            ("cloudoff", "Photos another app keeps only in its cloud, not in this phone's memory")]),
        ("No check at all", [
            ("photoaccess", "If you allowed access to only some photos: Immich² asks you to allow all of them")]),
    ]
    for head, rows in sections:
        body.append(text(x + 24, yy, head, 14, t["onSurface"], 600))
        yy += 12
        for ic, line in rows:
            ls = wrap(line, 40)
            body.append(icon(ic, x + 24, yy + 2, 20, t["onSurfaceVariant"], 1.9))
            for k, l in enumerate(ls):
                body.append(text(x + 56, yy + 17 + k * 19, l, 14, t["onSurfaceVariant"]))
            yy += 12 + 19 * len(ls) + 4
        yy += 18
    for k, l in enumerate(wrap("Immich² fingerprints every photo and video on this phone, in every folder, not "
                               "only the backed-up ones. Names don't count: a renamed copy is still found.", 46)):
        body.append(text(x + 24, yy + k * 19, l, 14, t["onSurfaceVariant"]))
    yy += 19 * 3 + 36   # four lines of the note, then the OK row
    hgt = yy + 20 - y
    o.append(rect(x, y, w, hgt, t["surfaceContainerHigh"], 28))
    o.append(text(x + 24, y + 44, "What the check leaves out", 22, t["onSurface"], 400))
    o += body
    o.append(text_button(t, x + w - 24, y + hgt - 24, "OK", None, "end"))
    a = [(y + 36, 25), (y + 120, 3), (y + 380, 24), (y + hgt - 80, 29)]
    return o, a, net


def state_album_picker(t):
    o, _, net = state_list(t)
    o.append(rect(0, 0, W, H, t["scrim"]))
    top = 470
    o.append(f'<path d="M0 {top + 28} a28 28 0 0 1 28 -28 H{W - 28} a28 28 0 0 1 28 28 V{H} H0z" fill="{t["surfaceContainerLow"]}"/>')
    o.append(rect(W / 2 - 16, top + 12, 32, 4, t["onSurfaceVariant"], 2, extra='opacity=".4"'))
    o.append(text(24, top + 58, "Album", 20, t["onSurface"], 500))
    rows = [("All albums", "134", True), ("Summer 2026", "42", False), ("Family", "31", False),
            ("Trips", "19", False), ("Not in an album", "42", False)]
    y = top + 76
    for lab, n, on in rows:
        if on:
            o.append(rect(12, y, W - 24, 52, t["secondaryContainer"], 26))
            o.append(icon("check", 28, y + 14, 24, t["onSecondaryContainer"], 2.2))
        else:
            o.append(icon("album", 28, y + 14, 24, t["onSurfaceVariant"]))
        o.append(text(68, y + 32, lab, 16, t["onSecondaryContainer"] if on else t["onSurface"], 500 if on else 400))
        o.append(text(W - 32, y + 32, n, 14, t["onSurfaceVariant"], 400, "end"))
        y += 56
    a = [(64, 3), (top + 52, 27), (top + 100, 27)]
    return o, a, net


def warn_card(t, y, ic, lines, button, h=112):
    out = [rect(12, y, W - 24, h, t["warnContainer"], 16)]
    out.append(icon(ic, 28, y + 16, 22, t["onWarnContainer"], 2))
    for k, l in enumerate(lines):
        out.append(text(60, y + 33 + k * 20, l, 14, t["onWarnContainer"], 500 if k == 0 else 400))
    bw = _label_width(button) + 40
    out.append(outlined_button(t, W - 28 - bw, y + h - 46, bw, button, None, 36)
               .replace(t["primary"], t["onWarnContainer"]).replace(t["outline"], t["onWarnContainer"]))
    return "".join(out)


def state_unfinished(t):
    o = [app_bar(t, "Server → phone", ("refresh", "selectall"))]
    a = [(64, 3)]
    o.append(warn_card(t, 104, "fingerprint", ["4 photos on this phone aren't fingerprinted",
                                               "yet, so the list may show some that are already here."],
                       "Finish fingerprinting"))
    a += [(140, 29)]
    o.append(summary(t, 222, "138 on the server, not on this phone", "132 photos, 6 videos · 2.3 GB",
                     "Checked today at 07:12 (cancelled)"))
    o.append(chips(t, 304))
    body, _ = list_body(t, 344, sel_dec=False, nov_sel=())
    o.append(body)
    o.append(bottom_row(t, "Nothing selected", "off"))
    a += [(851, 14)]
    return o, a, "wifi"


def big_message(t, ic, head, lines, button, note=None, link=True):
    o = []
    cy = 280
    o.append(f'<circle cx="{W / 2}" cy="{cy}" r="64" fill="{t["primaryContainer"]}"/>')
    o.append(icon(ic, W / 2 - 36, cy - 36, 72, t["onPrimaryContainer"], 1.4))
    o.append(text(W / 2, cy + 112, head, 22, t["onSurface"], 500, "middle"))
    for k, line in enumerate(lines):
        o.append(text(W / 2, cy + 146 + k * 22, line, 15, t["onSurfaceVariant"], 400, "middle"))
    by = cy + 146 + len(lines) * 22 + 18
    if button:
        bw = _label_width(button, 14) + 64
        o.append(filled_button(t, W / 2 - bw / 2, by, bw, button, None, 48))
        by += 48
    if note:
        o.append(text(W / 2, by + 30, note, 13, t["onSurfaceVariant"], 400, "middle"))
        by += 30
    if link:
        o.append(icon("info", W / 2 - 98, by + 26, 18, t["primary"], 2))
        o.append(text_button(t, W / 2 - 74, by + 40, "What the check leaves out"))
    return o, cy, by


def state_limited(t):
    o = [app_bar(t, "Server → phone", ("refresh",), disabled=("refresh",))]
    body, cy, by = big_message(t, "photoaccess", "Immich² sees only some photos",
                               ["You allowed it to see only the photos you",
                                "picked, so it can't tell which ones are already",
                                "on this phone. Allow all photos and videos",
                                "to check."], "Allow all photos", "Android asks you to confirm.")
    o += body
    o.append(bottom_row(t))
    return o, [(64, 3), (cy, 24), (cy + 112, 24), (cy + 270, 24), (851, 14)], "wifi"


def state_no_access(t):
    o = [app_bar(t, "Server → phone", ("refresh",), disabled=("refresh",))]
    body, cy, by = big_message(t, "photoaccess", "Immich² can't see your photos",
                               ["It needs access to photos and videos to",
                                "compare them with the server and to save",
                                "the ones you download."], "Open settings",
                               "Opens Android's settings for Immich².")
    o += body
    o.append(bottom_row(t))
    return o, [(64, 3), (cy, 24), (cy + 112, 24), (cy + 230, 24), (851, 14)], "wifi"


def state_nothing(t):
    o = [app_bar(t, "Server → phone", ("refresh",))]
    body, cy, by = big_message(t, "checkcircle", "Everything is on this phone",
                               ["All your photos and videos on the server",
                                "are on this phone too."], None, "Checked today at 07:12")
    o += body
    o.append(bottom_row(t))
    return o, [(64, 3), (cy, 28), (cy + 160, 28), (by + 35, 5), (851, 14)], "wifi"


def state_messages(t):
    """Messages that each show on their own (§3.7), drawn together on one frame."""
    o = [app_bar(t, "Server → phone", ("refresh", "selectall"))]
    y = 104
    o.append(rect(12, y, W - 24, 88, t["errorContainer"], 16))
    o.append(icon("lock", 28, y + 16, 22, t["onErrorContainer"], 2))
    o.append(text(60, y + 33, "Log in again to check the server.", 15, t["onErrorContainer"], 500))
    o.append(outlined_button(t, W - 28 - 96, y + 44, 96, "Log in", None, 36)
             .replace(t["primary"], t["onErrorContainer"]).replace(t["outline"], t["onErrorContainer"]))
    y += 96
    o.append(rect(12, y, W - 24, 88, t["errorContainer"], 16))
    o.append(icon("warn", 28, y + 16, 22, t["onErrorContainer"], 2))
    for k, l in enumerate(("Not enough space on this phone: 310 MB",
                           "needed, 120 MB free. Free some space or",
                           "choose fewer items.")):
        o.append(text(60, y + 33 + k * 20, l, 14, t["onErrorContainer"], 500 if k == 0 else 400))
    y += 96
    o.append(progress_card(t, y, "charging"))
    y += card_h("charging") + 12
    o.append(text(16, y + 8, "On a tile", 16, t["onSurface"], 500))
    tw, gap = 120, 10
    caps = [("retrying", None, ["Failed — retrying"], None),
            ("failed", None, ["Couldn't download:", "no network"], "Retry"),
            (None, "differs", ["Saved, but the file", "differs from the", "server's copy"], None)]
    for k, (ring, badge, lines, btn) in enumerate(caps):
        tx = 16 + k * (tw + gap)
        o.append(tile(t, tx, y + 22, tw, k + 3, ring=ring, badge=badge))
        for j, l in enumerate(lines):
            o.append(text(tx, y + 22 + tw + 20 + j * 17, l, 12, t["onSurfaceVariant"]))
        if btn:
            o.append(text_button(t, tx, y + 22 + tw + 20 + len(lines) * 17 + 4, btn))
    sy = 811 - 64
    o.append(rect(12, sy, W - 24, 48, t["inverseSurface"], 4))
    o.append(text(28, sy + 30, "2 are no longer on the server: removed from the list", 13, t["inverseOnSurface"]))
    o.append(bottom_row(t, "Nothing selected", "off"))
    a = [(64, 3), (140, 30), (236, 30), (340, 17), (y + 80, 30), (sy + 24, 30), (851, 14)]
    return o, a, "wifi"


STATES = [
    ("1-empty", "1 · First time", state_empty),
    ("2-checking", "2 · Checking", state_checking),
    ("3-list", "3 · List, 24 selected", state_list),
    ("3b-labels", "3b · Long-press labels (one at a time)", state_labels),
    ("3c-menu", "3c · ☰ menu", state_menu),
    ("3d-info", "3d · ⓘ What the check leaves out", state_info),
    ("3e-album-picker", "3e · Album ▾ picker", state_album_picker),
    ("4a-downloading", "4a · Downloading", state_downloading),
    ("4b-waiting-wifi", "4b · Waiting for Wi-Fi", state_wifi),
    ("4c-paused", "4c · Paused", state_paused),
    ("4d-done", "4d · Done", state_done),
    ("4e-labels-downloading", "4e · Long-press labels while downloading", state_labels_dl),
    ("5-settings", "5 · Settings sheet (from ☰)", state_settings),
    ("6a-error-unreachable", "6a · Server unreachable", state_error),
    ("6b-messages", "6b · Other messages (each alone)", state_messages),
    ("6c-limited-access", "6c · Only some photos allowed", state_limited),
    ("6d-fingerprinting-unfinished", "6d · Fingerprinting unfinished", state_unfinished),
    ("6e-nothing-missing", "6e · Nothing missing", state_nothing),
    ("6f-no-access", "6f · No photo access", state_no_access),
    ("7a-entry-profile", "7a · Entry: account dialog", state_entry_dialog),
    ("7b-entry-backup", "7b · Entry: Backup page", state_entry_backup),
]


def style_block():
    faces = "".join(
        f"@font-face{{font-family:GS;src:url('{FONT_DIR}/GoogleSans-{n}.ttf');font-weight:{w}}}"
        for n, w in (("Regular", 400), ("Medium", 500), ("SemiBold", 600), ("Bold", 700)))
    return f"<style>{faces} text{{font-family:GS,Roboto,'Helvetica Neue',Arial,sans-serif}}</style>"


def frame_inner(theme, fn):
    t = TOKENS[theme]
    body, annots, net = fn(t)
    gb = t["surfaceContainerLow"] if fn in (state_settings, state_album_picker) else (t["surface"] if fn is state_entry_backup else None)
    if fn is state_entry_dialog:
        gb = t["surfaceContainer"] if t["dark"] else t["surface"]
    return rect(0, 0, W, H, t["surface"]) + "".join(body) + gesture_bar(t, gb) + status_bar(t, net), annots


def write_frame(name, theme, fn):
    inner, _ = frame_inner(theme, fn)
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">'
           f'{style_block()}{inner}</svg>')
    out = HERE / f"server-to-phone-{name}-{theme}.svg"
    out.write_text(svg)
    return out


def write_overview(theme):
    gut, gap, per_row, top = 52, 24, 5, 64
    cw = gut + W + gap
    rows = (len(STATES) + per_row - 1) // per_row
    tw, th = 24 + per_row * cw, top + rows * (H + 64) + 8
    page_bg = "#F3F3F5" if theme == "light" else "#0A0B0D"
    fg = "#222" if theme == "light" else "#ddd"
    parts = [rect(0, 0, tw, th, page_bg),
             text(24, 38, f"Immich² · Server → phone · rough mockup ({theme}) · orange tags = rows of references.md",
                  20, fg, 600)]
    for k, (name, label, fn) in enumerate(STATES):
        r, c = divmod(k, per_row)
        ox, oy = 24 + c * cw + gut, top + r * (H + 64) + 30
        inner, annots = frame_inner(theme, fn)
        parts.append(text(ox, oy - 10, label, 16, fg, 600))
        parts.append(f'<svg x="{ox}" y="{oy}" width="{W}" height="{H}" viewBox="0 0 {W} {H}">{inner}</svg>')
        parts.append(rect(ox - .5, oy - .5, W + 1, H + 1, "none", 0, "#888", 1))
        byy = {}
        for yy, n in annots:
            byy.setdefault(round(yy), set()).add(n)
        for yy, ns in sorted(byy.items()):
            lab = "·".join(str(n) for n in sorted(ns))
            wpx = 12 + 7.5 * len(lab)
            parts.append(rect(ox - 6 - wpx, oy + yy - 10, wpx, 20, "#E8590C", 10))
            parts.append(text(ox - 6 - wpx / 2, oy + yy + 4.5, lab, 12, "#fff", 700, "middle"))
            parts.append(rect(ox - 6, oy + yy - .75, 10, 1.5, "#E8590C"))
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
