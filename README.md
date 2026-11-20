# SafeDesk — 학내 익명 상담·신고 접수 인프라

인프라설계및구축(2026-2) 개인 최종과제.

- **우선순위**: 1순위 보안·규제, 2순위 가용성 (성능은 의도적으로 3순위)
- **환경**: Solid Cloud(CloudStack) VM 6대, Terraform 배포
- **공개 저장소**: _(공개 시 주소 기입 — 가산점 +2)_

## 구성도
![architecture](docs/diagrams/arch.svg)

| 역할 | 구성 |
|---|---|
| lb | Nginx — TLS 종료, HTTP→HTTPS 301, Round Robin + max_fails, 공개 정보 캐시 |
| web01 / web02 | 앱 :8000 (이중화) |
| db | PostgreSQL — web에서만 접근, 15분 주기 pg_dump → mon |
| cache | Redis — 세션 전용, requirepass, web에서만 접근 |
| mon | Prometheus · Grafana · Loki · Alertmanager, bastion 겸용, 백업 보관 |

## 주요 수치
_(측정 후 기입)_

| 지표 | 목표 | 측정값 |
|---|---|---|
| 가용성 | 99.9% / 월 | |
| p95 (목표 50 RPS) | < 500ms (조회 < 300ms) | |
| 에러율 | < 1% | |
| failover 시간 | < 30s | |
| RPO / RTO | 15분 / 1시간 | |
| 정적분석 High | 0건 | |
| 레포 시크릿(gitleaks) | 0건 | |

## 실행 방법
```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # 실제 값은 커밋 금지
terraform init
terraform fmt -check && terraform validate
terraform plan -out tfplan
terraform apply tfplan                          # 사람이 plan 확인 후 직접 실행
```

## 시크릿 유출 방지 (2단계)
| 단계 | 시점 | 도구 | 범위 |
|---|---|---|---|
| 1차 | 커밋 전 (로컬) | `.githooks/pre-commit` → gitleaks | 스테이징된 변경 |
| 2차 | push / PR (CI) | `.github/workflows/security.yml` → gitleaks-action | 커밋 이력 전체 |

클론 후 한 번 실행: `git config core.hooksPath .githooks`

## 디렉터리
```
docs/        REPORT.md, REPORT.pdf, ai-guidelines.md, diagrams/
terraform/   인프라 코드, policy/(Conftest)
app/         SafeDesk 앱
config/      nginx, prometheus, grafana, loki, alertmanager, ufw
tests/       k6 부하 테스트
scenarios/   S1(failover), S4(시크릿 유출·비정상 egress)
evidence/    캡처(IP·키·계정 마스킹)
ai-log.md    AI 활용·오류 기록
THIRD_PARTY.md
```
