#!/usr/bin/env bash
# OmaSnap — Instant Tesseract OCR backend
# Usage:
#   ocr.sh                     # Captures a region via capture.sh, runs OCR, copies UTF-8 text
#   ocr.sh <image-path>        # Runs OCR on an existing image, copies UTF-8 text
#
# Prints a single JSON object on stdout:
#   {"ok":true,"chars":42,"preview":"...","empty":false}

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMP_IMAGE=""

cleanup() {
  if [[ -n "$TEMP_IMAGE" && -f "$TEMP_IMAGE" ]]; then
    rm -f -- "$TEMP_IMAGE"
  fi
}
trap cleanup EXIT

json_escape() {
  local s="${1:-}"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  printf '%s' "$s"
}

emit_error() {
  local message="$1"
  local cancelled="${2:-false}"
  shift 2 || true
  if command -v jq >/dev/null 2>&1; then
    if (( $# > 0 )); then
      jq -nc \
        --arg error "$message" \
        --argjson cancelled "$cancelled" \
        --args '{ok:false,error:$error,cancelled:$cancelled,missing:$ARGS.positional}' \
        -- "$@"
    else
      jq -nc \
        --arg error "$message" \
        --argjson cancelled "$cancelled" \
        '{ok:false,error:$error,cancelled:$cancelled}'
    fi
  else
    printf '{"ok":false,"error":"%s","cancelled":%s}\n' "$(json_escape "$message")" "$cancelled"
  fi
  exit 1
}

require_cmds() {
  local missing=()
  local cmd
  for cmd in "$@"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      missing+=("$cmd")
    fi
  done
  if (( ${#missing[@]} > 0 )); then
    emit_error "Missing required dependencies: ${missing[*]}" false "${missing[@]}"
  fi
}

main() {
  local image_path="${1:-}"

  require_cmds tesseract wl-copy jq

  if [[ -z "$image_path" || "$image_path" == "--region" ]]; then
    local cap_out=""
    if ! cap_out="$("$SCRIPT_DIR/capture.sh" region)"; then
      # Propagate structured capture error/cancellation verbatim if valid JSON
      if jq -e . <<<"$cap_out" >/dev/null 2>&1; then
        printf '%s\n' "$cap_out"
        exit 1
      fi
      emit_error "Region capture failed before OCR" false
    fi
    image_path="$(jq -r '.path // ""' <<<"$cap_out")"
    TEMP_IMAGE="$image_path"
  else
    # shellcheck disable=SC2088
    if [[ "$image_path" == "~/"* ]]; then
      image_path="${HOME}/${image_path#\~/}"
    fi
  fi

  if [[ -z "$image_path" || ! -f "$image_path" || ! -r "$image_path" ]]; then
    emit_error "Image not found for OCR: ${image_path:-<none>}" false
  fi

  local ocr_lang="${OMASNAP_OCR_LANG:-eng}"
  local raw_text=""
  if ! raw_text="$(tesseract "$image_path" stdout -l "$ocr_lang" --psm 6 2>/dev/null)"; then
    if ! raw_text="$(tesseract "$image_path" stdout 2>/dev/null)"; then
      emit_error "Tesseract failed to extract text" false
    fi
  fi

  # Strip trailing blank lines/carriage returns while keeping internal line breaks
  raw_text="${raw_text//$'\r'/}"
  while [[ "$raw_text" == *$'\n' || "$raw_text" == *" " || "$raw_text" == *$'\t' ]]; do
    raw_text="${raw_text%?}"
  done

  local chars="${#raw_text}"
  if (( chars == 0 )); then
    jq -nc '{ok:true,chars:0,preview:"",empty:true}'
    exit 0
  fi

  if ! printf '%s' "$raw_text" | wl-copy; then
    emit_error "Failed to copy OCR text with wl-copy" false
  fi

  local single_line="${raw_text//$'\n'/ }"
  local preview="$single_line"
  if (( ${#preview} > 80 )); then
    preview="${preview:0:77}..."
  fi

  if command -v notify-send >/dev/null 2>&1 && [[ "${OMASNAP_NOTIFY:-1}" == "1" ]]; then
    notify-send -a "OmaSnap" "OCR Copied (${chars} chars)" "$preview" >/dev/null 2>&1 || true
  fi

  jq -nc \
    --argjson chars "$chars" \
    --arg preview "$preview" \
    '{ok:true,chars:$chars,preview:$preview,empty:false}'
}

main "$@"
