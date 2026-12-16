#!/usr/bin/env bash
# Scenario 1: an owner session enrolls a native task through accept-intake, the
# scan publishes a due review row, ready lists it, and cancel retires the
# enrollment, its pending wake, its ACK receipt, and its marker receipt.
set -u
cd "$(dirname "$0")/../.." 2>/dev/null || true
ROOT=${ROOT:-/home/ubuntu/.no-mistakes/worktrees/569e49f768f4/01M9YYF78P8DN51WREA2F69HMS}
cd "$ROOT" || exit 1
. "$(dirname "$0")/lib.sh"

new_lab enroll
add_task live-1 "Live commitment one" --priority 2 \
  --body $'Owner: Numa\nFinish line: Demonstrate live enrollment\nNext action: Run accept-intake'
request=11111111-1111-1111-1111-111111111111

echo '--- show-target prints the exact native row'
row=$(review show-target live-1); rc=$?
expect_rc 'show-target of an enrolled task' 0 "$rc"
contains 'row carries the task id' 'id: live-1' "$row"
digest=$(printf '%s\n' "$row" | sha256sum | cut -d' ' -f1)

echo '--- show-target refuses a task that does not exist'
review show-target no-such-task >/dev/null 2>&1; rc=$?
expect_rc 'show-target of a missing task' 3 "$rc"

echo '--- owner accept-intake enrolls the task'
out=$(review accept-intake live-1 "$request" 2>&1); rc=$?
expect_rc 'accept-intake as the lock owner' 0 "$rc"
ledger=$(cat "$LAB/data/commitments.md")
contains 'ledger records the v2 intake binding' "id=live-1" "$ledger"
contains 'ledger records the request reference' "request=$request" "$ledger"
contains 'ledger records the row digest' "digest=$digest" "$ledger"
[ ! -e "$STATE/.commitment-intake-acceptance" ] && pass 'acceptance tuple consumed' || fail 'acceptance tuple left behind'

echo '--- validate-intake proves the recorded binding'
review validate-intake live-1 "$request" "$digest" >/dev/null 2>&1; rc=$?
expect_rc 'validate-intake with the recorded tuple' 0 "$rc"
review validate-intake live-1 "$request" "$(printf 'x' | sha256sum | cut -d' ' -f1)" >/dev/null 2>&1; rc=$?
expect_rc 'validate-intake with a wrong digest' 3 "$rc"

echo '--- scan publishes one due row and ready lists the task'
out=$(review scan 2>&1); rc=$?
expect_rc 'scan' 0 "$rc"
contains 'scan reports the actionable row' 'actionable: commitment review due: task=live-1' "$out"
keys=$(queue_keys)
contains 'wake queue holds the commitment review key' 'commitment-review:' "$keys"
ready_out=$(review ready 2>&1); rc=$?
expect_rc 'ready' 0 "$rc"
contains 'ready lists the task' 'task=live-1 priority=2' "$ready_out"

echo '--- a second scan with a fresh marker does not republish'
before=$(wc -l < "$STATE/.wake-queue")
out=$(review scan 2>&1); rc=$?
after=$(wc -l < "$STATE/.wake-queue")
expect_rc 'throttled scan' 0 "$rc"
[ "$before" -eq "$after" ] && pass 'fresh marker bounded the rescan' || fail 'scan grew the queue while throttled'

echo '--- ACK receipt is recorded for the presented fingerprint'
fingerprint=$(awk -F '\t' '$3=="check"{k=$4; sub(/^commitment-review:/,"",k); print k; exit}' "$STATE/.wake-queue")
review record-ack live-1 "$fingerprint" >/dev/null 2>&1; rc=$?
expect_rc 'record-ack' 0 "$rc"
[ -s "$STATE/.commitment-review-acks/live-1" ] && pass 'ACK receipt persisted' || fail 'ACK receipt missing'

echo '--- cancel retires the enrollment and its receipts'
review cancel live-1 "$OWNER_PID" "$OWNER_GENERATION" "$request" >/dev/null 2>&1; rc=$?
expect_rc 'cancel as the lock owner' 0 "$rc"
contains 'ledger records the cancel' 'fm-commitment-cancel:v1 id=live-1' "$(cat "$LAB/data/commitments.md")"
not_contains 'marker receipt pruned' 'notified=live-1:' "$(cat "$STATE/.commitment-review")"
[ ! -e "$STATE/.commitment-review-acks/live-1" ] && pass 'ACK receipt cleared' || fail 'ACK receipt survived cancel'
not_contains 'pending wake row removed' 'task=live-1' "$(cat "$STATE/.wake-queue" 2>/dev/null)"
[ ! -e "$STATE/.commitment-reminder/live-1.state" ] && pass 'reminder cadence forgotten' || fail 'reminder cadence survived cancel'

echo '--- a wrong binding request is refused'
add_task live-2 "Live commitment two" --body $'Owner: Numa\nFinish line: Two\nNext action: Two'
review accept-intake live-2 22222222-2222-2222-2222-222222222222 >/dev/null 2>&1
out=$(review cancel live-2 "$OWNER_PID" "$OWNER_GENERATION" 33333333-3333-3333-3333-333333333333 2>&1); rc=$?
expect_rc 'cancel with a changed request reference' 3 "$rc"
contains 'cancel explains the binding change' 'binding changed' "$out"

finish
