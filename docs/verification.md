# 검증 기록

> 수치는 직접 실행한 결과만 적는다. 원본: `evidence/`

## 1. 서비스 동작·재현성 (12/04)

### 1-1. destroy → apply 전체 재생성
원본 로그: `evidence/terraform/07-destroy-apply-1204.txt`, 서비스 기동 시각은 각 VM `systemctl show -p ActiveEnterTimestamp`

| 단계 | 시각 (KST) | 소요 | 근거 |
|---|---|---|---|
| destroy | ~13:52 | **약 40초** (규칙 8~11초 → VM 6대 병렬 10~21초 → 네트워크 6초) | destroy 출력 |
| apply 시작 | 13:53:02 | — | `terraform.tfstate.backup` 시각 |
| apply 완료 | ~13:54:35 | **약 1분 33초** (`-parallelism=2`, 17개 자원) | apply 출력 |
| lb nginx 기동 | 13:56:00 | | systemd |
| web02 앱 기동 | 13:56:15 | | systemd |
| **web01 앱 기동 = 서비스 준비 완료** | **13:56:34** | **apply 시작 후 3분 32초** | systemd |

→ **코드만으로 빈 상태에서 서비스까지 약 4분 10초에 재현** (destroy 포함). 사람이 손으로 한 설정 없음.
비교: 11/21 첫 배포는 클라우드 측 장애로 1시간 후 실패 (`docs/incidents/2026-11-21-first-apply.md`)

### 1-1b. 2회차 — 모니터링·로그 수집 추가 후 (12/04 오후)
원본: `evidence/terraform/08-destroy-1204-2nd.txt`, `09-apply-1204-2nd.txt` (Git Bash `time`)

| 단계 | 소요 | 비고 |
|---|---|---|
| destroy | **1분 13.6초** | mon만 46초 (나머지 VM 16초) |
| apply | **1분 41.8초** (18개 자원) | 완료 15:15:39 |
| mon 모니터링 스택 준비 | apply 완료 후 약 5~10분 | Loki·Grafana를 Grafana apt 저장소에서 설치 → 가장 느린 구간. 15:20 cloud-init running, 15:25 Grafana 접속 |
| 수집 확인 | — | Prometheus 대상 전부 up, Loki host 7대 유입 |

→ 재생성 시간의 병목은 VM 생성이 아니라 **부팅 후 패키지 설치**(특히 mon). 개선 여지: 미리 패키지를 넣은 템플릿 이미지 (보고서 '규모가 커지면')

### 1-2. 기능·보안 요구사항 확인

| # | 항목 | 요구사항 | 확인 방법 | 결과 |
|---|---|---|---|---|
| 1 | HTTP→HTTPS | 평문 접속은 301 | `curl http://…/api/notices` | ✅ 301 |
| 2 | 공개 정보 응답 | 200 + 캐시 | `curl -i https://…/api/notices` | ✅ 200, `X-Cache-Status` 헤더 |
| 3 | 부하 분산 | web01·02 분산 | `X-SafeDesk-Node`, lb 로그 `up=` | ✅ 두 노드 모두 응답 확인 |
| 4 | 보안 헤더 | nosniff, no-referrer | 응답 헤더 | ✅ |
| 5 | 신고 접수 | 201 + 접수번호, no-store | POST /api/reports | ✅ 201 |
| 6 | 접수번호 조회 | 상태만, no-store | GET /api/reports/{접수번호} | ✅ 200 `no-store`, 본문 미반환 |
| 7 | 관리자 인증 | 토큰 없으면 거부 | GET /admin/reports | ✅ 401 |
| 8 | 메트릭 비노출 | 외부에서 /metrics 차단 | GET /metrics (lb 경유) | ✅ 404 |
| 9 | 접근 로그 익명성 | IP 없음, 접수번호 가림 | lb `safedesk_access.log` | ✅ IP 필드 없음, `/api/reports/:receipt` |
| 10 | NTP A안 | 내부 VM은 mon하고만 동기화 | `chronyc sources` | ✅ web01 → mon 단일 소스, 오차 +0.14ms / mon → Canonical 외부 서버 |
| 11 | 백업 pull | 15분 주기, pg_dump만 허용된 키 | mon `backup.log` | ✅ 14:00 첫 백업 7,502B / 2.37초 |
| 12 | 관리 접근 경로 | 외부 → bastion → 각 VM | `ssh sd-<역할>` (ProxyJump) | ✅ |

