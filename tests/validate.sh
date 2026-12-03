#!/usr/bin/env bash
# OmaSnap — Complete Omarchy 4.6+ plugin validator & functional test suite
# Works both locally (with omarchy-plugin-validate) and standalone in CI.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS_COUNT=0
FAIL_COUNT=0

pass() {
  printf '  [PASS] %s\n' "$*"
  PASS_COUNT=$(( PASS_COUNT + 1 ))
}

fail() {
  printf '  [FAIL] %s\n' "$*" >&2
  FAIL_COUNT=$(( FAIL_COUNT + 1 ))
}

section() {
  printf '\n==> %s\n' "$*"
}

# ----------------------------------------------------------------------------
# 1. Official Omarchy validator (if installed) + standalone manifest schema check
# ----------------------------------------------------------------------------
section "Manifest & Omarchy 4.6 Contract"

OMARCHY_VALIDATOR="${OMARCHY_VALIDATOR:-/Users/medhatmohammed/Projects/omarchy/bin/omarchy-plugin-validate}"
if [[ -x "$OMARCHY_VALIDATOR" ]]; then
  if "$OMARCHY_VALIDATOR" "$ROOT_DIR"; then
    pass "omarchy-plugin-validate passed"
  else
    fail "omarchy-plugin-validate failed"
  fi
else
  printf '  [INFO] omarchy-plugin-validate not found at %s; running standalone checks\n' "$OMARCHY_VALIDATOR"
fi

MANIFEST="$ROOT_DIR/manifest.json"
if [[ ! -f "$MANIFEST" ]]; then
  fail "manifest.json missing"
