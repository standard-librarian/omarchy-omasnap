#!/usr/bin/env bash
# OmaSnap — Export, clipboard copy, save, and recent captures helper
# Usage:
#   export.sh --input <png_file> [--copy] [--save] [--save-dir <dir>] [--notify]
#   export.sh --list-recent <dir> [--limit 6]
#
# Prints a single JSON object on stdout.

set -euo pipefail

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
  shift || true
  if command -v jq >/dev/null 2>&1; then
    if (( $# > 0 )); then
      jq -nc --arg error "$message" --args '{ok:false,error:$error,missing:$ARGS.positional}' -- "$@"
    else
      jq -nc --arg error "$message" '{ok:false,error:$error}'
    fi
  else
    printf '{"ok":false,"error":"%s"}\n' "$(json_escape "$message")"
  fi
  exit 1
}

expand_dir() {
  local d="${1:-${HOME}/Pictures/OmaSnap}"
  # shellcheck disable=SC2088
  if [[ "$d" == "~" ]]; then
    printf '%s' "$HOME"
  elif [[ "$d" == "~/"* ]]; then
    printf '%s/%s' "$HOME" "${d#\~/}"
  else
    printf '%s' "$d"
  fi
}

abbreviate_home() {
  local p="$1"
  if [[ "$p" == "${HOME}/"* ]]; then
    # shellcheck disable=SC2088
    printf '~/%s' "${p#"${HOME}/"}"
  else
    printf '%s' "$p"
  fi
}

list_recent() {
  local raw_dir="$1"
  local limit="${2:-6}"
  local dir
  dir="$(expand_dir "$raw_dir")"

  if ! [[ "$limit" =~ ^[0-9]+$ ]] || (( limit <= 0 )); then
    limit=6
  fi

  if [[ ! -d "$dir" ]]; then
    printf '{"ok":true,"items":[]}\n'
    return 0
  fi

  if ! command -v jq >/dev/null 2>&1; then
    emit_error "Missing required dependency: jq" "jq"
  fi

  local pngs=()
  shopt -s nullglob
  pngs=("$dir"/*.png)
  shopt -u nullglob

  if (( ${#pngs[@]} == 0 )); then
    printf '{"ok":true,"items":[]}\n'
    return 0
  fi

  local entries=()
  local f mtime
  for f in "${pngs[@]}"; do
    [[ -f "$f" ]] || continue
    if mtime="$(stat -c '%Y' -- "$f" 2>/dev/null)"; then
      :
    elif mtime="$(stat -f '%m' -- "$f" 2>/dev/null)"; then
      :
    else
      mtime="0"
    fi
    entries+=("${mtime}"$'\t'"${f}")
  done

  if (( ${#entries[@]} == 0 )); then
    printf '{"ok":true,"items":[]}\n'
    return 0
  fi

  local files=()
  while IFS= read -r f; do
    [[ -n "$f" && -f "$f" ]] || continue
    files+=("$f")
    if (( ${#files[@]} >= limit )); then
      break
    fi
  done < <(printf '%s\n' "${entries[@]}" | sort -rn -k1,1 | cut -f2-)

  if (( ${#files[@]} == 0 )); then
    printf '{"ok":true,"items":[]}\n'
    return 0
  fi

  jq -nc --args '{
    ok: true,
    items: [
      $ARGS.positional[] | {
        path: .,
        name: (split("/") | last)
      }
    ]
  }' -- "${files[@]}"
}

main() {
  local input_file=""
  local do_copy="false"
  local do_save="false"
  local do_notify="false"
  local save_dir="${HOME}/Pictures/OmaSnap"
  local list_dir=""
  local list_limit="6"

  while (( $# > 0 )); do
    case "$1" in
      --input)
        shift
        input_file="${1:-}"
        ;;
      --copy)
        do_copy="true"
        ;;
      --save)
        do_save="true"
        ;;
      --save-dir)
        shift
        save_dir="${1:-~/Pictures/OmaSnap}"
        ;;
      --notify)
        do_notify="true"
        ;;
      --list-recent)
        shift
        list_dir="${1:-~/Pictures/OmaSnap}"
        ;;
      --limit)
        shift
        list_limit="${1:-6}"
        ;;
      *)
        emit_error "Unknown argument: $1"
        ;;
    esac
    shift || true
  done

  if [[ -n "$list_dir" ]]; then
    list_recent "$list_dir" "$list_limit"
    exit 0
  fi

  if [[ -z "$input_file" ]]; then
    emit_error "Missing required --input <png_file>"
  fi

  # shellcheck disable=SC2088
  if [[ "$input_file" == "~/"* ]]; then
    input_file="${HOME}/${input_file#\~/}"
  fi

  if [[ ! -f "$input_file" || ! -s "$input_file" ]]; then
    emit_error "Input PNG not found or empty: $input_file"
  fi

  if [[ "$do_copy" != "true" && "$do_save" != "true" ]]; then
    do_copy="true"
  fi

  local copied="false"
  local saved="false"
  local saved_path=""

  if [[ "$do_copy" == "true" ]]; then
    if ! command -v wl-copy >/dev/null 2>&1; then
      emit_error "Missing required dependency: wl-copy" "wl-copy"
    fi
    if ! wl-copy --type image/png < "$input_file"; then
      emit_error "Failed to copy PNG to clipboard via wl-copy"
    fi
    copied="true"
  fi

  if [[ "$do_save" == "true" ]]; then
    local resolved_dir
    resolved_dir="$(expand_dir "$save_dir")"
    mkdir -p "$resolved_dir"

    local stamp
    stamp="$(date +%Y%m%d-%H%M%S)"
    local target="${resolved_dir}/omasnap-${stamp}.png"
    local suffix=1
    while [[ -e "$target" ]]; do
      target="${resolved_dir}/omasnap-${stamp}-${suffix}.png"
      suffix=$(( suffix + 1 ))
    done

    cp -f -- "$input_file" "$target"
    saved="true"
    saved_path="$target"
  fi

  local display_path=""
  if [[ -n "$saved_path" ]]; then
    display_path="$(abbreviate_home "$saved_path")"
  fi

  if [[ "$do_notify" == "true" ]] && command -v notify-send >/dev/null 2>&1; then
    if [[ "$saved" == "true" && "$copied" == "true" ]]; then
      notify-send -a "OmaSnap" "Copied & Saved" "$display_path" >/dev/null 2>&1 || true
    elif [[ "$saved" == "true" ]]; then
      notify-send -a "OmaSnap" "Saved Capture" "$display_path" >/dev/null 2>&1 || true
    elif [[ "$copied" == "true" ]]; then
      notify-send -a "OmaSnap" "Copied to Clipboard" "PNG ready to paste" >/dev/null 2>&1 || true
    fi
  fi

  if command -v jq >/dev/null 2>&1; then
    jq -nc \
      --argjson copied "$copied" \
      --argjson saved "$saved" \
      --arg path "$saved_path" \
      --arg displayPath "$display_path" \
      '{ok:true,copied:$copied,saved:$saved,path:$path,displayPath:$displayPath}'
  else
    printf '{"ok":true,"copied":%s,"saved":%s,"path":"%s","displayPath":"%s"}\n' \
      "$copied" "$saved" "$(json_escape "$saved_path")" "$(json_escape "$display_path")"
  fi
}

main "$@"
