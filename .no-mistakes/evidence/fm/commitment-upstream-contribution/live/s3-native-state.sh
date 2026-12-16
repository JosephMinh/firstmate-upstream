#!/usr/bin/env bash
# Scenario 3: a scan over mixed native state publishes due rows, names an
# unreadable/vanished enrollment as unknown instead of dropping it, exits 2 for
# that failure, retires a done task's row while an unrelated queue row and its
# metadata survive, and ready orders urgent work first.
set -u
ROOT=${ROOT:-/home/ubuntu/.no-mistakes/worktrees/569e49f768f4/01M9YYF78P8DN51WREA2F69HMS}
cd "$ROOT" || exit 1
. "$(dirname "$0")/lib.sh"

new_lab native
body=$'Owner: Numa\nFinish line: Exercise native state\nNext action: Scan'
add_task urgent "Urgent native work" --priority 0 --body "$body"
add_task normal "Normal native work" --priority 3 --body "$body"
add_task settled "Settled native work" --priority 1 --body "$body"
add_task vanished "Vanishing native work" --priority 1 --body "$body"
n=1
for id in urgent normal settled vanished; do
  review accept-intake "$id" "$(printf '%08d-1111-1111-1111-111111111111' "$n")" >/dev/null 2>&1 || fail "enroll $id"
  n=$((n + 1))
done

echo '--- first scan with every native row readable'
out=$(review scan 2>&1); rc=$?
expect_rc 'first scan' 0 "$rc"
for id in urgent normal settled vanished; do
  contains "queue holds $id" "task=$id priority=" "$(cat "$STATE/.wake-queue")"
done

echo '--- settle one task, vanish another, and add an unrelated queue row'
axi start settled --file "$BACKLOG" >/dev/null
axi done settled --file "$BACKLOG" >/dev/null
axi rm vanished --file "$BACKLOG" >/dev/null
touch "$STATE/settled.meta"
bash -c '. bin/fm-wake-lib.sh; fm_wake_append check unrelated-key "unrelated row"' || fail 'could not append unrelated row'
unrelated=$(grep -F $'\tcheck\tunrelated-key\t' "$STATE/.wake-queue")
[ -n "$unrelated" ] && pass 'unrelated row queued' || fail 'unrelated row missing'

echo '--- scan reports the native read failure and keeps due rows'
out=$(review scan 2>&1); rc=$?
expect_rc 'scan with one vanished enrollment' 2 "$rc"
q=$(cat "$STATE/.wake-queue")
not_contains 'done task row retired' 'task=settled' "$q"
contains 'urgent row still queued' 'task=urgent' "$q"
contains 'normal row still queued' 'task=normal' "$q"
contains 'unrelated row survives' 'unrelated-key' "$q"
[ -f "$STATE/settled.meta" ] && pass 'done task metadata untouched' || fail 'done task metadata removed'
[ "$(grep -Fx "$unrelated" "$STATE/.wake-queue")" = "$unrelated" ] && pass 'unrelated row unchanged' || fail 'unrelated row rewritten'

echo '--- ready names the unknown enrollment and orders urgent first'
ready_out=$(review ready 2>&1); rc=$?
expect_rc 'ready' 0 "$rc"
contains 'ready names the vanished task as unknown' 'task=vanished native evidence unavailable' "$ready_out"
not_contains 'ready omits the done task' 'task=settled' "$ready_out"
urgent_line=$(printf '%s\n' "$ready_out" | grep -n 'task=urgent priority=0' | cut -d: -f1)
normal_line=$(printf '%s\n' "$ready_out" | grep -n 'task=normal priority=3' | cut -d: -f1)
[ -n "$urgent_line" ] && [ -n "$normal_line" ] && [ "$urgent_line" -lt "$normal_line" ] \
  && pass 'urgent task listed before normal task' || fail "ordering wrong (urgent=$urgent_line normal=$normal_line)"
contains 'unknown block follows the work list' 'COMMITMENT NATIVE READ UNKNOWN:' "$ready_out"

echo '--- a blocked task is not presented as next work'
add_task blocked-task "Blocked native work" --priority 0 --body "$body"
add_task blocker-task "Blocker native work" --body "$body"
review accept-intake blocked-task 99999999-1111-1111-1111-111111111111 >/dev/null 2>&1
axi block blocked-task --by blocker-task --file "$BACKLOG" >/dev/null
ready_out=$(review ready 2>&1)
not_contains 'ready omits the blocked task' 'task=blocked-task priority=' "$ready_out"

finish
