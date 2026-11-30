#!/usr/bin/env bash
# Usage: tools/ci_status.sh <sha> [--wait]
# Prints check-run results for a commit plus annotations of failed runs.
# Exit: 0 all success, 1 failure, 2 timeout / no runs.
REPO="aashr-n/cortiquiz"
SHA="${1:?usage: ci_status.sh <sha> [--wait]}"
WAIT=0; [ "${2:-}" = "--wait" ] && WAIT=1
DEADLINE=$(( $(date +%s) + 3000 ))

while true; do
  J=$(gh api "repos/$REPO/commits/$SHA/check-runs" 2>/dev/null) || J=""
  N=$(printf '%s' "$J" | python3 -c 'import json,sys
try: print(json.load(sys.stdin)["total_count"])
except Exception: print(0)')
  PENDING=$(printf '%s' "$J" | python3 -c 'import json,sys
try: print(sum(1 for r in json.load(sys.stdin)["check_runs"] if r["status"]!="completed"))
except Exception: print(0)')
  if [ "$N" -gt 0 ] && [ "$PENDING" -eq 0 ]; then break; fi
  if [ "$WAIT" -eq 0 ]; then
    [ "$N" -eq 0 ] && { echo "no check runs for $SHA"; exit 2; }
    break
  fi
  [ "$(date +%s)" -ge "$DEADLINE" ] && { echo "timeout waiting for $SHA"; exit 2; }
  sleep 60
done

printf '%s' "$J" | python3 -c 'import json,sys
for r in json.load(sys.stdin)["check_runs"]:
    print("%s\tstatus=%s\tconclusion=%s\tid=%s" % (r["name"], r["status"], r["conclusion"], r["id"]))'

RC=0
IDS=$(printf '%s' "$J" | python3 -c 'import json,sys
for r in json.load(sys.stdin)["check_runs"]:
    if r["status"]=="completed" and r["conclusion"] not in ("success","skipped","neutral"): print(r["id"])')
for id in $IDS; do
  RC=1
  echo "--- annotations for check-run $id ---"
  gh api --paginate "repos/$REPO/check-runs/$id/annotations" 2>/dev/null | python3 -c '
import json,sys
for a in json.load(sys.stdin):
    print("%s:%s %s %s" % (a.get("path"), a.get("start_line"), a.get("annotation_level"), (a.get("title") or "")+" "+(a.get("message") or "")))'
done
if [ "$PENDING" -gt 0 ]; then exit 2; fi
exit $RC
