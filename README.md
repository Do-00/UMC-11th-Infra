# UMC 11기 인프라 워크북

UMC 11기 인프라 워크북 1~3주차 실습 기록입니다.
Spring Boot 앱(movie)을 AWS(시드니 리전)에 올려서 배포, 모니터링, 장애 대응을 해봤습니다.

구성: ALB → Auto Scaling Group(EC2 t3.micro) → RDS(MySQL), 모니터링은 Grafana Cloud

## week01 - 무중단 배포

- `app-changes/` : 앱에 추가한 Dockerfile, HealthController, WebConfig 변경 내용
- `deploy.sh` : 서버를 한 대씩 ALB에서 빼고 교체하는 롤링 배포 스크립트
- `userdata.sh` : EC2가 처음 켜질 때 Docker 설치하고 앱 컨테이너 띄우는 스크립트
- `ssm-params.json` : EC2 역할에 붙인 SSM 파라미터 읽기 정책
- `ecr-lifecycle.json` : ECR 이미지 정리 규칙

배포 중 다운타임 6.6초 → 0초

## week02 - 모니터링, 한계 측정

- `movie/` : Actuator, Prometheus 지표를 추가한 앱
- `userdata.sh` : 1주차 + Grafana Alloy(지표 수집기) 실행
- `create-exporter.sh` : RDS에 MySQL 지표 수집용 계정 생성
- `restart-alloy.sh` : Alloy 재시작
- `dashboard-spring.json` : Grafana 대시보드
- `report.py`, `limit-report.md` : 부하 단계별 측정 결과 정리

600 → 800 RPS 사이에서 지연이 꺾였고, 원인은 커넥션 풀 대기였습니다.

## week03 - 병목 개선, Auto Scaling

- `movie/` : 커넥션 풀 10 → 20, 트랜잭션 안 쿼리 5회 → 2회로 줄인 버전
- `userdata.sh` : 2주차 + 스왑, CloudWatch Agent(메모리 지표)
- `umc_movie_schema.sql`, `init-db.sh` : RDS 스키마 생성
- `run-load.sh`, `use-image.sh`, `summarize.py` : 이미지 바꿔가며 부하 측정하고 결과 비교
- `cleanup-aws.sh` : 실습 리소스 전체 삭제

800 RPS 기준 성공률 57% → 100%, p95 4,768ms → 304ms

## 참고

- 계정 ID 등은 `<ACCOUNT_ID>`로 가렸습니다.
- 부하 측정 도구(zero-downtime-lab)는 워크북 제공 도구라 포함하지 않았습니다.
