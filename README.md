<div align="center">

# 󰄀 OmaSnap

**CleanShot X + Screen Studio for Omarchy 4.6+**

*Capture, annotate, redact, beautify with theme-matched gradient frames, extract OCR text, and record clips — natively inside Quickshell with zero idle CPU.*

[![Omarchy 4.6+](https://img.shields.io/badge/Omarchy-4.6%2B-89b4fa?style=for-the-badge)](https://omarchy.org)
[![Quickshell](https://img.shields.io/badge/Quickshell-Qt6%20QML-a6e3a1?style=for-the-badge)](https://quickshell.outfoxxed.me)
[![MIT License](https://img.shields.io/badge/License-MIT-f9e2af?style=for-the-badge)](LICENSE)

<br />

<img src="assets/preview.png" alt="OmaSnap Annotation Studio & Bar Popover Preview" width="880" />

</div>

---

## Install

```bash
omarchy plugin add https://github.com/standard-librarian/omarchy-omasnap.git
omarchy plugin enable standard-librarian.omasnap
```

Add optional Hyprland keybindings to `~/.config/hypr/bindings.conf` for instant studio & OCR capture:

```ini
# OmaSnap — Region capture into Studio, Active Window, and Instant OCR
bindd = SUPER SHIFT, S, OmaSnap Region Studio, exec, omarchy-shell shell summon standard-librarian.omasnap '{"mode":"region"}'
bindd = SUPER SHIFT, W, OmaSnap Window Studio, exec, omarchy-shell shell summon standard-librarian.omasnap '{"mode":"window"}'
bindd = SUPER SHIFT, O, OmaSnap Instant OCR,   exec, omarchy-shell shell summon standard-librarian.omasnap '{"mode":"ocr"}'
```

---

## Why OmaSnap Exists

On Linux/Wayland, taking a share-worthy screenshot usually means chaining `grim`, `slurp`, `satty`, an image editor, a separate OCR tool, and a CLI recorder — none of which know your Omarchy theme or live in your bar.

**OmaSnap** unifies the entire capture workflow into a single native Omarchy 4.6+ plugin (`overlay` + `bar-widget`):

- **Theme-Matched Studio Backdrop (`F`, `P`, `G`)** — Instantly wraps screenshots in a live gradient derived from your active Omarchy palette (`Commons.Color.accent`, `warning`, `urgent`, `background`), rounded window chrome, and soft layered drop shadows.
- **Pure QtQuick Vector Annotations** — Draw crisp vector arrows (`A`), highlight rectangles (`R`), opaque mosaic privacy redactions (`B`), and auto-incrementing numbered step callouts (`N`) with full undo/redo (`Ctrl+Z` / `Ctrl+Shift+Z`).
- **One-Key Export & Clipboard Copy (`Enter`, `Ctrl+S`)** — Renders your framed, annotated composition with `Item.grabToImage()` and pipes it straight into `wl-copy` and/or `~/Pictures/OmaSnap`.
- **Instant Tesseract OCR (`T` or Middle-Click)** — Extract text from any screen region or open capture directly into your Wayland clipboard.
- **Built-in Clip Recorder (MP4 & Palette-Optimized GIF)** — Start/stop `wf-recorder` from the bar popover with a pulsing red indicator and live `MM:SS` pill in both horizontal and vertical bars.
- **Recent Captures Strip** — Click any of your last 6 saved PNGs to reopen it in the studio, or right-click to copy it immediately.
- **Zero Idle CPU** — No polling daemons, no background timers when closed, and animations automatically respect `Style.reduceMotion` and hidden/locked bar states.

---

## Bar Widget Interactions

| Action | Behavior |
| :--- | :--- |
| **Left Click** | Open the Quick Capture popover (*Region*, *Active Window*, *Full Screen*, *OCR*, *Record MP4/GIF*, *Recent Captures*) |
| **Right Click** | Instant **Region** capture directly into OmaSnap Studio |
| **Middle Click** | Instant **OCR** region extract to clipboard |

Works cleanly in both **horizontal** (top/bottom) and **vertical** (left/right) Omarchy bars.

---

## Studio Keyboard Cheatsheet

| Shortcut | Action |
| :--- | :--- |
| `A` | Vector **Arrow** tool |
| `R` | **Rectangle** / Highlight tool |
| `B` | **Pixelate / Redact** privacy mosaic box |
| `N` | **Numbered Step** callout badge (`1, 2, 3...`) |
| `F` | Toggle **Theme-Gradient Frame** & soft drop shadow |
| `P` | Cycle backdrop **Padding** (`0` → `24` → `40` → `64` px) |
| `G` | Cycle **Gradient Preset** (*Accent Glow*, *Deep Slate*, *Warm Amber*, *Crimson Dusk*) |
| `T` | Run **OCR** on the current capture & copy UTF-8 text |
| `Ctrl + Z` | **Undo** last annotation |
| `Ctrl + Shift + Z` / `Ctrl + Y` | **Redo** annotation |
| `Enter` | **Export & Copy** rendered composition to clipboard and close |
| `Ctrl + S` | **Save** timestamped PNG to `saveDir` (and copy when `autoCopy` is enabled) |
| `Esc` | Close studio |

---

## Configuration Schema

Configure OmaSnap from the Omarchy bar editor or inline in `shell.json` under `standard-librarian.omasnap`:

| Key | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `defaultPadding` | `number` | `40` | Default backdrop padding in pixels (`0`, `24`, `40`, or `64`). |
| `cornerRadius` | `number` | `14` | Screenshot window corner radius in pixels when framed. |
| `autoCopy` | `boolean` | `true` | Automatically copy exported PNGs to the clipboard when saving (`Ctrl+S`). |
| `saveDir` | `string` | `~/Pictures/OmaSnap` | Folder where saved screenshots, recent captures, and recordings are stored. |

---

## Dependencies

OmaSnap checks dependencies gracefully and returns structured error toasts if an optional tool is absent:

| Feature | Required Packages (Arch / Omarchy) |
| :--- | :--- |
| Region / Window / Screen Capture | `grim`, `slurp`, `jq` |
| Clipboard Copy | `wl-clipboard` (`wl-copy`) |
| Instant OCR | `tesseract`, `tesseract-data-eng` |
| Screen / Region Recording (MP4) | `wf-recorder` |
| GIF Recording Conversion *(optional)* | `ffmpeg` |
| Desktop Toasts *(optional)* | `libnotify` (`notify-send`) |

Install everything in one command on Arch / Omarchy:

```bash
sudo pacman -S --needed grim slurp wl-clipboard jq tesseract tesseract-data-eng wf-recorder ffmpeg libnotify
```

---

## Zero-Idle-CPU Guarantee

When OmaSnap's studio overlay and bar popover are closed:

- **0 active timers** (the 1-second elapsed timer runs strictly while `wf-recorder` is actively recording).
- **0 background shell processes** (recent captures and recording status are queried on demand when the popover opens).
- **0 infinite idle animations** (the recording dot pulse pauses automatically when not recording, when hidden/locked, or when `Style.reduceMotion` is enabled).

---

## Testing & Validation

```bash
bash tests/validate.sh
```

Runs `omarchy-plugin-validate` (when available) plus standalone JSON schema verification, Qt 6.12 `Commons.Color.*` token safety checks, `bash -n`, `shellcheck`, and end-to-end mocked functional tests for `capture.sh`, `ocr.sh`, `record.sh`, and `export.sh`.

---

## Removal

```bash
omarchy plugin disable standard-librarian.omasnap
omarchy plugin remove standard-librarian.omasnap
```

---

## License

MIT © 2026 [Medhat Mohammed (`standard-librarian`)](LICENSE)
