#!/bin/bash
set -euo pipefail
R=ap-southeast-2
p() { aws ssm get-parameter --region $R --name "/umc/app/$1" --with-decryption --query Parameter.Value --output text; }
DSN=$(p mysql-dsn)
EP=${DSN#exporter:}
EP=${EP%%@*}
docker run --rm -e MYSQL_PWD="$(p db-password)" mysql:8.4 \
  mysql -h "$(p db-host)" -u admin -e "CREATE USER IF NOT EXISTS 'exporter'@'%' IDENTIFIED BY '${EP}'; GRANT SELECT, PROCESS, REPLICATION CLIENT ON *.* TO 'exporter'@'%'; SELECT user, host FROM mysql.user WHERE user='exporter';"