else
  if jq -e . "$MANIFEST" >/dev/null 2>&1; then
    pass "manifest.json is valid JSON"
  else
    fail "manifest.json is invalid JSON"
  fi

  if jq -e '
    .schemaVersion == 1
    and (.id | type) == "string"
    and (.id | test("^[A-Za-z0-9][A-Za-z0-9._-]*$"))
    and (.id | startswith("omarchy.") | not)
    and (.name | type) == "string" and (.name | length > 0)
    and (.version | type) == "string" and (.version | length > 0)
    and (.kinds | type) == "array" and (.kinds | index("overlay") != null) and (.kinds | index("bar-widget") != null)
    and .keepLoaded == true
    and (.entryPoints | type) == "object"
    and (.entryPoints.overlay | type) == "string"
    and (.entryPoints.barWidget | type) == "string"
    and (.barWidget | type) == "object"
    and (.barWidget.defaultSection as $sec | (["left", "centerBegin", "center", "centerEnd", "tray", "right"] | index($sec)) != null)
    and (.barWidget.defaults | has("defaultPadding") and has("cornerRadius") and has("autoCopy") and has("saveDir"))
    and ((.barWidget.schema | map(.key) | sort) == ["autoCopy", "cornerRadius", "defaultPadding", "saveDir"])
  ' "$MANIFEST" >/dev/null 2>&1; then
    pass "manifest.json satisfies Omarchy 4.6 schema, entryPoints, defaults, and barWidget.schema"
  else
    fail "manifest.json failed schema assertions"
  fi

  # Verify entry point files exist and are safe relative paths
  while IFS= read -r ep; do
    if [[ "$ep" == /* || "$ep" == *".."* || ! -f "$ROOT_DIR/$ep" ]]; then
      fail "invalid or missing entryPoint: $ep"
    else
      pass "entryPoint exists and is safe: $ep"
    fi
  done < <(jq -r '.entryPoints | to_entries[] | .value' "$MANIFEST")
fi

# Symlink check (strictly forbidden by Omarchy plugin validator)
SYMLINK_FOUND="$(find "$ROOT_DIR" -name .git -prune -o -type l -print -quit 2>/dev/null || true)"
if [[ -z "$SYMLINK_FOUND" ]]; then
  pass "zero symlinks in repository"
else
  fail "symlink found (forbidden by Omarchy): $SYMLINK_FOUND"
fi

# ----------------------------------------------------------------------------
# 2. QML Safety & Omarchy 4.6 Hygiene Checks
# ----------------------------------------------------------------------------
section "QML Qt 6.12 & Omarchy 4.6 Token Checks"

QML_FILES=()
while IFS= read -r qml; do
  [[ -n "$qml" ]] && QML_FILES+=("$qml")
done < <(find "$ROOT_DIR" -name .git -prune -o -name '*.qml' -print | sort)

if (( ${#QML_FILES[@]} == 0 )); then
  fail "no QML files found"
else
  for qml in "${QML_FILES[@]}"; do
    rel="${qml#"${ROOT_DIR}/"}"

    # Check zero bare Color. references (must always be Commons.Color.)
    bare_color="$(grep -nE '(^|[^A-Za-z0-9_.])Color\.' "$qml" | grep -v 'Commons\.Color\.' || true)"
    if [[ -z "$bare_color" ]]; then
      pass "$rel: zero bare Color. references"
    else
      fail "$rel: bare Color. reference found: $bare_color"
    fi

    # Check both qs.Commons imports
    if grep -qE '^import qs\.Commons$' "$qml" && grep -qE '^import qs\.Commons as Commons$' "$qml"; then
      pass "$rel: imports both qs.Commons and qs.Commons as Commons"
    else
      fail "$rel: missing dual qs.Commons imports"
    fi

    # Check import qs.Ui
    if grep -qE '^import qs\.Ui$' "$qml"; then
      pass "$rel: imports qs.Ui"
    else
      fail "$rel: missing import qs.Ui"
    fi
  done
fi

# ----------------------------------------------------------------------------
# 3. Shell Script Syntax, Permissions & ShellCheck
# ----------------------------------------------------------------------------
section "Shell Scripts (bash -n, +x, shellcheck)"

SCRIPTS=()
while IFS= read -r shf; do
  [[ -n "$shf" ]] && SCRIPTS+=("$shf")
done < <(find "$ROOT_DIR/scripts" "$ROOT_DIR/tests" -maxdepth 1 -name '*.sh' -print | sort)

for shf in "${SCRIPTS[@]}"; do
  rel="${shf#"${ROOT_DIR}/"}"
  if bash -n "$shf"; then
    pass "$rel: bash -n syntax OK"
  else
    fail "$rel: bash -n syntax error"
  fi

  if [[ -x "$shf" ]]; then
    pass "$rel: executable bit (+x) set"
  else
    fail "$rel: missing executable bit (+x)"
  fi
done

if command -v shellcheck >/dev/null 2>&1; then
  if shellcheck -x "${SCRIPTS[@]}"; then
    pass "shellcheck passed across all scripts"
  else
    fail "shellcheck reported warnings/errors"
  fi
else
  printf '  [INFO] shellcheck not installed locally; skipped\n'
fi

# ----------------------------------------------------------------------------
# 4. Mock Functional Tests for Backend Scripts
# ----------------------------------------------------------------------------
section "Mock Functional Tests (capture.sh, ocr.sh, record.sh, export.sh)"

TMP_SANDBOX="$(mktemp -d)"
trap 'rm -rf -- "$TMP_SANDBOX"' EXIT

MOCK_BIN="$TMP_SANDBOX/bin"
MOCK_RUNTIME="$TMP_SANDBOX/runtime"
MOCK_HOME="$TMP_SANDBOX/home"
MOCK_CLIP="$TMP_SANDBOX/clipboard.out"
mkdir -p "$MOCK_BIN" "$MOCK_RUNTIME" "$MOCK_HOME/Pictures/OmaSnap"

# Mock slurp
cat > "$MOCK_BIN/slurp" <<'EOF'
#!/usr/bin/env bash
if [[ "${MOCK_SLURP_CANCEL:-0}" == "1" ]]; then
  exit 1
fi
printf '100,200 640x480\n'
EOF

# Mock grim (writes valid minimal 1x1 PNG header bytes)
cat > "$MOCK_BIN/grim" <<'EOF'
#!/usr/bin/env bash
out="${*: -1}"
printf '\x89PNG\r\n\x1a\nMOCKPNGDATA' > "$out"
EOF

# Mock hyprctl
cat > "$MOCK_BIN/hyprctl" <<'EOF'
#!/usr/bin/env bash
if [[ "${2:-}" == "activewindow" ]]; then
  printf '{"at":[50,60],"size":[800,500],"title":"MockApp"}\n'
elif [[ "${2:-}" == "monitors" ]]; then
  printf '[{"name":"DP-1","focused":true}]\n'
fi
EOF

# Mock tesseract
cat > "$MOCK_BIN/tesseract" <<'EOF'
#!/usr/bin/env bash
printf 'Hello from OmaSnap OCR\nLine two\n\n'
EOF

# Mock wl-copy
cat > "$MOCK_BIN/wl-copy" <<EOF
#!/usr/bin/env bash
cat > "$MOCK_CLIP"
EOF

# Mock notify-send
cat > "$MOCK_BIN/notify-send" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF

# Mock wf-recorder (writes placeholder mp4 and sleeps until SIGINT)
cat > "$MOCK_BIN/wf-recorder" <<'EOF'
#!/usr/bin/env bash
out=""
while (( $# > 0 )); do
  if [[ "$1" == "-f" ]]; then
    shift
    out="${1:-}"
  fi
  shift || true
done
if [[ -n "$out" ]]; then
  printf 'MOCKMP4DATA' > "$out"
fi
trap 'kill "${SLEEP_PID:-}" 2>/dev/null || true; exit 0' INT TERM
sleep 30 &
SLEEP_PID=$!
wait "$SLEEP_PID" 2>/dev/null || true
EOF

# Mock ffmpeg (writes placeholder gif)
cat > "$MOCK_BIN/ffmpeg" <<'EOF'
#!/usr/bin/env bash
out="${*: -1}"
printf 'GIF89aMOCKGIF' > "$out"
EOF

chmod +x "$MOCK_BIN"/*

TEST_ENV=(
  "PATH=$MOCK_BIN:$PATH"
  "XDG_RUNTIME_DIR=$MOCK_RUNTIME"
  "HOME=$MOCK_HOME"
  "OMASNAP_NOTIFY=1"
)

# 4a. capture.sh region
cap_region="$(env "${TEST_ENV[@]}" "$ROOT_DIR/scripts/capture.sh" region)"
cap_region_path="$(jq -r '.path // ""' <<<"$cap_region")"
if jq -e '.ok == true and .mode == "region"' <<<"$cap_region" >/dev/null && [[ -s "$cap_region_path" ]]; then
  pass "capture.sh region returned ok JSON & created PNG"
else
  fail "capture.sh region failed: $cap_region"
fi

# 4b. capture.sh window
cap_window="$(env "${TEST_ENV[@]}" "$ROOT_DIR/scripts/capture.sh" window)"
cap_window_path="$(jq -r '.path // ""' <<<"$cap_window")"
if jq -e '.ok == true and .mode == "window"' <<<"$cap_window" >/dev/null && [[ -s "$cap_window_path" ]]; then
  pass "capture.sh window returned ok JSON & created PNG"
else
  fail "capture.sh window failed: $cap_window"
fi

# 4c. capture.sh screen
cap_screen="$(env "${TEST_ENV[@]}" "$ROOT_DIR/scripts/capture.sh" screen)"
cap_screen_path="$(jq -r '.path // ""' <<<"$cap_screen")"
if jq -e '.ok == true and .mode == "screen"' <<<"$cap_screen" >/dev/null && [[ -s "$cap_screen_path" ]]; then
  pass "capture.sh screen returned ok JSON & created PNG"
else
  fail "capture.sh screen failed: $cap_screen"
fi

# 4d. capture.sh cancelled slurp
cap_cancel="$(env "${TEST_ENV[@]}" MOCK_SLURP_CANCEL=1 "$ROOT_DIR/scripts/capture.sh" region || true)"
if jq -e '.ok == false and .cancelled == true' <<<"$cap_cancel" >/dev/null; then
  pass "capture.sh reports structured cancelled JSON when slurp aborts"
else
  fail "capture.sh cancellation handling failed: $cap_cancel"
fi

# 4e. ocr.sh on existing image
ocr_out="$(env "${TEST_ENV[@]}" "$ROOT_DIR/scripts/ocr.sh" "$cap_region_path")"
clip_text="$(cat "$MOCK_CLIP" 2>/dev/null || true)"
if jq -e '.ok == true and .chars > 0 and .empty == false' <<<"$ocr_out" >/dev/null && [[ "$clip_text" == *"Hello from OmaSnap OCR"* ]]; then
  pass "ocr.sh extracted text, copied UTF-8 to wl-copy, and returned ok JSON"
else
  fail "ocr.sh failed: $ocr_out (clipboard: $clip_text)"
fi

# 4f. export.sh --copy --save + --list-recent
# shellcheck disable=SC2088
exp_out="$(env "${TEST_ENV[@]}" "$ROOT_DIR/scripts/export.sh" --input "$cap_region_path" --copy --save --save-dir "~/Pictures/OmaSnap" --notify)"
saved_png="$(jq -r '.path // ""' <<<"$exp_out")"
if jq -e '.ok == true and .copied == true and .saved == true' <<<"$exp_out" >/dev/null && [[ -s "$saved_png" ]]; then
  pass "export.sh copied to clipboard and saved timestamped PNG"
else
  fail "export.sh failed: $exp_out"
fi

# shellcheck disable=SC2088
recent_out="$(env "${TEST_ENV[@]}" "$ROOT_DIR/scripts/export.sh" --list-recent "~/Pictures/OmaSnap" --limit 6)"
if jq -e '.ok == true and (.items | length) == 1' <<<"$recent_out" >/dev/null; then
  pass "export.sh --list-recent returned saved capture item"
else
  fail "export.sh --list-recent failed: $recent_out"
fi

# 4g. record.sh lifecycle (status -> start gif -> status -> stop gif)
rec_idle="$(env "${TEST_ENV[@]}" "$ROOT_DIR/scripts/record.sh" status)"
if jq -e '.ok == true and .recording == false' <<<"$rec_idle" >/dev/null; then
  pass "record.sh status reports idle before recording"
else
  fail "record.sh idle status failed: $rec_idle"
fi

# shellcheck disable=SC2088
rec_start="$(env "${TEST_ENV[@]}" "$ROOT_DIR/scripts/record.sh" start region gif "~/Pictures/OmaSnap")"
if jq -e '.ok == true and .recording == true and .format == "gif"' <<<"$rec_start" >/dev/null; then
  pass "record.sh start launched recorder and tracked PID"
else
  fail "record.sh start failed: $rec_start"
fi

rec_active="$(env "${TEST_ENV[@]}" "$ROOT_DIR/scripts/record.sh" status)"
if jq -e '.ok == true and .recording == true and .pid > 0' <<<"$rec_active" >/dev/null; then
  pass "record.sh status reports active recording with PID"
else
  fail "record.sh active status failed: $rec_active"
fi

rec_stop="$(env "${TEST_ENV[@]}" "$ROOT_DIR/scripts/record.sh" stop)"
rec_gif_path="$(jq -r '.path // ""' <<<"$rec_stop")"
if jq -e '.ok == true and .recording == false and .stopped == true' <<<"$rec_stop" >/dev/null && [[ -s "$rec_gif_path" && "$rec_gif_path" == *.gif ]]; then
  pass "record.sh stop cleanly finalized recording and converted GIF"
else
  fail "record.sh stop failed: $rec_stop (path: $rec_gif_path)"
fi

# ----------------------------------------------------------------------------
# Summary
# ----------------------------------------------------------------------------
printf '\n============================================================\n'
printf 'OmaSnap validation summary: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
printf '============================================================\n'

if (( FAIL_COUNT > 0 )); then
  exit 1
fi
exit 0
