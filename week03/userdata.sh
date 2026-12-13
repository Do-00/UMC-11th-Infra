#!/bin/bash
set -euo pipefail
exec > >(tee /var/log/umc-boot.log) 2>&1

dnf install -y docker
systemctl enable --now docker
fallocate -l 1G /swapfile && chmod 600 /swapfile && mkswap /swapfile && swapon /swapfile

mkdir -p /opt/umc
cat > /opt/umc/swap.sh <<'SWAP'
#!/bin/bash
set -euo pipefail
REGION=ap-southeast-2
p() { aws ssm get-parameter --region $REGION --name "/umc/app/$1" --with-decryption \
        --query Parameter.Value --output text; }

IMAGE=$(p image)
aws ecr get-login-password --region $REGION \
  | docker login --username AWS --password-stdin "${IMAGE%%/*}"
docker pull "$IMAGE"

docker rm -f app >/dev/null 2>&1 || true
docker run -d --name app --restart unless-stopped -p 8080:8080 \
  -e SPRING_PROFILES_ACTIVE=prod \
  -e DB_HOST="$(p db-host)" \
  -e DB_USER="$(p db-user)" \
  -e DB_PASSWORD="$(p db-password)" \
  -e JWT_SECRET="$(p jwt-secret)" \
  -e JWT_ACCESS_EXPIRATION=3600 \
  -e FRONTEND_ORIGIN=http://localhost:5173 \
  "$IMAGE"
SWAP
chmod +x /opt/umc/swap.sh

/opt/umc/swap.sh

p() { aws ssm get-parameter --region ap-southeast-2 --name "/umc/app/$1" \
        --with-decryption --query Parameter.Value --output text; }

export GC_FLEET_URL=$(p gc-fleet-url)
export GC_FLEET_USER=$(p gc-fleet-user)
export GC_TOKEN=$(p gc-token)
export GCLOUD_RW_API_KEY="$GC_TOKEN"
export GC_PROM_URL=$(p gc-prom-url)
export GC_PROM_USER=$(p gc-prom-user)
export MYSQL_DSN=$(p mysql-dsn)

mkdir -p /opt/alloy /var/lib/alloy
cat > /opt/alloy/config.alloy <<'ALLOY'
logging { level = "info" }

remotecfg {
  url = sys.env("GC_FLEET_URL")
  basic_auth {
    username = sys.env("GC_FLEET_USER")
    password = sys.env("GC_TOKEN")
  }
  id             = constants.hostname
  poll_frequency = "5m"
}
ALLOY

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

dnf install -y amazon-cloudwatch-agent
cat > /opt/aws/amazon-cloudwatch-agent/etc/cw.json <<'JSON'
{
  "metrics": {
    "namespace": "CWAgent",
    "append_dimensions": { "AutoScalingGroupName": "${aws:AutoScalingGroupName}" },
    "aggregation_dimensions": [["AutoScalingGroupName"]],
    "metrics_collected": {
      "mem": { "measurement": ["mem_used_percent"], "metrics_collection_interval": 60 }
    }
  }
}
JSON
/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 -s -c file:/opt/aws/amazon-cloudwatch-agent/etc/cw.json
