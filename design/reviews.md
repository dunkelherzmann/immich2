# Design reviews

One line per Designer verdict and per approval by dunkelherzmann, newest last, written by
`~/.agents/library/owner-preferences/scripts/review-log.py`. The commit is the one the review judged
(`+changes`: uncommitted work on top of it, committed together with this line).

- 2026-12-06 · Server → phone mockup (design/server-to-phone-*) · Designer FAIL, 3 high · round 1 · @ b1e4cd5 · limits not explained (whole-library fingerprinting, selected-photos-only, SD/cloud); no ⓘ dialog picture; 7a/7b and app bar not upstream's look; 10 low
- 2026-12-06 · Server → phone mockup (design/server-to-phone-*) · Designer FAIL, 1 high · round 2 · @ 7458352 · ⓘ dialog's selected-photos line contradicts 6c (no list); 10 low: labels, no-access variant, 7b card affordance, duplicate Check now, spec wording, cog icons, ² placement
- 2026-12-06 · Server → phone mockup (design/server-to-phone-*) · dunkelherzmann EDITED · @ e732b07 · ☰ and house style -> upstream Immich's own UI and wording everywhere
- 2026-12-06 · Server → phone mockup (design/server-to-phone-*) · Designer FAIL, 3 high · round 1 · @ 260ace1+changes · upstream-look redraw: pill clips app bar (7,15); 4 Settings icons; dialog header wordmark+²; 10 low: Clear all footer, toast colour, nothing-missing step, counts, sheet height, scanning source
- 2026-12-06 · Server → phone mockup (design/server-to-phone-*) · Designer PASS, 0 high · round 2 · @ 260ace1+changes · upstream look; 4 low fixed after (frame 9/10 counts, centred scan line, button icons and sliver app bar cited); spacing to judge on device pictures once built

- 2026-12-06 · Server → phone built screens (emulator, frames 1–7, 11, 12, 14, light+dark) · Designer PASS, 0 high · @ 9e9cd00+changes · fixed after: no icon on Grant permission, grey Scanning, host:port in unreachable toast, refresh icon on Retry, notes hidden after a result; kept: Include archived on frame 11, upstream Stepper gaps (mockup frames 3–5, 11–14 drawn tighter); not judged: 8–10, 15 (download service), 13 (needs unhashed photos)
- 2026-12-06 · Server → phone built screens (emulator, frames 04, 08–10, 12–15, light+dark) · Designer FAIL, 2 high · round 1 · @ 436ca0f: blank Preview after everything downloaded (10), stale result as done while unreachable (14); low: 04 light thumbnail, 15 modes differ, DCIM/ path split in toast, 09 no running/failed tiles, no .controls.json — fixed in 049b97e, 1dd209d
- 2026-12-06 · Server → phone built screens (emulator, frames 04, 09, 10, 14, 15, light+dark) · Designer PASS, 0 high · round 2 · @ 84531bf · round-1 highs fixed; lows: 10 with items left, 15 at the top, 14 after the toast, 04 same phase both modes (re-captured where cheap), mockup 9 Clear all inset differs from upstream's page (page kept), no .controls.json
- 2026-12-07 · update banner (bugs.md line 5): app update shows no store link; 8 widget pictures light/dark before/after · Designer PASS, 0 high · @ 7a54ff3, merged 3169585 · lows kept: no .controls.json, banner shown alone (no whole dialog)
- 2026-12-07 · parity pairs: 46 upstream screens beside the official v3.4.2 app, light and dark (design/parity/, docs/design/parity.md) · Designer PASS, 0 high · @ 270fdec · 5 lows go to the follow-up parity piece (Settings bottom, unboxed ² app bar, Next-arrow spot, Licenses link wrap, empty Memories)
