#!/usr/bin/env bash
# Scenario 4: a silent commitment triples its reminder cycle at each firing up
# to the 24-hour cap, the cap sends exactly one Discord-interface notice per
# commitment per UTC day, and the notice is sent after the wake-queue lock is
# released.
set -u
ROOT=${ROOT:-/home/ubuntu/.no-mistakes/worktrees/569e49f768f4/01M9YYF78P8DN51WREA2F69HMS}
cd "$ROOT" || exit 1
. "$(dirname "$0")/lib.sh"

new_lab backoff
add_task silent-1 "Silent commitment" --body $'Owner: Numa\nFinish line: Stay silent\nNext action: Wait'
review accept-intake silent-1 66666666-6666-6666-6666-666666666666 >/dev/null 2>&1 || fail 'enroll'
sender=$LAB/sender.sh
cat > "$sender" <<'SH'
#!/usr/bin/env bash
kind= key= ; while [ "$#" -gt 0 ]; do case "$1" in send) shift ;; --kind) kind=${2:-}; shift 2 ;; --key) key=${2:-}; shift 2 ;; *) shift ;; esac; done
message=$(cat)
lock=${FM_WAKE_QUEUE_LOCK:-${FM_STATE_OVERRIDE:-$FM_HOME/state}/.wake-queue.lock}
if [ -e "$lock" ]; then wake_lock=held; else wake_lock=free; fi
printf 'kind=%s key=%s wake_lock=%s message=%s\n' "$kind" "$key" "$wake_lock" "$message" >> "$FM_TEST_SENDER_LOG"
SH
chmod +x "$sender"
export FM_COMMITMENT_DISCORD_SENDER=$sender
export FM_TEST_SENDER_LOG=$LAB/sender.log
: > "$FM_TEST_SENDER_LOG"

fire_again() {  # <cycle-seconds>
  truncate_queue
  age_marker 181
  age_reminder silent-1 "$1" "$1"
}

echo '--- first review fires immediately at the 300s floor'
out=$(review scan 2>&1); rc=$?
expect_rc 'baseline scan' 0 "$rc"
contains 'baseline scan fires' 'actionable: commitment review due: task=silent-1' "$out"
[ "$(state_value silent-1 cycle_interval)" = 300 ] && pass 'cycle starts at 300s' || fail "cycle=$(state_value silent-1 cycle_interval)"
last=$(tail -1 "$STATE/.commitment-reminder/decisions.log")
contains 'baseline decision is logged' 'fired=1 cap=0' "$last"

echo '--- a second scan before the interval is quiet'
before=$(wc -l < "$STATE/.commitment-reminder/decisions.log")
review scan >/dev/null 2>&1
after=$(wc -l < "$STATE/.commitment-reminder/decisions.log")
[ "$before" -eq "$after" ] && pass 'no reminder before the interval' || fail 'reminder fired early'

echo '--- a silent firing triples the cycle'
fire_again 300
out=$(review scan 2>&1); rc=$?
expect_rc 'silent firing scan' 0 "$rc"
[ "$(state_value silent-1 cycle_interval)" = 900 ] && pass 'cycle tripled 300 -> 900' || fail "cycle=$(state_value silent-1 cycle_interval)"
last=$(tail -1 "$STATE/.commitment-reminder/decisions.log")
contains 'tripled decision records previous=300 next=900' 'previous=300 next=900' "$last"

echo '--- the next silent firing triples again'
fire_again 900
review scan >/dev/null 2>&1
[ "$(state_value silent-1 cycle_interval)" = 2700 ] && pass 'cycle tripled 900 -> 2700' || fail "cycle=$(state_value silent-1 cycle_interval)"

echo '--- a firing at the 24-hour cap sends one notice for the UTC day'
truncate_queue
age_marker 181
age_reminder silent-1 86401 86400
sed -i 's/^cap_notice_day=.*/cap_notice_day=-/; s/^still_since=.*/still_since='"$(( $(date +%s) - 90000 ))"'/' "$STATE/.commitment-reminder/silent-1.state"
out=$(review scan 2>&1); rc=$?
expect_rc 'cap scan' 0 "$rc"
last=$(tail -1 "$STATE/.commitment-reminder/decisions.log")
contains 'cap decision is logged' 'fired=1 cap=1' "$last"
[ "$(wc -l < "$FM_TEST_SENDER_LOG")" -eq 1 ] && pass 'one cap notice sent' || fail 'cap notice count wrong'
notice=$(cat "$FM_TEST_SENDER_LOG")
contains 'notice uses the blocker kind' 'kind=blocker' "$notice"
contains 'notice key is commitment and day scoped' 'key=commitment-cap-' "$notice"
contains 'notice is sent outside the wake-queue lock' 'wake_lock=free' "$notice"
day=$(date -u +%Y%m%d)
[ "$(state_value silent-1 cap_notice_day)" = "$day" ] && pass 'cap notice day recorded' || fail 'cap notice day not recorded'

echo '--- a second cap firing on the same UTC day sends no second notice'
truncate_queue
age_marker 181
age_reminder silent-1 86401 86400
review scan >/dev/null 2>&1
[ "$(wc -l < "$FM_TEST_SENDER_LOG")" -eq 1 ] && pass 'same-day cap notice suppressed' || fail 'same-day notice repeated'

echo '--- a new UTC day sends a new notice with a different day key'
truncate_queue
age_marker 181
age_reminder silent-1 86401 86400
sed -i 's/^cap_notice_day=.*/cap_notice_day=19700101/' "$STATE/.commitment-reminder/silent-1.state"
review scan >/dev/null 2>&1
[ "$(wc -l < "$FM_TEST_SENDER_LOG")" -eq 2 ] && pass 'next-day cap notice sent' || fail 'next-day notice missing'
first_key=$(sed -n 1p "$FM_TEST_SENDER_LOG" | sed -n 's/.*key=\([^ ]*\).*/\1/p')
second_key=$(sed -n 2p "$FM_TEST_SENDER_LOG" | sed -n 's/.*key=\([^ ]*\).*/\1/p')
case "$first_key" in *-"$day") pass 'notice key carries the UTC day' ;; *) fail "notice key lacks the UTC day: $first_key" ;; esac
[ "$first_key" = "$second_key" ] && pass 'same UTC day keeps the same notice key' || fail 'same-day key changed'

finish