### 1-3. 발견한 문제
| 문제 | 원인 | 조치 |
|---|---|---|
| Git Bash에서 `curl -d '{JSON}'` 요청이 `error parsing the body` | Windows 환경에서 인자의 큰따옴표가 깨짐 (서버는 정상 — 파일 전송 시 201) | 테스트는 `--data-binary @파일`로 통일 |
| 재생성 후 SSH `REMOTE HOST IDENTIFICATION HAS CHANGED` | VM 재생성으로 호스트 키 변경 (IP는 동일) | 정상 동작. `known_hosts` 정리, 이 과제 VM은 별도 known_hosts 파일로 분리 |
| backup.log에 `Pseudo-terminal will not be allocated` | 백업 키가 `no-pty`로 제한된 상태에서 ssh가 tty 요청 | 스크립트에 `ssh -T -q` (다음 재생성부터 반영) |

## 2. 부하 테스트

> 도구: k6 2.4.0 (`tests/k6/load.js`). 목표 50 RPS (docs/requirements.md 4절).
> SLO 판정은 **클라이언트 측(k6) 지연** 기준. 앱 측 히스토그램은 참고용(2-1 주의 참고).

### 2-1. ramp — bastion → lb (클라우드 내부), 12/04 15:31~15:43
원본: `evidence/load/k6-ramp-bastion.txt`, 대시보드 캡처 `evidence/load/01-grafana-ramp-bastion.png`
요청 구성: 공개 정보(lb 캐시) 70% + 접수번호 조회(캐시 없음, DB) 30% / 10 → 50 → 100 → 150 → 200 RPS 계단, 12분

| 지표 | 결과 | SLO | 판정 |
|---|---|---|---|
| 총 요청 | 84,303건 (평균 117 RPS, 최대 200 RPS) | — | |
| 에러율 | **0.00%** (0 / 84,303) | < 1% | ✅ |
| p95 전체 | **12.12 ms** (p99 13.13 ms) | < 500 ms | ✅ |
| p95 공개 정보 (lb 캐시) | **2.47 ms** | < 300 ms | ✅ |
| p95 접수번호 조회 (앱+DB) | **12.62 ms** | < 300 ms | ✅ |
| 최대 지연 | 316 ms (테스트 초반 1회성) | — | |

**관찰**
- **200 RPS(목표의 4배)까지 병목 없음** — p95 변화 없음, 모든 VM CPU < 15%
- **캐시 효과**: k6 200 RPS 중 앱까지 도달한 요청은 두 노드 합계 약 62 RPS (조회 30% 비율과 일치) → **요청의 약 70%를 lb 캐시가 흡수**, 캐시 응답이 DB 조회보다 약 5배 빠름
- RR 분산: web01·web02 RPS 곡선이 거의 겹침 (균등 분산)
- 첫 병목을 찾지 못했으므로 → stress 프로필(200→800 RPS)과 캐시 우회(MIX=lookup)로 추가 측정

