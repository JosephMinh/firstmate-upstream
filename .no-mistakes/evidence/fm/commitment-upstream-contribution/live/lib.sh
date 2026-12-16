#!/usr/bin/env bash
# Shared setup for the live commitment-review scenarios. Each scenario runs
# against a real marked lab home (bin/fm-lab-home.sh), the real tasks-axi
# markdown backend, the real clock, and the real bin/fm-commitment-review.sh.
set -u
ROOT=${ROOT:-$PWD}
LABS=()
FAILED=0

cleanup_labs() {
  local lab
  for lab in "${LABS[@]:-}"; do
    [ -n "$lab" ] && rm -rf -- "$lab"
  done
}
trap cleanup_labs EXIT

harness_ancestor() {
  local pid=$$ comm
  while [ -n "$pid" ] && [ "$pid" != 0 ]; do
    comm=$(ps -o comm= -p "$pid" 2>/dev/null | tr -d ' ')
    case "$comm" in
      pi|claude|omp|codex|cursor-agent|opencode|grok) printf '%s\n' "$pid"; return 0 ;;
    esac
    pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
  done
  return 1
}

new_lab() {  # <label>
  local label=$1
  LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX") || exit 1
  "$ROOT/bin/fm-lab-home.sh" create "$LAB" >/dev/null || exit 1
  LABS+=("$LAB")
  export FM_HOME=$LAB FM_STATE_OVERRIDE=$LAB/state FM_DATA_OVERRIDE=$LAB/data
  unset FM_TASK_ID FM_CONFIG_OVERRIDE FM_PROJECTS_OVERRIDE FM_ROOT_OVERRIDE
  unset FM_COMMITMENT_DISCORD_SENDER FM_COMMITMENT_NODE_BIN
  mkdir -p "$LAB/state" "$LAB/data" "$LAB/config"
  BACKLOG=$LAB/data/backlog.md
  STATE=$LAB/state
  OWNER_PID=$(harness_ancestor) || { printf 'no harness ancestor\n' >&2; exit 1; }
  OWNER_GENERATION="gen-$label-$$"
  printf '%s\n' "$OWNER_PID" > "$STATE/.lock"
  printf 'build=live-validation\n%s\ngeneration=%s phase=active\n' "$OWNER_PID" "$OWNER_GENERATION" \
    > "$STATE/.pi-watch-extension-loaded"
  printf 'lab=%s owner=%s generation=%s\n' "$LAB" "$OWNER_PID" "$OWNER_GENERATION"
}

axi() { TASKS_AXI_BACKEND=markdown tasks-axi "$@"; }

add_task() {  # <id> <title> [tasks-axi flags...]
  local id=$1 title=$2
  shift 2
  axi add "$id" "$title" "$@" --file "$BACKLOG" >/dev/null
}

review() { bash "$ROOT/bin/fm-commitment-review.sh" "$@"; }

pass() { printf 'PASS: %s\n' "$*"; }
fail() { printf 'FAIL: %s\n' "$*"; FAILED=1; }
note() { printf 'NOTE: %s\n' "$*"; }

expect_rc() {  # <description> <expected> <actual>
  if [ "$3" -eq "$2" ]; then pass "$1 (rc=$3)"; else fail "$1 (expected rc=$2, got rc=$3)"; fi
}

contains() {  # <description> <needle> <haystack>
  case "$3" in *"$2"*) pass "$1" ;; *) fail "$1 (missing '$2')" ;; esac
}

not_contains() {  # <description> <needle> <haystack>
  case "$3" in *"$2"*) fail "$1 (unexpected '$2')" ;; *) pass "$1" ;; esac
}

queue_keys() { awk -F '\t' '{print $4}' "$STATE/.wake-queue" 2>/dev/null; }
truncate_queue() { : > "$STATE/.wake-queue"; }
age_marker() {  # <seconds>
  touch -d "@$(( $(date +%s) - $1 ))" "$STATE/.commitment-review"
}
age_reminder() {  # <id> <seconds> [cycle]
  local file=$STATE/.commitment-reminder/$1.state now=$(( $(date +%s) - $2 )) cycle=${3:-}
  sed -i "s/^last_reminder_at=.*/last_reminder_at=$now/; s/^anchor_at=.*/anchor_at=$now/" "$file"
  [ -z "$cycle" ] || sed -i "s/^cycle_interval=.*/cycle_interval=$cycle/; s/^interval=.*/interval=$cycle/" "$file"
}
state_value() {  # <id> <key>
  sed -n "s/^$2=//p" "$STATE/.commitment-reminder/$1.state" | tail -1
}
finish() {
  printf 'RESULT: %s\n' "$([ "$FAILED" -eq 0 ] && echo PASS || echo FAIL)"
  return "$FAILED"
}
