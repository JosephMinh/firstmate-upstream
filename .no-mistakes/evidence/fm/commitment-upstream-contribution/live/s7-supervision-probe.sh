#!/usr/bin/env bash
# Scenario 7: the supervision probe reports an active commitment as a need
# source, exposes that result as FM_SUP_COMMITMENT_NEEDED when it decides, and
# does not fork the commitment probe at all when in-flight work, an x-watch
# shim, or a registered check already decides that supervision is needed.
set -u
ROOT=${ROOT:-/home/ubuntu/.no-mistakes/worktrees/569e49f768f4/01M9YYF78P8DN51WREA2F69HMS}
cd "$ROOT" || exit 1
. "$(dirname "$0")/lib.sh"

new_lab supervision
add_task sup-1 "Supervised commitment" --body $'Owner: Numa\nFinish line: Supervision\nNext action: Probe'
review accept-intake sup-1 99999999-9999-9999-9999-999999999999 >/dev/null 2>&1 || fail 'enroll'

probe() {  # <label> [trace-file]
  local label=$1 trace=${2:-}
  if [ -n "$trace" ]; then
    bash -x -c '. bin/fm-supervision-lib.sh; fm_supervision_status "$1"; printf "NEEDED=%s COMMITMENT=%s IN_FLIGHT=%s SOURCES=%s CHECKS=%s\n" "$FM_SUP_NEEDED" "$FM_SUP_COMMITMENT_NEEDED" "$FM_SUP_IN_FLIGHT" "$FM_SUP_SOURCES" "$FM_SUP_CHECKS"' _ "$STATE" 2> "$trace"
  else
    bash -c '. bin/fm-supervision-lib.sh; fm_supervision_status "$1"; printf "NEEDED=%s COMMITMENT=%s IN_FLIGHT=%s SOURCES=%s CHECKS=%s\n" "$FM_SUP_NEEDED" "$FM_SUP_COMMITMENT_NEEDED" "$FM_SUP_IN_FLIGHT" "$FM_SUP_SOURCES" "$FM_SUP_CHECKS"' _ "$STATE"
  fi
}

echo '--- the commitment probe is the deciding source'
out=$(probe commitment "$LAB/probe-commitment.trace")
contains 'needed is true' 'NEEDED=true' "$out"
contains 'commitment is the deciding source' 'COMMITMENT=true' "$out"
contains 'trace shows the probe was forked' 'fm-commitment-review.sh needed' "$(cat "$LAB/probe-commitment.trace")"

echo '--- in-flight work short-circuits the commitment probe'
touch "$STATE/sup-1.meta"
out=$(probe in-flight "$LAB/probe-inflight.trace")
contains 'needed is true from in-flight work' 'NEEDED=true' "$out"
contains 'in-flight work is counted' 'IN_FLIGHT=1' "$out"
contains 'commitment is not reported as the deciding source' 'COMMITMENT=false' "$out"
not_contains 'trace shows no commitment probe fork' 'fm-commitment-review.sh needed' "$(cat "$LAB/probe-inflight.trace")"
rm -f "$STATE/sup-1.meta"

echo '--- an x-watch shim short-circuits the commitment probe'
: > "$STATE/x-watch.check.sh"
out=$(probe x-watch "$LAB/probe-xwatch.trace")
contains 'needed is true from x-watch' 'NEEDED=true' "$out"
contains 'x-watch keeps commitment out of the deciding slot' 'COMMITMENT=false' "$out"
not_contains 'trace shows no commitment probe fork under x-watch' 'fm-commitment-review.sh needed' "$(cat "$LAB/probe-xwatch.trace")"
rm -f "$STATE/x-watch.check.sh"

echo '--- a registered check short-circuits the commitment probe'
: > "$STATE/custom.check.sh"
: > "$STATE/custom.check-trust"
out=$(probe check "$LAB/probe-check.trace")
contains 'needed is true from a registered check' 'NEEDED=true' "$out"
contains 'registered check counted' 'CHECKS=1' "$out"
contains 'registered check keeps commitment out of the deciding slot' 'COMMITMENT=false' "$out"
not_contains 'trace shows no commitment probe fork under a check' 'fm-commitment-review.sh needed' "$(cat "$LAB/probe-check.trace")"
rm -f "$STATE/custom.check.sh" "$STATE/custom.check-trust"

echo '--- once the scan proves the commitment done, the probe stops deciding'
axi start sup-1 --file "$BACKLOG" >/dev/null
axi done sup-1 --file "$BACKLOG" >/dev/null
review scan >/dev/null 2>&1
out=$(probe done)
contains 'needed is false after the done proof' 'NEEDED=false' "$out"
contains 'commitment is not needed after the done proof' 'COMMITMENT=false' "$out"

finish
