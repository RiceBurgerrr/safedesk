# SafeDesk — 학내 익명 상담·신고 접수 인프라

인프라설계및구축(2026-2) 개인 최종과제 · [보고서 PDF](docs/REPORT.pdf) · [보고서 Markdown](docs/REPORT.md)

- **우선순위**: 1순위 보안·규제, 2순위 가용성 (성능은 의도적으로 3순위)
- **환경**: Solid Cloud(CloudStack) VM 7대, Terraform 단일 코드로 서비스까지 배포
- **공개 저장소**: https://github.com/RiceBurgerrr/safedesk

## 구성도
![architecture](docs/diagrams/arch.svg)

| VM | 사양 | 역할 |
|---|---|---|
| bastion | Small | 관리 SSH 단일 진입점(VPN SNAT /32만), k6 발신 |
| lb | Small | Nginx — TLS 1.2+, 301, Round Robin + 실패 노드 제외·재시도, 공개 정보만 캐시, IP 없는 접근 로그 |
| web01 / web02 | Small ×2 | FastAPI :8000 — 본문 암호화, IP 솔트 해시, 레이트 리밋 (이중화) |
| cache | Small | Redis — 쓰기 요청 레이트 리밋 카운터(IP 해시별 분당), requirepass, web에서만. 장애 시 리밋만 풀리고 서비스 유지 |
| db | Medium | PostgreSQL — hostssl + scram, web에서만 |
| mon | Medium | Prometheus·Alertmanager·Loki(1년)·Grafana, Loki 보안 알림, 내부 NTP, 15분 백업 pull |

전 VM: ufw 기본 차단(들어오고 나감) + 역할별 허용, SSH 키 인증만, Alloy로 로그 수집(시크릿 마스킹)

## 주요 수치 (직접 측정, 원본 `evidence/`)

| 지표 | 목표 | 측정값 |
|---|---|---|
| p95 (50 RPS) | < 500 ms (조회 < 300 ms) | **13 ms** (조회 12.6 ms) |
| 여유 용량 | 50 RPS | **200→800 RPS 시험 전체 에러 0%·p95 10.21 ms**, 첫 병목 web CPU(캐시 우회 시) |
| 에러율 | < 1% | **0%** (약 45만 요청) |
| failover (web 1대 전원 차단) | < 30 s, 에러 < 1% | **사용자 에러 0/15,006**, 500 ms 초과 요청 32 → 1건(개선 후), 알림 +56 s |
| RPO / RTO | 15분 / 1시간 | 관측 유실 구간 **182 s**(최악 15분) / 복구 **4 s** + 운영자 대응 |
| 재현성 | — | 전체 destroy → apply 2회, apply 시작 후 **3분 32초**에 서비스 준비 / 7대 일괄 교체 apply **51 s** |
| S4 시크릿·egress | — | 로그 원값 저장 **1 → 0건**, 비정상 egress 알림 **없음 → +8 s** |
| 정적분석 High | 0건 | **0건** (커버리지 한계 → Conftest 자체 정책 3종으로 보완) |
| 저장소 시크릿 | 0건 | gitleaks(pre-commit + CI 전체 이력) |
| 월 비용 (AWS 서울 환산) | — | **약 187달러(약 25만 원)**, 재학생 1인당 월 약 22원 |

## 실행 방법
```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # 실제 값은 커밋 금지 (.gitignore)
terraform init
terraform fmt -check && terraform validate
terraform plan -out tfplan                      # 요약 숫자를 예상과 대조
terraform apply tfplan                          # 약 1분 30초 + 부팅 후 설치 약 2분 (mon은 +5~10분)
terraform output service_url
# 서버 설정 변경은 cloud-init → VM 교체 필요 (user_data는 in-place 갱신이라 재실행 안 됨)
terraform apply -replace='cloudstack_instance.vm["web01"]'
```
- 관리 접속: `ssh -J ubuntu@<공인IP>:2222 ubuntu@<내부IP>` (키 인증, VPN 필요)
- Grafana: `ssh -N -L 3000:127.0.0.1:3000 <mon 경유>` → `http://localhost:3000/d/safedesk-overview` (비밀번호 `terraform output -raw grafana_password`)
- 시나리오: `bash scenarios/s1-failover/run.sh <tag>` · `bash scenarios/backup-restore/run.sh` · `bash scenarios/s4-secret-egress/run.sh before|after`
- 부하: bastion에서 `k6 run -e BASE=https://<lb> -e PROFILE=ramp|stress|steady /opt/safedesk/k6/load.js`

## 시크릿 유출 방지
| 단계 | 시점 | 도구 | 범위 |
|---|---|---|---|
| 생성 | apply | Terraform `random_*`/`tls_*` | 자동 생성해 state에서 관리, 필요한 VM에만 전달 (state·실제 tfvars는 저장소 제외) |
| 1차 | 커밋 전 (로컬) | `.githooks/pre-commit` → gitleaks, terraform fmt | 스테이징된 변경 |
| 2차 | push / PR (CI) | `security.yml` → gitleaks | 커밋 이력 전체 |
| 운영 | 로그 수집 | Alloy `stage.replace` | 시크릿 형태 값은 `****`로 Loki 저장 |

클론 후 한 번: `git config core.hooksPath .githooks`

## 디렉터리
```
docs/        REPORT.md·REPORT.pdf, requirements, network, static-analysis, verification, incidents/, diagrams/
terraform/   인프라 코드 (roles.tf=플랫폼 무관, cs_*.tf=CloudStack 전용), templates/, policy/(Conftest)
app/         SafeDesk 앱 (FastAPI)
tests/       k6 부하 테스트, Conftest 위반 코드 시험
scenarios/   s1-failover, backup-restore, s4-secret-egress — 각 run.sh + README(타임라인·포스트모템)
evidence/    측정 원본·캡처 (IP·키 마스킹)
ai-log.md    AI 활용·오류 기록 (16건)
THIRD_PARTY.md
```
