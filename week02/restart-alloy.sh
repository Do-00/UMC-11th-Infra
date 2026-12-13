#!/bin/bash
set -euo pipefail
p() { aws ssm get-parameter --region ap-southeast-2 --name "/umc/app/$1" --with-decryption --query Parameter.Value --output text; }
export GC_FLEET_URL=$(p gc-fleet-url)
export GC_FLEET_USER=$(p gc-fleet-user)
export GC_TOKEN=$(p gc-token)
export GCLOUD_RW_API_KEY="$GC_TOKEN"
export GC_PROM_URL=$(p gc-prom-url)
export GC_PROM_USER=$(p gc-prom-user)
export MYSQL_DSN=$(p mysql-dsn)
docker rm -f alloy >/dev/null 2>&1 || true
docker run -d --name alloy --restart unless-stopped \
  --network host --pid host \
  -v /:/rootfs:ro \
  -v /opt/alloy/config.alloy:/etc/alloy/config.alloy:ro \
  -v /var/lib/alloy:/var/lib/alloy \
  -e GC_FLEET_URL -e GC_FLEET_USER -e GC_TOKEN \
  -e GC_PROM_URL -e GC_PROM_USER -e MYSQL_DSN \
  -e GCLOUD_RW_API_KEY \
  -e APP_METRICS_ADDR=127.0.0.1:8080 -e APP_METRICS_PATH=/actuator/prometheus \
  grafana/alloy:v1.20.1 run --storage.path=/var/lib/alloy /etc/alloy/config.alloy
docker ps --filter name=alloy --format '{{.Names}} {{.Status}}'
