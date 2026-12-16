#!/usr/bin/env bash
# Scenario 6: the weekly audit summarizes the reminder log, files anomalies as
# ordinary follow-up work (never-left-none, repeated scan failures, failed cap
# notice, live scan failure), writes a durable report, prunes old log lines,
# stays silent when clean, and returns failure when filing fails.
set -u
ROOT=${ROOT:-/home/ubuntu/.no-mistakes/worktrees/569e49f768f4/01M9YYF78P8DN51WREA2F69HMS}
cd "$ROOT" || exit 1
. "$(dirname "$0")/lib.sh"

new_lab audit
add_task audit-task "Audited commitment" --body $'Owner: Numa\nFinish line: Audit\nNext action: Audit'
review accept-intake audit-task 88888888-8888-8888-8888-888888888888 >/dev/null 2>&1 || fail 'enroll'
ledger_before=$(sha256sum "$LAB/data/commitments.md")
now=$(date +%s)
mkdir -p "$STATE/.commitment-reminder"
chmod 700 "$STATE/.commitment-reminder"
log=$STATE/.commitment-reminder/decisions.log
{
  printf 'ts=%s iso=x id=old-task tier=none evidence=no_observable_progress previous=300 next=900 fired=0 cap=0\n' "$((now - 31*86400))"
  printf 'SUMMARY 3 2 1 1 0 2 0\n'
  printf 'ts=%s iso=x id=audit-stall tier=none evidence=no_observable_progress previous=300 next=900 fired=0 cap=0\n' "$((now - 2*86400))"
  printf 'ts=%s iso=x id=audit-stall tier=none evidence=no_observable_progress previous=900 next=2700 fired=0 cap=0\n' "$((now - 1*86400))"
  printf 'ts=%s iso=x id=audit-task tier=strong evidence=repo_head previous=300 next=300 fired=1 cap=0\n' "$((now - 3600))"
} > "$log"
chmod 600 "$log"
{
  printf 'ts=%s kind=scan_failed status=2\n' "$((now - 7200))"
  printf 'ts=%s kind=scan_failed status=2\n' "$((now - 7000))"
  printf 'ts=%s kind=discord_failed id=audit-task key=k\n' "$((now - 6000))"
} > "$STATE/.commitment-reminder/scan-failures.log"
chmod 600 "$STATE/.commitment-reminder/scan-failures.log"

echo '--- audit reports and files anomalies'
out=$(review audit 2>&1); rc=$?
expect_rc 'audit' 0 "$rc"
report=$LAB/data/commitment-audit/$(date -u +%Y-%m-%d).md
[ -f "$report" ] && pass 'durable weekly report written' || fail 'weekly report missing'
contains 'report has the summary line' 'commitment audit week=' "$(cat "$report")"
contains 'report names never-left-none' 'type=never_left_none' "$(cat "$report")"
contains 'report names repeated scan failures' 'type=repeated_scan_failures' "$(cat "$report")"
contains 'report names failed cap notice' 'type=discord_failed' "$(cat "$report")"
contains 'audit output names the never-left-none anomaly' 'never_left_none' "$out"
listed=$(axi list --file "$BACKLOG" 2>/dev/null)
contains 'never-left-none follow-up filed' 'commitment-audit-' "$listed"
contains 'scan-failure follow-up filed' 'scan-failures' "$listed"
contains 'discord follow-up filed' 'discord-notices' "$listed"
[ "$(sha256sum "$LAB/data/commitments.md")" = "$ledger_before" ] && pass 'audit left the enrollment ledger untouched' || fail 'audit changed the ledger'

echo '--- audit pruned lines past 30 days and kept recent ones'
not_contains 'old decision line pruned' 'id=old-task' "$(cat "$log")"
contains 'recent decision line kept' 'id=audit-stall' "$(cat "$log")"

