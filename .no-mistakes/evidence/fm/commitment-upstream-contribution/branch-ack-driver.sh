#!/usr/bin/env bash
# Manual live drive: branch-actor ACK of a commitment-review wake row must
# record the owner-only ack receipt (state/.commitment-review-acks/<id>)
# before the queue row is consumed, and must not swallow a main-owned row.
set -eu
root=$PWD
EV=/home/ubuntu/.no-mistakes/evidence/01M9YJC4YXZHXD70F5RMSCZR18
fx=$(mktemp -d "$EV/branch-ack-fixture.XXXXXX")
trap 'rm -rf -- "$fx"' EXIT
home="$fx/home"; mkdir -p "$home/data" "$home/state" "$home/config" "$fx/bin"
export FM_HOME="$home" FM_STATE_OVERRIDE="$home/state" TASKS_AXI_BACKEND=markdown
export FM_GATE_REFUSE_BYPASS=1
backlog="$home/data/backlog.md"
tasks-axi add urgent "Native urgent work" --priority 0 \
  --body "$(printf 'Owner: Numa\nFinish line: Complete urgent\nNext action: Work on urgent')" \
  --file "$backlog" >/dev/null
digest=$(printf '%s' "$home|$home/state" | sha256sum); digest=${digest%% *}; digest=${digest:0:32}
printf '# Commitment bindings\n\n<!-- fm-commitment-intake:v2 id=urgent home=%s request=11111111-1111-1111-1111-111111111111 digest=%064d -->\n' "$digest" 0 > "$home/data/commitments.md"
printf '#!/usr/bin/env bash\nprintf "state: working \\302\\267 source: run-step \\267 fixture activity\\n"\n' > "$fx/crew-state"; chmod +x "$fx/crew-state"
export FM_CREW_STATE_BIN="$fx/crew-state"
# main-owned unrelated row first (seq 1)
bash -c '. bin/fm-wake-lib.sh; fm_wake_append check unrelated-key "unrelated row"'
# real scan publishes the commitment-review row (seq 2)
bash bin/fm-commitment-review.sh scan || true
echo "--- queue after scan ---"; cat "$home/state/.wake-queue"
seq=$(awk -F '\t' '$4 ~ /^commitment-review:/ {print $2; exit}' "$home/state/.wake-queue")
fp=$(awk -F '\t' '$4 ~ /^commitment-review:/ {k=$4; sub(/^commitment-review:/,"",k); print k; exit}' "$home/state/.wake-queue")
echo "commitment seq=$seq fingerprint=$fp"
[ -n "$seq" ] && [ -n "$fp" ] || { echo "FAIL no commitment row published"; exit 1; }
FM_STATE_OVERRIDE="$home/state" bash bin/fm-wake-grant.sh activate "$$" branch-ack-test
FM_STATE_OVERRIDE="$home/state" bash bin/fm-wake-grant.sh publish branch-ack-test "$seq"
out="$fx/branch.out"; err="$fx/branch.err"
FM_SUPERVISION_ACTOR=branch bash bin/fm-wake-drain.sh > "$out" 2> "$err" || { cat "$err"; echo "FAIL branch drain"; exit 1; }
echo "--- branch drain stdout ---"; cat "$out"; echo "--- branch drain stderr (ack line) ---"; grep WAKE_ACK_REQUIRED "$err" || true
ack_seq=$(sed -n 's/.*--ack-through \([0-9][0-9]*\) --recovery-generation.*/\1/p' "$err" | tail -1)
ack_gen=$(sed -n 's/.*--recovery-generation \([A-Za-z0-9._-]*\).*/\1/p' "$err" | tail -1)
echo "ack_seq=$ack_seq gen=$ack_gen"
[ -n "$ack_seq" ] && [ -n "$ack_gen" ] || { echo "FAIL no ack boundary"; exit 1; }
FM_SUPERVISION_ACTOR=branch bash bin/fm-wake-drain.sh --ack-through "$ack_seq" --recovery-generation "$ack_gen" > "$fx/ack.out" 2>&1 || { cat "$fx/ack.out"; echo "FAIL branch ack"; exit 1; }
echo "--- queue after branch ack ---"; cat "$home/state/.wake-queue"
echo "--- ack receipt file ---"; ls -l "$home/state/.commitment-review-acks/" 2>&1; cat "$home/state/.commitment-review-acks/urgent" 2>&1 || true
grep -Fq "unrelated-key" "$home/state/.wake-queue" || { echo "FAIL branch ack swallowed main-owned row"; exit 1; }
! grep -Fq "commitment-review:" "$home/state/.wake-queue" || { echo "FAIL commitment row not consumed"; exit 1; }
receipt_fp=$(cut -f1 "$home/state/.commitment-review-acks/urgent")
[ "$receipt_fp" = "$fp" ] || { echo "FAIL receipt fingerprint $receipt_fp != $fp"; exit 1; }
echo "PASS branch ACK recorded receipt fingerprint=$fp and preserved main-owned row"
