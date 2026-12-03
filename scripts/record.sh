#!/usr/bin/env bash
# OmaSnap — Wayland screen & region recorder backend
# Usage:
#   record.sh start [region|screen] [mp4|gif] [save_dir]
#   record.sh stop
#   record.sh status
#
# Tracks PID & metadata in ${XDG_RUNTIME_DIR:-/tmp}/omasnap-rec.{pid,meta}

set -euo pipefail

RUNTIME_BASE="${XDG_RUNTIME_DIR:-/tmp}"
PID_FILE="${RUNTIME_BASE}/omasnap-rec.pid"
META_FILE="${RUNTIME_BASE}/omasnap-rec.meta"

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

expand_dir() {
  local d="${1:-${HOME}/Pictures/OmaSnap}"
  if [[ "$d" == "~" ]]; then
    printf '%s' "$HOME"
  # shellcheck disable=SC2088
  elif [[ "$d" == "~/"* ]]; then
    printf '%s/%s' "$HOME" "${d#\~/}"
  else
    printf '%s' "$d"
  fi
}

is_pid_running() {
  local pid="${1:-}"
  [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null
}

clean_state() {
  rm -f -- "$PID_FILE" "$META_FILE"
}

cmd_status() {
  if [[ ! -f "$PID_FILE" ]]; then
    clean_state
    printf '{"ok":true,"recording":false,"elapsed":0}\n'
    return 0
  fi

  local pid=""
  pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  if ! is_pid_running "$pid"; then
    clean_state
    printf '{"ok":true,"recording":false,"elapsed":0}\n'
    return 0
  fi

  local now
  now="$(date +%s)"
  local started_at="$now"
  local mode="region"
  local format="mp4"
  local output=""

  if [[ -f "$META_FILE" ]] && command -v jq >/dev/null 2>&1; then
    started_at="$(jq -r '.startedAt // 0' "$META_FILE" 2>/dev/null || printf '%s' "$now")"
    mode="$(jq -r '.mode // "region"' "$META_FILE" 2>/dev/null || printf 'region')"
    format="$(jq -r '.format // "mp4"' "$META_FILE" 2>/dev/null || printf 'mp4')"
    output="$(jq -r '.output // ""' "$META_FILE" 2>/dev/null || true)"
  fi

  local elapsed=0
  if [[ "$started_at" =~ ^[0-9]+$ ]] && (( started_at > 0 && now >= started_at )); then
    elapsed=$(( now - started_at ))
  fi

  if command -v jq >/dev/null 2>&1; then
    jq -nc \
      --argjson pid "$pid" \
      --argjson elapsed "$elapsed" \
      --arg mode "$mode" \
      --arg format "$format" \
      --arg output "$output" \
      '{ok:true,recording:true,pid:$pid,elapsed:$elapsed,mode:$mode,format:$format,output:$output}'
  else
    printf '{"ok":true,"recording":true,"pid":%s,"elapsed":%s,"mode":"%s","format":"%s","output":"%s"}\n' \
      "$pid" "$elapsed" "$(json_escape "$mode")" "$(json_escape "$format")" "$(json_escape "$output")"
  fi
}

cmd_start() {
  local mode="${1:-region}"
  local format="${2:-mp4}"
  local raw_save_dir="${3:-~/Pictures/OmaSnap}"

  if [[ "$mode" != "region" && "$mode" != "screen" ]]; then
    emit_error "Invalid record mode: $mode (expected region or screen)" false
  fi
  if [[ "$format" != "mp4" && "$format" != "gif" ]]; then
    emit_error "Invalid record format: $format (expected mp4 or gif)" false
  fi

  if [[ -f "$PID_FILE" ]]; then
    local existing_pid=""
    existing_pid="$(cat "$PID_FILE" 2>/dev/null || true)"
    if is_pid_running "$existing_pid"; then
      emit_error "A recording is already in progress (PID $existing_pid)" false
    fi
    clean_state
  fi

  local deps=(wf-recorder jq)
  if [[ "$mode" == "region" ]]; then
    deps+=(slurp)
  fi
  if [[ "$format" == "gif" ]]; then
    deps+=(ffmpeg)
  fi
  require_cmds "${deps[@]}"

  local save_dir
  save_dir="$(expand_dir "$raw_save_dir")"
  mkdir -p "$save_dir"

  local stamp
  stamp="$(date +%Y%m%d-%H%M%S)"
  local raw_output="${save_dir}/omasnap-rec-${stamp}.mp4"
  local final_output="$raw_output"
  if [[ "$format" == "gif" ]]; then
    final_output="${save_dir}/omasnap-rec-${stamp}.gif"
  fi

  local rec_args=(-f "$raw_output")

  if [[ "$mode" == "region" ]]; then
    local geometry=""
    if ! geometry="$(slurp 2>/dev/null)"; then
      emit_error "Recording selection cancelled" true
    fi
    geometry="${geometry//$'\r'/}"
    geometry="${geometry//$'\n'/}"
    if [[ -z "$geometry" ]]; then
      emit_error "Recording selection cancelled" true
    fi
    rec_args+=(-g "$geometry")
  else
    local monitor=""
    if command -v hyprctl >/dev/null 2>&1; then
      monitor="$(hyprctl -j monitors 2>/dev/null | jq -r '.[] | select(.focused == true) | .name' 2>/dev/null | head -n 1 || true)"
    fi
    if [[ -n "$monitor" ]]; then
      rec_args+=(-o "$monitor")
    fi
  fi

  nohup wf-recorder "${rec_args[@]}" >/dev/null 2>&1 &
  local pid=$!
  local started_at
  started_at="$(date +%s)"

  printf '%s\n' "$pid" > "$PID_FILE"
  jq -nc \
    --argjson pid "$pid" \
    --argjson startedAt "$started_at" \
    --arg mode "$mode" \
    --arg format "$format" \
    --arg rawOutput "$raw_output" \
    --arg output "$final_output" \
    '{pid:$pid,startedAt:$startedAt,mode:$mode,format:$format,rawOutput:$rawOutput,output:$output}' > "$META_FILE"

  jq -nc \
    --argjson pid "$pid" \
    --argjson startedAt "$started_at" \
    --arg mode "$mode" \
    --arg format "$format" \
    --arg output "$final_output" \
    '{ok:true,recording:true,pid:$pid,startedAt:$startedAt,mode:$mode,format:$format,output:$output}'
}

cmd_stop() {
  if [[ ! -f "$PID_FILE" ]]; then
    clean_state
    printf '{"ok":true,"recording":false,"stopped":false,"path":""}\n'
    return 0
  fi

  local pid=""
  pid="$(cat "$PID_FILE" 2>/dev/null || true)"

  local format="mp4"
  local raw_output=""
  local final_output=""
  if [[ -f "$META_FILE" ]] && command -v jq >/dev/null 2>&1; then
    format="$(jq -r '.format // "mp4"' "$META_FILE" 2>/dev/null || printf 'mp4')"
    raw_output="$(jq -r '.rawOutput // ""' "$META_FILE" 2>/dev/null || true)"
    final_output="$(jq -r '.output // ""' "$META_FILE" 2>/dev/null || true)"
  fi

  if is_pid_running "$pid"; then
    kill -INT "$pid" 2>/dev/null || true
    local tries=0
    while is_pid_running "$pid" && (( tries < 50 )); do
      sleep 0.1
      tries=$(( tries + 1 ))
    done
    if is_pid_running "$pid"; then
      kill -TERM "$pid" 2>/dev/null || true
    fi
  fi

  clean_state

  local delivered_path="$final_output"
  if [[ "$format" == "gif" && -n "$raw_output" && -f "$raw_output" ]]; then
    if command -v ffmpeg >/dev/null 2>&1; then
      if ffmpeg -y -i "$raw_output" \
        -vf "fps=15,scale=1280:-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse" \
        "$final_output" >/dev/null 2>&1; then
        rm -f -- "$raw_output"
      else
        delivered_path="$raw_output"
      fi
    else
      delivered_path="$raw_output"
    fi
  elif [[ -z "$delivered_path" && -n "$raw_output" ]]; then
    delivered_path="$raw_output"
  fi

  if [[ -n "$delivered_path" ]] && command -v notify-send >/dev/null 2>&1 && [[ "${OMASNAP_NOTIFY:-1}" == "1" ]]; then
    local display_path="$delivered_path"
    if [[ "$display_path" == "${HOME}/"* ]]; then
      # shellcheck disable=SC2088
      display_path="~/${display_path#"${HOME}/"}"
    fi
    notify-send -a "OmaSnap" "Recording Saved" "$display_path" >/dev/null 2>&1 || true
  fi

  if command -v jq >/dev/null 2>&1; then
    jq -nc \
      --arg path "$delivered_path" \
      --arg format "$format" \
      '{ok:true,recording:false,stopped:true,path:$path,format:$format}'
  else
    printf '{"ok":true,"recording":false,"stopped":true,"path":"%s","format":"%s"}\n' \
      "$(json_escape "$delivered_path")" "$(json_escape "$format")"
  fi
}

main() {
  local action="${1:-status}"
  shift || true

  case "$action" in
    start)  cmd_start "$@" ;;
    stop)   cmd_stop ;;
    status) cmd_status ;;
    *)      emit_error "Unknown record action: $action (expected start, stop, or status)" false ;;
  esac
}

main "$@"
