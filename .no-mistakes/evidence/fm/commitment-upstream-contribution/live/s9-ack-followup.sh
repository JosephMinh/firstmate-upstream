#!/usr/bin/env bash
# Scenario 9: a pending unconsumed row stays one notice, and the 300-second
# follow-up is measured from the owner-only ACK receipt for the current native
# fingerprint, not from an older reminder or a stale receipt.
set -u
ROOT=${ROOT:-/home/ubuntu/.no-mistakes/worktrees/569e49f768f4/01M9YYF78P8DN51WREA2F69HMS}
cd "$ROOT" || exit 1
. "$(dirname "$0")/lib.sh"

new_lab ack
add_task ack-1 "Acknowledged commitment" --body $'Owner: Numa\nFinish line: ACK\nNext action: ACK'
review accept-intake ack-1 abababab-abab-abab-abab-abababababab >/dev/null 2>&1 || fail 'enroll'
review scan >/dev/null 2>&1
fp=$(awk -F '\t' '$3=="check"{k=$4; sub(/^commitment-review:/,"",k); print k; exit}' "$STATE/.wake-queue")
[ -n "$fp" ] && pass 'review row published with a fingerprint' || fail 'no review row'
rows() { grep -c 'commitment-review:' "$STATE/.wake-queue" 2>/dev/null || true; }

echo '--- an unconsumed pending row is not duplicated'
age_marker 181
review scan >/dev/null 2>&1
[ "$(rows)" -eq 1 ] && pass 'pending row stayed one notice' || fail "queue has $(rows) review rows"

echo '--- a fresh ACK receipt defers the follow-up past an older reminder'
truncate_queue
age_marker 181
sed -i 's/^last_reminder_at=.*/last_reminder_at='"$(( $(date +%s) - 400 ))"'/; s/^anchor_at=.*/anchor_at='"$(( $(date +%s) - 400 ))"'/' "$STATE/.commitment-reminder/ack-1.state"
review record-ack ack-1 "$fp" >/dev/null 2>&1
review scan >/dev/null 2>&1
[ "$(rows)" -eq 0 ] && pass 'fresh ACK held the follow-up' || fail 'follow-up ignored the ACK'

echo '--- once 300 seconds pass from the receipt, the follow-up is due'
ack_file=$STATE/.commitment-review-acks/ack-1
printf '%s\t%s\n' "$fp" "$(( $(date +%s) - 301 ))" > "$ack_file"
age_marker 181
review scan >/dev/null 2>&1
[ "$(rows)" -eq 1 ] && pass 'follow-up fired 300s after the ACK receipt' || fail 'follow-up did not use the ACK receipt'

echo '--- a receipt for a different fingerprint is not an ACK'
truncate_queue
age_marker 181
printf '%s\t%s\n' "00000000000000000000000000000000" "$(( $(date +%s) - 301 ))" > "$ack_file"
sed -i 's/^last_reminder_at=.*/last_reminder_at='"$(( $(date +%s) - 400 ))"'/; s/^anchor_at=.*/anchor_at='"$(( $(date +%s) - 400 ))"'/; s/^cycle_interval=.*/cycle_interval=300/; s/^interval=.*/interval=300/' "$STATE/.commitment-reminder/ack-1.state"
review scan >/dev/null 2>&1
[ "$(rows)" -eq 1 ] && pass 'stale receipt did not defer the due reminder' || fail 'stale receipt deferred the reminder'

finish
