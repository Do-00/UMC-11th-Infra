#!/bin/bash
set -euo pipefail
exec > >(tee /var/log/umc-boot.log) 2>&1

dnf install -y docker
systemctl enable --now docker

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
  -e SPRING_DATASOURCE_URL="jdbc:mysql://$(p db-host):3306/$(p db-name)" \
  -e SPRING_DATASOURCE_USERNAME="$(p db-user)" \
  -e DB_PASSWORD="$(p db-password)" \
  -e JWT_SECRET="$(p jwt-secret)" \
  -e JWT_ACCESS_EXPIRATION=3600 \
  -e SPRING_JPA_HIBERNATE_DDL_AUTO=update \
  "$IMAGE"
SWAP
chmod +x /opt/umc/swap.sh

/opt/umc/swap.sh
