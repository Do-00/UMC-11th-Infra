#!/usr/bin/env bash
set -euo pipefail

export AWS_REGION=ap-southeast-2
TAG="${1:?사용법: ./deploy.sh <이미지 태그>}"
APP_DIR=~/umc-infra/UMC-11th-web_BE/week08/movie

ECR=$(aws ecr describe-repositories --repository-names umc-app \
        --query 'repositories[0].repositoryUri' --output text)
TG=$(aws elbv2 describe-target-groups --names umc-app-tg \
        --query 'TargetGroups[0].TargetGroupArn' --output text)

aws ecr get-login-password | docker login --username AWS --password-stdin "${ECR%%/*}"
(cd "$APP_DIR" && docker buildx build --platform linux/amd64 --provenance=false \
    -t "${ECR}:${TAG}" --push .)

aws ssm put-parameter --name /umc/app/image --type String --value "${ECR}:${TAG}" --overwrite

for ID in $(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names umc-asg \
              --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`].InstanceId' \
              --output text); do
  echo "── $ID"

  aws elbv2 deregister-targets --target-group-arn "$TG" --targets Id="$ID"
  aws elbv2 wait target-deregistered --target-group-arn "$TG" --targets Id="$ID"

  CID=$(aws ssm send-command --instance-ids "$ID" --document-name AWS-RunShellScript \
          --parameters 'commands=["bash /opt/umc/swap.sh"]' \
          --query Command.CommandId --output text)

  until [ "$(aws ssm list-command-invocations --command-id "$CID" \
               --query 'CommandInvocations[0].Status' --output text)" != "InProgress" ]; do
    sleep 5
  done
  ST=$(aws ssm list-command-invocations --command-id "$CID" \
         --query 'CommandInvocations[0].Status' --output text)
  if [ "$ST" != "Success" ]; then
    echo "교체 실패($ST). 이 인스턴스는 타겟에서 빠진 채로 남아 있다."
    aws ssm list-command-invocations --command-id "$CID" --details \
      --query 'CommandInvocations[0].CommandPlugins[0].Output' --output text | tail -20
    exit 1
  fi

  aws elbv2 register-targets --target-group-arn "$TG" --targets Id="$ID"
  aws elbv2 wait target-in-service --target-group-arn "$TG" --targets Id="$ID"
done

echo "배포 완료: ${ECR}:${TAG}"
