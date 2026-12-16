#!/usr/bin/env bash
# Scenario 8: one real fm-watch.sh cycle invokes the commitment scan and
# surfaces its actionable row; another real cycle runs the due weekly audit,
# writes the report, queues the audit wake, and advances the weekly stamp; a
# failed audit backs its weekly stamp off to a retry within the hour instead of
# waiting another week.
set -u
ROOT=${ROOT:-/home/ubuntu/.no-mistakes/worktrees/569e49f768f4/01M9YYF78P8DN51WREA2F69HMS}
cd "$ROOT" || exit 1
. "$(dirname "$0")/lib.sh"

seed_audit_log() {
  local now
  now=$(date +%s)
  mkdir -p "$STATE/.commitment-reminder"
  chmod 700 "$STATE/.commitment-reminder"
  {
    printf 'ts=%s iso=x id=watch-stall tier=none evidence=no_observable_progress previous=300 next=900 fired=0 cap=0\n' "$((now - 2*86400))"
    printf 'ts=%s iso=x id=watch-stall tier=none evidence=no_observable_progress previous=900 next=2700 fired=0 cap=0\n' "$((now - 1*86400))"
  } > "$STATE/.commitment-reminder/decisions.log"
  chmod 600 "$STATE/.commitment-reminder/decisions.log"
}

old_audit_stamp() {
  : > "$STATE/.commitment-audit"
  touch -d "@$(( $(date +%s) - 8*86400 ))" "$STATE/.commitment-audit"
}

echo '=== watcher cycle invokes the commitment scan'
new_lab watch-cycle
add_task watch-1 "Watched commitment" --priority 2 --body $'Owner: Numa\nFinish line: Watch\nNext action: Watch'
review accept-intake watch-1 12121212-1212-1212-1212-121212121212 >/dev/null 2>&1 || fail 'enroll'
timeout 60 env FM_POLL=2 bash bin/fm-watch.sh > "$LAB/watch.out" 2>&1; rc=$?
[ "$rc" -eq 0 ] && pass 'watcher cycle exited on its wake' || fail "watcher rc=$rc"
out=$(cat "$LAB/watch.out")
contains 'watcher surfaced the commitment review' 'check: commitment-review' "$out"
q=$(cat "$STATE/.wake-queue")
contains 'queue holds the commitment review row' 'commitment-review:' "$q"

echo '=== watcher cycle runs the due weekly audit'
new_lab watch-audit
seed_audit_log
old_audit_stamp
timeout 60 env FM_POLL=2 bash bin/fm-watch.sh > "$LAB/watch.out" 2>&1; rc=$?
[ "$rc" -eq 0 ] && pass 'watcher cycle exited on its wake' || fail "watcher rc=$rc"
out=$(cat "$LAB/watch.out")
contains 'watcher surfaced the audit' 'check: commitment-audit' "$out"
q=$(cat "$STATE/.wake-queue")
contains 'queue holds the audit wake' 'commitment-audit' "$q"
[ -f "$LAB/data/commitment-audit/$(date -u +%Y-%m-%d).md" ] && pass 'weekly audit report written' || fail 'weekly audit report missing'
stamp_age=$(( $(date +%s) - $(stat -c %Y "$STATE/.commitment-audit") ))
[ "$stamp_age" -lt 300 ] && pass 'successful audit advanced the weekly stamp' || fail "stamp is $stamp_age seconds old"

echo '=== a failed audit retries within an hour'
new_lab watch-audit-fail
seed_audit_log
old_audit_stamp
printf 'not a directory\n' > "$LAB/data/commitment-audit"
timeout 60 env FM_POLL=2 bash bin/fm-watch.sh > "$LAB/watch.out" 2>&1; rc=$?
[ "$rc" -eq 0 ] && pass 'watcher cycle exited on its wake' || fail "watcher rc=$rc"
out=$(cat "$LAB/watch.out")
contains 'watcher reports the audit failure' 'commitment audit unavailable' "$out"
q=$(cat "$STATE/.wake-queue")
contains 'queue holds the failed-audit wake' 'commitment-audit-failed' "$q"
stamp_age=$(( $(date +%s) - $(stat -c %Y "$STATE/.commitment-audit") ))
remaining=$(( 604800 - stamp_age ))
[ "$remaining" -ge 3000 ] && [ "$remaining" -le 3700 ] \
  && pass "failed audit retries in about an hour (stamp age $stamp_age s, remaining $remaining s)" \
  || fail "failed audit retry is $remaining s away, not about an hour"

finish
