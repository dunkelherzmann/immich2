# Check for updates: layout

Immich²'s self-update (`SPECIFICATION.md`, "Updating itself") uses Immich's own pieces: a `SettingsCard` row and
`AlertDialog`s with `ConfirmDialog`'s rounded corners and bold primary-coloured buttons. The steps and words follow
Herb's Download Manager's Software Update. The pictures come from the emulator run
(`scripts/immich2-update-test.sh`, against a local mock of GitHub) in light and dark.

| Picture | What it shows |
|---|---|
| `update-3-settings-*.png` | The last Settings row, under What's new: **Check for updates**, with "Immich² 3.4.3-immich2" under it |
| `update-1-offer-*.png` | "Immich² 3.4.3-immich2.1 is available", "You have 3.4.3-immich2.", WHAT'S NEW with the release notes, then **Skip this version** · **Later** · **Update** (filled, the default) |
| `update-0-checking-*.png` | A check by hand: "Checking GitHub for a newer version…" while GitHub answers |
| `update-4-downloading-*.png` | "Downloading Immich² 3.4.3-immich2.1", a progress bar, "12.4 MiB of 98.6 MiB" and **Cancel**; then "Checking the download" |
| `update-2-refused-*.png` | "The update couldn't be checked", with why (here, another signing key), **Show release page** · **OK** |
| `update-5-android-allow-*.png`, `update-6-android-update-*.png` | Android's own prompts: allowing installs from Immich² (only the first time), then updating it |
| `update-es-*.png` | The row, the check, the offer and the refusal in Spanish: **Buscar actualizaciones**, "Buscando una versión más reciente en GitHub…", "Immich² 3.4.3-immich2.1 está disponible", "No se pudo comprobar la actualización" with **Aceptar** | <!-- humanize: ok (the app's Spanish strings) -->
| `update-7-newest-*.png` | A check by hand that finds nothing: the newest-version answer, here for 3.4.3-immich2.1, and "Checked just now on GitHub.", with **OK** |

At start the offer appears only when a newer version wasn't skipped; nothing else shows at start.
