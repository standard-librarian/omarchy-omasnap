#!/usr/bin/env bash
# OmaSnap — Wayland/Hyprland capture backend
# Usage:
#   capture.sh region
#   capture.sh window
#   capture.sh screen
#   capture.sh file <existing-image-path>
#
# Prints a single JSON object on stdout:
#   {"ok":true,"path":"/run/user/.../snap-XXXXXX.png","mode":"region"}
#   {"ok":false,"error":"...","cancelled":false,"missing":[...]}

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

emit_ok() {
  local out_path="$1"
  local mode="$2"
  if command -v jq >/dev/null 2>&1; then
    jq -nc --arg path "$out_path" --arg mode "$mode" '{ok:true,path:$path,mode:$mode}'
  else
    printf '{"ok":true,"path":"%s","mode":"%s"}\n' "$(json_escape "$out_path")" "$(json_escape "$mode")"
  fi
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

make_temp_png() {
  local base_dir="${XDG_RUNTIME_DIR:-/tmp}/omasnap"
  mkdir -p "$base_dir"
  chmod 700 "$base_dir" 2>/dev/null || true
  local tmp_file
  tmp_file="$(mktemp "$base_dir/snap-XXXXXX")"
  local png_file="${tmp_file}.png"
  mv -f "$tmp_file" "$png_file"
  printf '%s' "$png_file"
}

main() {
  local mode="${1:-region}"
  local arg_path="${2:-}"

  case "$mode" in
    file)
      if [[ -z "$arg_path" ]]; then
        emit_error "No image path provided" false
      fi
      # Expand leading tilde safely
      # shellcheck disable=SC2088
      if [[ "$arg_path" == "~/"* ]]; then
        arg_path="${HOME}/${arg_path#\~/}"
      fi
      if [[ ! -f "$arg_path" || ! -r "$arg_path" ]]; then
        emit_error "Image file not found or unreadable: $arg_path" false
      fi
      emit_ok "$arg_path" "file"
      ;;

    region)
      require_cmds grim slurp
      local geometry=""
      if ! geometry="$(slurp 2>/dev/null)"; then
        emit_error "Selection cancelled" true
      fi
      geometry="${geometry//$'\r'/}"
      geometry="${geometry//$'\n'/}"
      if [[ -z "$geometry" ]]; then
        emit_error "Selection cancelled" true
      fi

      local out_file
      out_file="$(make_temp_png)"
      if ! grim -g "$geometry" "$out_file" 2>/dev/null; then
        rm -f -- "$out_file"
        emit_error "Failed to capture selected region with grim" false
      fi
      if [[ ! -s "$out_file" ]]; then
        rm -f -- "$out_file"
        emit_error "Captured image was empty" false
      fi
      emit_ok "$out_file" "region"
      ;;

    window)
      require_cmds grim hyprctl jq
      local win_json=""
      if ! win_json="$(hyprctl -j activewindow 2>/dev/null)"; then
        emit_error "Failed to query active window via hyprctl" false
      fi
      local geometry=""
      geometry="$(jq -r '
        if (.at | type) == "array" and (.size | type) == "array"
           and (.size[0] | tonumber? // 0) > 0 and (.size[1] | tonumber? // 0) > 0 then
          "\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"
        else
          ""
        end
      ' <<<"$win_json" 2>/dev/null || true)"

      if [[ -z "$geometry" ]]; then
        emit_error "No active Hyprland window found to capture" false
      fi

      local out_file
      out_file="$(make_temp_png)"
      if ! grim -g "$geometry" "$out_file" 2>/dev/null; then
        rm -f -- "$out_file"
        emit_error "Failed to capture active window with grim" false
      fi
      if [[ ! -s "$out_file" ]]; then
        rm -f -- "$out_file"
        emit_error "Captured window image was empty" false
      fi
      emit_ok "$out_file" "window"
      ;;

    screen)
      require_cmds grim
      local out_file
      out_file="$(make_temp_png)"
      local monitor=""
      if command -v hyprctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
        monitor="$(hyprctl -j monitors 2>/dev/null | jq -r '.[] | select(.focused == true) | .name' 2>/dev/null | head -n 1 || true)"
      fi

      if [[ -n "$monitor" ]]; then
        if ! grim -o "$monitor" "$out_file" 2>/dev/null; then
          if ! grim "$out_file" 2>/dev/null; then
            rm -f -- "$out_file"
            emit_error "Failed to capture screen with grim" false
          fi
        fi
      else
        if ! grim "$out_file" 2>/dev/null; then
          rm -f -- "$out_file"
          emit_error "Failed to capture screen with grim" false
        fi
      fi

      if [[ ! -s "$out_file" ]]; then
        rm -f -- "$out_file"
        emit_error "Captured screen image was empty" false
      fi
      emit_ok "$out_file" "screen"
      ;;

    *)
      emit_error "Unknown capture mode: $mode (expected region, window, screen, or file)" false
      ;;
  esac
}

main "$@"
