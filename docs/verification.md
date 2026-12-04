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
