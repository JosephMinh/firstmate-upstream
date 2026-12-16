#!/usr/bin/env bash
# Scenario 2 (adversarial): a task worker, a secondmate home, a stale
# generation, and a foreign lock all try to write an enrollment or cancel one,
# while read-only scan/ready stay available in those same roles.
set -u
ROOT=${ROOT:-/home/ubuntu/.no-mistakes/worktrees/569e49f768f4/01M9YYF78P8DN51WREA2F69HMS}
cd "$ROOT" || exit 1
. "$(dirname "$0")/lib.sh"

new_lab roles
add_task guard-1 "Guarded commitment" --body $'Owner: Numa\nFinish line: Refuse bad roles\nNext action: Try'
request=44444444-4444-4444-4444-444444444444

echo '--- a task worker is refused even though the lock ancestry would pass'
out=$(FM_TASK_ID=worker-7 review accept-intake guard-1 "$request" 2>&1); rc=$?
expect_rc 'accept-intake with FM_TASK_ID' 3 "$rc"
contains 'refusal names the task worker' 'task worker cannot manage commitments' "$out"
[ ! -e "$STATE/.commitment-intake-acceptance" ] && pass 'no acceptance tuple written' || fail 'acceptance tuple written for a worker'
[ ! -e "$LAB/data/commitments.md" ] && pass 'no ledger written' || fail 'ledger written for a worker'

echo '--- intake and cancel enforce the same role'
out=$(FM_TASK_ID=worker-7 review intake guard-1 "$request" 2>&1); rc=$?
expect_rc 'intake with FM_TASK_ID' 3 "$rc"
contains 'intake refusal names the task worker' 'task worker cannot manage commitments' "$out"
out=$(FM_TASK_ID=worker-7 review cancel guard-1 "$OWNER_PID" "$OWNER_GENERATION" "$request" 2>&1); rc=$?
expect_rc 'cancel with FM_TASK_ID' 3 "$rc"
contains 'cancel refusal names the task worker' 'task worker cannot manage commitments' "$out"

echo '--- a secondmate home is refused'
: > "$LAB/.fm-secondmate-home"
out=$(review accept-intake guard-1 "$request" 2>&1); rc=$?
expect_rc 'accept-intake in a secondmate home' 3 "$rc"
contains 'refusal names the secondmate home' 'secondmate home cannot manage commitments' "$out"
rm -f "$LAB/.fm-secondmate-home"

echo '--- read-only commands stay available in those roles'
out=$(FM_TASK_ID=worker-7 review scan 2>&1); rc=$?
expect_rc 'scan with FM_TASK_ID' 0 "$rc"
out=$(FM_TASK_ID=worker-7 review ready 2>&1); rc=$?
expect_rc 'ready with FM_TASK_ID' 0 "$rc"
out=$(FM_TASK_ID=worker-7 review needed 2>&1); rc=$?
expect_rc 'needed with FM_TASK_ID (no enrollment yet)' 1 "$rc"
: > "$LAB/.fm-secondmate-home"
review scan >/dev/null 2>&1; rc=$?
expect_rc 'scan in a secondmate home' 0 "$rc"
rm -f "$LAB/.fm-secondmate-home"

echo '--- a stale generation is refused'
out=$(review validate-owner not-the-generation 2>&1); rc=$?
expect_rc 'validate-owner with a stale generation' 3 "$rc"
out=$(review accept-intake guard-1 "$request" 2>&1); rc=$?
expect_rc 'sanity: the real owner still enrolls' 0 "$rc"

echo '--- a foreign lock pid is refused for writes'
# Keep the real marker generation, but point the lock at a live non-harness pid.
old_lock=$(cat "$STATE/.lock")
printf '1\n' > "$STATE/.lock"
out=$(review accept-intake guard-1 55555555-5555-5555-5555-555555555555 2>&1); rc=$?
expect_rc 'accept-intake under a foreign lock' 3 "$rc"
printf '%s\n' "$old_lock" > "$STATE/.lock"

finish