echo '--- a live scan failure marker is itself an anomaly'
printf '2\n' > "$STATE/.commitment-review-failure"
out=$(review audit 2>&1); rc=$?
expect_rc 'audit with a live failure marker' 0 "$rc"
contains 'report names the live scan failure' 'type=scan_failing' "$(cat "$report")"
rm -f "$STATE/.commitment-review-failure"

echo '--- a clean audit is silent and writes no new report'
new_lab audit-clean
out=$(review audit 2>&1); rc=$?
expect_rc 'clean audit' 0 "$rc"
[ -z "$out" ] && pass 'clean audit printed nothing' || fail "clean audit printed: $out"
[ ! -d "$LAB/data/commitment-audit" ] && pass 'clean audit wrote no report' || fail 'clean audit wrote a report'

echo '--- filing failure makes the audit fail so the watcher can retry'
new_lab audit-fail
mkdir -p "$LAB/shim"
cat > "$LAB/shim/tasks-axi" <<'SH'
#!/usr/bin/env bash
printf 'tasks-axi %s\n' "$*" >> "$FM_TEST_AXI_LOG"
exit 1
SH
chmod +x "$LAB/shim/tasks-axi"
export FM_TEST_AXI_LOG=$LAB/axi.log
: > "$FM_TEST_AXI_LOG"
mkdir -p "$STATE/.commitment-reminder"
chmod 700 "$STATE/.commitment-reminder"
{
  printf 'ts=%s iso=x id=stall tier=none evidence=no_observable_progress previous=300 next=900 fired=0 cap=0\n' "$((now - 2*86400))"
  printf 'ts=%s iso=x id=stall tier=none evidence=no_observable_progress previous=900 next=2700 fired=0 cap=0\n' "$((now - 1*86400))"
} > "$STATE/.commitment-reminder/decisions.log"
chmod 600 "$STATE/.commitment-reminder/decisions.log"
out=$(PATH="$LAB/shim:$PATH" review audit 2>&1); rc=$?
[ "$rc" -ne 0 ] && pass 'audit fails when filing fails' || fail 'audit ignored the filing failure'
contains 'audit explains the filing failure' 'could not file finding' "$out"
contains 'audit really invoked tasks-axi' 'tasks-axi add' "$(cat "$FM_TEST_AXI_LOG")"

echo '--- a manual backlog backend makes the audit inert'
new_lab audit-manual
printf 'manual\n' > "$LAB/config/backlog-backend"
export FM_CONFIG_OVERRIDE=$LAB/config
mkdir -p "$STATE/.commitment-reminder"
chmod 700 "$STATE/.commitment-reminder"
printf 'ts=%s iso=x id=stall tier=none evidence=no_observable_progress previous=300 next=900 fired=0 cap=0\n' "$now" > "$STATE/.commitment-reminder/decisions.log"
chmod 600 "$STATE/.commitment-reminder/decisions.log"
: > "$FM_TEST_AXI_LOG"
out=$(PATH="$LAB/shim:$PATH" review audit 2>&1); rc=$?
expect_rc 'manual audit' 0 "$rc"
[ -z "$out" ] && pass 'manual audit silent' || fail "manual audit printed: $out"
out=$(PATH="$LAB/shim:$PATH" review scan 2>&1); rc=$?
expect_rc 'manual scan' 0 "$rc"
[ -z "$out" ] && pass 'manual scan silent' || fail "manual scan printed: $out"
out=$(PATH="$LAB/shim:$PATH" review ready 2>&1); rc=$?
expect_rc 'manual ready' 0 "$rc"
[ -z "$out" ] && pass 'manual ready silent' || fail "manual ready printed: $out"
review needed >/dev/null 2>&1; rc=$?
expect_rc 'manual needed' 1 "$rc"
review show-target audit-task >/dev/null 2>&1; rc=$?
expect_rc 'manual show-target' 3 "$rc"
[ ! -s "$FM_TEST_AXI_LOG" ] && pass 'manual backend never invoked tasks-axi' || fail "manual backend invoked tasks-axi: $(cat "$FM_TEST_AXI_LOG")"
unset FM_CONFIG_OVERRIDE

finish
