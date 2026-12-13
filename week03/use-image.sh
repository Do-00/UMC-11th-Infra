#!/bin/bash
set -euo pipefail
TAG=${1:?사용법: ./use-image.sh <태그>}
cd "$(dirname "$0")"
set -a; source ids.env; set +a
aws ssm put-parameter --name /umc/app/image --type String --overwrite --value "$ECR:$TAG" --output text > /dev/null
IDS=($(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names umc-asg \
  --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`].InstanceId' --output text))
CID=$(aws ssm send-command --instance-ids "${IDS[@]}" --document-name AWS-RunShellScript \
  --parameters 'commands=["bash /opt/umc/swap.sh"]' --query Command.CommandId --output text)
for ID in "${IDS[@]}"; do
  until [ "$(aws ssm get-command-invocation --command-id "$CID" --instance-id "$ID" --query Status --output text 2>/dev/null)" != "InProgress" ]; do sleep 5; done
done
sleep 20
aws elbv2 wait target-in-service --target-group-arn "$TG"
echo "이미지 교체 완료: $TAG ($(date +%T))"
