# Design reviews

One line per Designer verdict and per approval by Herbert, newest last, written by
`~/.agents/library/herberts-preferences/scripts/review-log.py`. The commit is the one the review judged
(`+changes`: uncommitted work on top of it, committed together with this line).

- 2026-12-06 · Server → phone mockup (design/server-to-phone-*) · Designer FAIL, 3 high · round 1 · @ b1e4cd5 · limits not explained (whole-library fingerprinting, selected-photos-only, SD/cloud); no ⓘ dialog picture; 7a/7b and app bar not upstream's look; 10 low
- 2026-12-06 · Server → phone mockup (design/server-to-phone-*) · Designer FAIL, 1 high · round 2 · @ 7458352 · ⓘ dialog's selected-photos line contradicts 6c (no list); 10 low: labels, no-access variant, 7b card affordance, duplicate Check now, spec wording, cog icons, ² placement
- 2026-12-06 · Server → phone mockup (design/server-to-phone-*) · Herbert EDITED · @ e732b07 · ☰ and house style -> upstream Immich's own UI and wording everywhere
- 2026-12-06 · Server → phone mockup (design/server-to-phone-*) · Designer FAIL, 3 high · round 1 · @ 260ace1+changes · upstream-look redraw: pill clips app bar (7,15); 4 Settings icons; dialog header wordmark+²; 10 low: Clear all footer, toast colour, nothing-missing step, counts, sheet height, scanning source
- 2026-12-06 · Server → phone mockup (design/server-to-phone-*) · Designer PASS, 0 high · round 2 · @ 260ace1+changes · upstream look; 4 low fixed after (frame 9/10 counts, centred scan line, button icons and sliver app bar cited); spacing to judge on device pictures once built

- 2026-12-06 · Server → phone built screens (emulator, frames 1–7, 11, 12, 14, light+dark) · Designer PASS, 0 high · @ 9e9cd00+changes · fixed after: no icon on Grant permission, grey Scanning, host:port in unreachable toast, refresh icon on Retry, notes hidden after a result; kept: Include archived on frame 11, upstream Stepper gaps (mockup frames 3–5, 11–14 drawn tighter); not judged: 8–10, 15 (download service), 13 (needs unhashed photos)