**주의 — 앱 측 p95가 9.5 ms로 고정돼 보인 이유**: 히스토그램 첫 구간이 10 ms라 그 이하 요청이 한 구간에 몰려 보간값만 나옴.
k6 실측(조회 p95 12.6 ms, 앱 측은 lb·네트워크 시간이 빠져 더 짧음)과 비교해 발견 → 구간 세분화(ai-log #11)

### 2-2. stress — bastion → lb, 공개 70% + 조회 30%, 200 → 800 RPS, 12/04 16:00~16:06
원본: `evidence/load/k6-stress-bastion.txt`, `evidence/load/02-grafana-stress-bastion.png`

| 지표 | 결과 | SLO |
|---|---|---|
| 총 요청 | 169,504건 (평균 471 RPS, 최대 800 RPS) | |
| 에러율 | **0.00%** | ✅ |
| p95 전체 / 캐시 / 조회 | **10.21 / 1.90 / 11.43 ms** | ✅ |
| 앱 도달 RPS | 노드당 약 125 (합계 약 250 ≈ 800의 30%) | |
| CPU | 테스트 구간 전 VM 30% 미만 | |

→ **목표(50 RPS)의 16배에서도 병목 없음.** lb 캐시가 요청의 70%를 흡수해 앱·DB 부하가 30%로 줄어든 효과.
(15:55~16:00 CPU 100%는 web01·mon 재생성 중 cloud-init 설치 구간 — 테스트와 무관)

### 2-3. stress + MIX=lookup — 캐시 우회, 800 RPS 전부 앱·DB, 12/04 16:08~16:14
원본: `evidence/load/k6-stress-lookup-bastion.txt`, `evidence/load/03-grafana-stress-lookup-bastion.png`

| 지표 | 2-2 (캐시 포함) | **2-3 (캐시 우회)** |
|---|---|---|
| 총 요청 / 에러 | 169,504 / 0% | **169,476 / 0%** |
| p95 | 10.21 ms | **10.33 ms** |
| **p99** | 11.80 ms | **21.25 ms (약 2배)** |
| 앱 도달 RPS | 합계 약 250 | **합계 약 800 (노드당 약 400)** |
| web CPU 최대 | < 30% | **약 75%** |
| db·cache·lb CPU | 낮음 | 낮음 |
| k6 미전송(dropped) | 0 | 27건 |

**병목 분석**
- **첫 병목: web 계층 CPU** (Small 1 vCPU, uvicorn 워커 1개). 앱 도달 800 RPS에서 web CPU 약 75%, p99 꼬리 지연 증가 → 대기열 형성 시작
- db(Medium)는 여유 — 단순 PK 조회라 DB보다 앱의 TLS 이후 처리·직렬화가 먼저 차는 구조
- 포화 지점 **추정**: CPU가 선형 증가한다고 보면 앱 도달 약 1,000 RPS 근처 (측정 아님, 추정)
- SLO(p95 < 500 ms)는 여전히 충족 — 성능을 3순위로 둔 설계가 목표 규모에는 충분함을 확인

**규모가 커질 때 (보고서 ⑦)**: 천안캠 통합 시 약 100 RPS(docs/requirements.md) → 현 구성으로 충분.
캐시를 못 타는 트래픽(조회·접수)이 크게 늘면 **web부터 확장** — Scale Up(Small → Medium) 또는 Scale Out(web03, lb upstream 추가). 자원 2배 증설로 둘 다 가능

## 3. 장애 대응 — S1 web 노드 장애 → failover (12/05)

상세·타임라인·포스트모템: `scenarios/s1-failover/README.md` / 원본: `evidence/s1/`

조건: bastion → lb, k6 steady 50 RPS 5분, 시작 60초 후 web01 전원 강제 차단 (`run.sh`로 자동화, 주입 성공 확인 포함)

| 지표 | 개선 전 (20:39:08 주입) | 개선 후 (20:52:17 주입) |
|---|---|---|
| 사용자 에러 | 0 / 15,006 | 0 / 15,006 |
| p95 / p99 | 13.2 / 14.0 ms | 13.0 / 14.1 ms |
| 최대 지연 | 10.01 s | 3.01 s |
| > 500 ms (SLO 초과) | 32건 | 1건 |
| 죽은 노드 재확인 | 13초마다 2.01 s | 31초마다 0.31 s |
| 알림 AppDown / NodeDown | +50 s / +80 s | +56 s / +86 s |

개선: nginx `proxy_connect_timeout 2s→300ms`, `proxy_read_timeout 10s→3s`, `fail_timeout 10s→30s`
복구(코드로 재생성): web01 약 2분 2초(사용자 영향 없음) / lb 약 2분 2초(**전체 중단 — lb SPOF**) — `evidence/s1/recovery-1205.md`
트레이드오프: 복구된 노드가 다시 투입되기까지 최대 30초

## 4. 백업 복구 — RPO/RTO (12/07)

상세·타임라인·포스트모템: `scenarios/backup-restore/README.md` / 원본: `evidence/backup/`

| 지표 | 값 |
|---|---|
| RPO 실측 | 182 s (설계 최대 15분) — 백업 이후 신고 1건 유실 |
| 복구 작업 | 2 s (createdb + pg_restore, 10 KB) + 서비스 복귀 2 s |
| 사용자 체감 장애 | 34 s (훈련용 고정 판단 30 s 포함) |
| 현실적 RTO | 알림 약 1분 + 운영자 판단 + 4 s |

발견: 오래 쉰 뒤 첫 신고 접수 500 (끊긴 풀 커넥션) → 재현(DB 재시작 후 500×4) → `check_connection` 적용·web 순차 교체 배포 → 같은 재현에서 201×4 확인

## 5. 보안 사고 — S4 시크릿 유출 + 비정상 egress (12/10)

상세·타임라인·플레이북·포스트모템: `scenarios/s4-secret-egress/README.md` / 원본: `evidence/s4/`

| 지표 | 개선 전 | 개선 후 |
|---|---|---|
| Loki 시크릿 원값 저장 | 1건 | 0건 (`****`) |
| web02 비허용 egress | 호스트 통과·기록 0 | 출발지 차단·기록 |
| 알림 | 0건 | SecretInLogs·EgressBlocked +8 s |
| 외부 `/healthz` | 200 | 403 |

배포: 7대 `-replace` apply 51초 (user_data는 in-place라 `-replace` 필수 — ai-log #14)
발견: 자체 시계 측정 스크립트의 외부 HTTPS가 ufw 로그 한도를 소진해 사고 기록 누락 → chrony 기준으로 교체, 다음 주기 차단 0건 (ai-log #15)
