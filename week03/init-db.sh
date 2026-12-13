#!/bin/bash
set -euo pipefail
R=ap-southeast-2
p() { aws ssm get-parameter --region $R --name "/umc/app/$1" --with-decryption --query Parameter.Value --output text; }
DB_HOST=$(p db-host)
export MYSQL_PWD="$(p db-password)"
DSN=$(p mysql-dsn)
EP=${DSN#exporter:}
EP=${EP%%@*}

p schema | docker run --rm -i -e MYSQL_PWD mysql:8.4 mysql -h "$DB_HOST" -u admin umc_movie
docker run --rm -e MYSQL_PWD mysql:8.4 mysql -h "$DB_HOST" -u admin -e "
CREATE USER IF NOT EXISTS 'exporter'@'%' IDENTIFIED BY '${EP}';
GRANT SELECT, PROCESS, REPLICATION CLIENT ON *.* TO 'exporter'@'%';
SHOW TABLES FROM umc_movie;
SELECT user FROM mysql.user WHERE user IN ('admin','exporter');"
