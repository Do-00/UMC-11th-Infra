#!/bin/bash
set -u
cd "$(dirname "$0")"
set -a; source ids.env; set +a

echo "[1/7] ASG (스케일링 정책, 경보도 같이 지워짐)"
IDS=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names umc-asg --query 'AutoScalingGroups[0].Instances[].InstanceId' --output text)
aws autoscaling delete-auto-scaling-group --auto-scaling-group-name umc-asg --force-delete
[ -n "$IDS" ] && [ "$IDS" != "None" ] && aws ec2 wait instance-terminated --instance-ids $IDS

echo "[2/7] ALB, 타겟 그룹"
aws elbv2 delete-load-balancer --load-balancer-arn "$ALB_ARN"
aws elbv2 wait load-balancers-deleted --load-balancer-arns "$ALB_ARN"
aws elbv2 delete-target-group --target-group-arn "$TG"

echo "[3/7] RDS 삭제 시작"
aws rds delete-db-instance --db-instance-identifier umc-db --skip-final-snapshot --delete-automated-backups --query 'DBInstance.DBInstanceStatus' --output text

echo "[4/7] 시작 템플릿, ECR, SSM"
aws ec2 delete-launch-template --launch-template-name umc-app-lt --output text > /dev/null
aws ecr delete-repository --repository-name umc-app --force --output text > /dev/null
P=/umc/app
aws ssm delete-parameters --names $P/image $P/db-host $P/db-user $P/db-name $P/db-password $P/jwt-secret $P/schema --query 'length(DeletedParameters)' --output text
aws ssm delete-parameters --names $P/gc-fleet-url $P/gc-fleet-user $P/gc-prom-url $P/gc-prom-user $P/gc-token $P/mysql-dsn --query 'length(DeletedParameters)' --output text

echo "[5/7] IAM 역할"
aws iam remove-role-from-instance-profile --instance-profile-name umc-app-instance --role-name umc-app-instance
aws iam delete-instance-profile --instance-profile-name umc-app-instance
for POL in AmazonEC2ContainerRegistryReadOnly AmazonSSMManagedInstanceCore CloudWatchAgentServerPolicy; do
  aws iam detach-role-policy --role-name umc-app-instance --policy-arn arn:aws:iam::aws:policy/$POL
done
aws iam delete-role-policy --role-name umc-app-instance --policy-name umc-ssm-params
aws iam delete-role --role-name umc-app-instance

echo "[6/7] RDS 삭제 완료 대기 (5~10분)"
aws rds wait db-instance-deleted --db-instance-identifier umc-db

echo "[7/7] 보안 그룹 (참조하는 쪽부터: rds → app → alb)"
for SG in "$RDS_SG" "$APP_SG" "$ALB_SG"; do
  for i in $(seq 1 15); do
    aws ec2 delete-security-group --group-id "$SG" 2>/dev/null && { echo "  $SG 삭제"; break; }
    echo "  $SG 아직 사용 중, 20초 후 재시도"; sleep 20
  done
done

echo "===== 남은 것 확인 (전부 비어 있어야 함) ====="
echo "EC2:    $(aws ec2 describe-instances --filters Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' --output text)"
echo "볼륨:   $(aws ec2 describe-volumes --query 'Volumes[].VolumeId' --output text)"
echo "ALB:    $(aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName' --output text)"
echo "RDS:    $(aws rds describe-db-instances --query 'DBInstances[].DBInstanceIdentifier' --output text)"
echo "SG:     $(aws ec2 describe-security-groups --filters Name=group-name,Values='umc-*' --query 'SecurityGroups[].GroupName' --output text)"
echo "SSM:    $(aws ssm get-parameters-by-path --path /umc/app --query 'Parameters[].Name' --output text)"
echo "ECR:    $(aws ecr describe-repositories --query 'repositories[].repositoryName' --output text)"
echo "경보:   $(aws cloudwatch describe-alarms --alarm-name-prefix TargetTracking-umc --query 'MetricAlarms[].AlarmName' --output text)"
echo "역할:   $(aws iam list-roles --query 'Roles[?starts_with(RoleName,`umc`)].RoleName' --output text)"
