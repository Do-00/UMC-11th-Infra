#!/bin/bash
set -euo pipefail
LABEL=${1:?사용법: ./run-load.sh <라벨> [RPS] [초]}
RPS=${2:-800}
DUR=${3:-40}
cd "$(dirname "$0")"
set -a; source ids.env; set +a
LAB=http://localhost:9376
mkdir -p results

get_token() {
  local email="lt-$1-$(date +%s)@test.local" nick="lt$(date +%H%M%S)$2" pw='Test1234!'
  local code
  code=$(curl -s -o /dev/null -w "%{http_code}" -X POST "http://$ALB/members" -H 'Content-Type: application/json' \
    -d "{\"email\":\"$email\",\"password\":\"$pw\",\"nickname\":\"$nick\"}")
  [ "$code" = "201" ] || [ "$code" = "200" ] || { echo "가입 실패: $code" >&2; exit 1; }
  curl -s -X POST "http://$ALB/auth/login" -H 'Content-Type: application/json' \
    -d "{\"email\":\"$email\",\"password\":\"$pw\"}" \
    | python3 -c "import sys,json; print(json.load(sys.stdin)['result']['accessToken'])"
}

start_run() {
  NAME=$1 RPS=$2 DUR=$3 TOKEN=$4 python3 - <<'PY' | curl -s -X POST "$LAB/api/runs" -H 'Content-Type: application/json' -d @- \
    | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('runId') or d)"
import json, os
print(json.dumps({
  "name": os.environ["NAME"],
  "target": {
    "url": f"http://{os.environ['ALB']}/movie-records",
    "method": "POST",
    "headers": {"Content-Type": "application/json", "Authorization": "Bearer " + os.environ["TOKEN"]},
    "body": '{"movieId":{{counter}},"score":5,"comment":"load","addToFavorites":true}',
    "timeoutMs": 5000
  },
  "success": {"statusCodes": [200, 201]},
  "load": {"rps": int(os.environ["RPS"]), "durationSec": int(os.environ["DUR"])},
  "analysis": {"slowThresholdMs": 1000, "baselineSec": 10, "minConsecutiveFailures": 3}
}))
PY
}

echo "[워밍업] 200 RPS × 15초"
start_run "$LABEL-warm" 200 15 "$(get_token "$LABEL" w)" > /dev/null
sleep 25

echo "[본 측정] $LABEL: $RPS RPS × ${DUR}초"
START=$(date +%T)
RUN_ID=$(start_run "$LABEL" "$RPS" "$DUR" "$(get_token "$LABEL" m)")
sleep $((DUR + 8))
END=$(date +%T)
curl -s "$LAB/api/runs/$RUN_ID/export.json" > "results/$LABEL.json"
echo "완료: $START ~ $END (한국 시각) / runId=$RUN_ID / results/$LABEL.json"
