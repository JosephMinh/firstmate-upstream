#!/usr/bin/env bash
# Scenario 5: only strong evidence (repo HEAD or a declared artifact's content)
# and action evidence reset the reminder cycle; body edits, file mtimes, and
# heartbeat/status files never do, and a silent firing keeps tripling instead.
set -u
ROOT=${ROOT:-/home/ubuntu/.no-mistakes/worktrees/569e49f768f4/01M9YYF78P8DN51WREA2F69HMS}
cd "$ROOT" || exit 1
. "$(dirname "$0")/lib.sh"

new_lab evidence
repo=$LAB/repo
mkdir -p "$repo"
git -C "$repo" init -q
git -C "$repo" config user.email live@example.invalid
git -C "$repo" config user.name Live
printf 'one\n' > "$repo/tracked.txt"
printf 'artifact one\n' > "$repo/artifact.txt"
git -C "$repo" add -A
git -C "$repo" commit -qm 'initial'
add_task ev-1 "Evidence commitment" --body "$(printf 'Owner: Numa\nFinish line: Evidence rules\nNext action: Continue\nWorktree: %s\nArtifact: artifact.txt' "$repo")"
review accept-intake ev-1 77777777-7777-7777-7777-777777777777 >/dev/null 2>&1 || fail 'enroll'

refire() {  # <cycle>
  truncate_queue
  age_marker 181
  age_reminder ev-1 "$(( $1 + 1 ))" "$1"
}
last_decision() { tail -1 "$STATE/.commitment-reminder/decisions.log"; }

echo '--- baseline records native, repo, and artifact state'
review scan >/dev/null 2>&1
[ "$(state_value ev-1 cycle_interval)" = 300 ] && pass 'baseline cycle 300' || fail 'baseline cycle'
head_before=$(state_value ev-1 repo_head)
[ "$head_before" != - ] && pass 'repo HEAD recorded' || fail 'repo HEAD not recorded'
[ "$(state_value ev-1 artifacts_paths)" != - ] && pass 'artifact paths recorded' || fail 'artifact paths not recorded'

echo '--- a free-text body edit is not evidence'
refire 300
axi update ev-1 --body "$(printf 'Owner: Numa\nFinish line: Evidence rules\nNext action: Continue\nWorktree: %s\nArtifact: artifact.txt\nStatus: long free-text note that is not progress' "$repo")" --file "$BACKLOG" >/dev/null
review scan >/dev/null 2>&1
line=$(last_decision)
contains 'body edit keeps tier none' 'tier=none' "$line"
[ "$(state_value ev-1 cycle_interval)" = 900 ] && pass 'body edit did not reset the cycle (300 -> 900)' || fail "cycle=$(state_value ev-1 cycle_interval)"

echo '--- mtimes and heartbeat files are not evidence'
refire 900
touch "$repo/artifact.txt" "$BACKLOG" "$STATE/ev-1.heartbeat" "$STATE/ev-1.status"
printf 'status: working\n' > "$STATE/ev-1.status"
review scan >/dev/null 2>&1
line=$(last_decision)
contains 'touch/heartbeat keeps tier none' 'tier=none' "$line"
[ "$(state_value ev-1 cycle_interval)" = 2700 ] && pass 'touch did not reset the cycle (900 -> 2700)' || fail "cycle=$(state_value ev-1 cycle_interval)"

echo '--- a repo HEAD change is strong evidence and resets to 300'
refire 2700
printf 'two\n' >> "$repo/tracked.txt"
git -C "$repo" commit -qam 'change head'
review scan >/dev/null 2>&1
line=$(last_decision)
contains 'HEAD change is strong evidence' 'tier=strong evidence=repo_head' "$line"
[ "$(state_value ev-1 cycle_interval)" = 300 ] && pass 'HEAD change reset the cycle to 300' || fail "cycle=$(state_value ev-1 cycle_interval)"

echo '--- a declared artifact content change is strong evidence'
refire 300
printf 'artifact two\n' > "$repo/artifact.txt"
review scan >/dev/null 2>&1
line=$(last_decision)
contains 'artifact change is strong evidence' 'tier=strong evidence=artifact_sha256' "$line"
[ "$(state_value ev-1 cycle_interval)" = 300 ] && pass 'artifact change reset the cycle to 300' || fail "cycle=$(state_value ev-1 cycle_interval)"

echo '--- a native priority change is action evidence'
refire 300
axi update ev-1 --priority 1 --file "$BACKLOG" >/dev/null
review scan >/dev/null 2>&1
line=$(last_decision)
contains 'priority change is action evidence' 'tier=action evidence=native:priority' "$line"
[ "$(state_value ev-1 cycle_interval)" = 300 ] && pass 'priority change reset the cycle to 300' || fail "cycle=$(state_value ev-1 cycle_interval)"

finish
