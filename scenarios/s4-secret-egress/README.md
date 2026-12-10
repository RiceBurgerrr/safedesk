# S4 보안 사고 — 시크릿 유출 + 비정상 외부 통신

## 상황과 목표
- 상황(모의): web02 앱이 기동 오류를 내며 환경변수를 로그에 덤프 → **결제 API 키(더미)가 로그에 노출**. 직후 web02에서 외부 비허용 포트(4444, C2 모의)·443 연결과 db·bastion SSH(횡이동) 시도
- 안전 규칙: 더미 값만(`SAFEDESK_DUMMY_` 접두사, 매번 새로 생성·gitleaks 허용 목록), 외부 목적지는 문서용 예약 주소 `203.0.113.10`(TEST-NET-3, 실제 호스트 없음), 연결 시도는 bash `/dev/tcp`만 사용(공격 도구 없음)
- 대응 목표: ① 시크릿 원값이 로그 저장소에 남지 않을 것 ② 비허용 egress는 **출발 호스트에서** 차단·기록 ③ **1분 이내 알림**

## 절차
`bash scenarios/s4-secret-egress/run.sh before|after` (레포 루트, Git Bash)
1. `inject.sh`를 web02에서 실행 (로그 유출 → egress 4종 → 횡이동 2종)
2. 알림 대기(최대 3분, 뜨면 즉시 진행) → `collect.py`를 mon에서 실행해 Loki·Alertmanager 조회
3. 판정: Loki에 마스킹 안 된 원값(`SAFEDESK_DUMMY_` + 16진수 24자)이 몇 건인지

## 설계 변경 (Terraform)
| 변경 | 파일 | 내용 |
|---|---|---|
| 호스트 egress 허용 목록 | `roles.tf` (`out_common`·`out_to_mon`·`out_role`), `base.cloudinit.tftpl` | `ufw default deny outgoing` + 역할별 허용만 — 공통 DNS·DHCP(막으면 IP 임대 갱신 실패)·80(보안 업데이트), mon 123·3100, 역할 간 통신(web→db:5432·cache:6379 등) |
| 443은 구축 단계만 | `egress_lockdown` | apt·pip·Grafana 저장소·k6 설치 후 cloud-init 마지막에 `ufw delete` |
| 로그 마스킹 | `config.alloy.tftpl` `loki.process "mask"` | 호스트를 떠나기 전에 `SAFEDESK_DUMMY_…`·`api_key/secret/password/token=값`의 **값만** `****` |
| 보안 알림 | `mon/loki-rules.yml` (Loki ruler → Alertmanager) | `SecretInLogs`(마스킹 흔적), `EgressBlocked`(출발지 차단, 80·443 제외), `LateralBlocked`(내부 출발 수신 차단) |
| 헬스체크 비공개 | `nginx.conf.tftpl` | `/healthz` 내부망만 (12/07 발견 — 노드명·DB·Redis 상태 노출) |
| 시계 오차 측정 | `roles/clock-offset.sh` | 외부 HTTPS → chrony 기준 (아래 '잡음') |

배포: user_data 변경은 CloudStack에서 in-place(=cloud-init 재실행 안 됨)라 7대 `-replace` → apply **51초** (ai-log #14)

## 기록 (12/10, KST)

### 타임라인
| 시각 | 사건 |
|---|---|
| 20:05:13 | **개선 전** 주입 |
| — | 시크릿 원값 Loki 저장, web02 egress 6건 모두 호스트 통과(기록 없음, 외부는 CloudStack이 조용히 폐기), db·bastion이 수신 차단 기록만 — **알림 0건** |
| 20:14 | 개선안 plan → `0 to add, 7 to change` 이상 감지 → `-replace` 재계획 |
| 20:17 | apply 51초 (VM 7대 교체 + 포트포워딩 대상 갱신) |
| 20:28 | 확인: web02 `deny (outgoing)`, 443 잠금(OUT 규칙 12줄 = 443 삭제 반영), 외부 `/healthz` 403 |
| **20:30:57** | **개선 후** 주입 |
| +1 s | Loki에 `PAYMENT_API_KEY=****`로 저장 / web02에서 4444 차단 기록 |
| **+8 s** | **`SecretInLogs`·`EgressBlocked`(web02) 알림** |
| 20:33 | 결과 분석 중 전 VM 443 차단 묶음(호스트당 정확히 10건) 발견 → 사고 기록 누락 확인 |
| 20:36 | 원인 = 자체 `clock-offset.sh`(10분마다 google.com HTTPS) → chrony 기준으로 교체, 운영 VM 즉시 반영 |
| 20:51 | 20:40·20:50 주기 차단 0건 확인 |

### 전후 비교 (같은 inject.sh)
| 지표 | 개선 전 | **개선 후** |
|---|---|---|
| Loki 시크릿 원값 저장 | 1건 (1년 보관) | **0건** (`****`) |
| web02 비허용 egress | 호스트 통과·기록 0 | **출발지 차단·기록** |
| 횡이동 차단 위치 | 받는 쪽(db·bastion) | **보내는 쪽(web02)** — 목적지에 패킷 도달 전 |
| 알림 | 0건 | **SecretInLogs·EgressBlocked +8 s** |
| 외부 `/healthz` | 200 (내부 상태 노출) | **403** |
| 남은 위험 | — | 80번(보안 업데이트)으로의 유출은 여전히 가능 |

원본: `evidence/s4/{before,after}-{inject,result}.txt`

### 발견 — 잡음이 탐지를 가림
- 개선 후 결과의 사고 관련 차단은 4444 **3건뿐**, web02의 443·SSH 횡이동 시도는 차단됐지만 **기록 없음**
- 원인: ufw 로그 한도(분당 3건, 묶음 10건). 주입 53초 전, 전 VM이 10분 주기 `clock-offset.sh`(google.com HTTPS)로 443 차단 10건씩 → 묶음 소진 → 이후 회복분(약 3건)만 기록
- 즉, egress를 전부 허용하던 동안은 **우리도 모르던 외부 통신**(자체 측정 스크립트)이 있었고, 측정도 443 잠금 후 조용히 실패하고 있었음 (ai-log #15)
- 조치: chrony 기준으로 교체 → 다음 두 주기(20:40·20:50) **차단 0건 확인(db, 20:51)** → 로그 한도는 실제 사고용으로 남음. 코드 반영은 다음 전체 재생성 때 (운영 VM은 스크립트만 즉시 교체)
- 남긴 판단: 로그 한도 자체는 유지 (로그 폭주로 디스크·Loki가 차는 것 방지). 알림은 **첫 1줄**로 발동하게 설계했으므로 이번에도 +8 s에 탐지됨

### 대응 절차 (플레이북) — 알림 수신 시
1. **격리**: 해당 web을 lb에서 빼기 — `ssh sd-web02 'sudo systemctl stop safedesk'` (S1에서 노드 1대 상실 시 사용자 에러 0 확인)
2. **증거 보존**: Loki 조회 결과 저장 (`collect.py`) — 시크릿은 이미 마스킹되어 분석·공유 가능
3. **키 교체**: 노출 키 폐기·재발급. Terraform이 만든 시크릿은 `terraform apply -replace='random_password.<이름>'`
4. **제거·복구**: 침해 의심 VM은 고치지 않고 코드로 재생성 — `-replace` 약 2분
5. **원인 제거**: 시크릿을 로그에 찍은 코드 수정, 재발 방지 테스트

### AI 활용
- 마스킹된 로그만으로 분석 → 차단 건수가 호스트마다 정확히 10건 = ufw 로그 한도와 일치한다는 점에서 기록 누락을 추론, 10분 주기·cron 기록으로 원인 특정
- AI 오류 2건(#14 plan 예측, #15 측정 스크립트)이 이 시나리오에서 나옴 → `ai-log.md`

### 포스트모템
- **근본 원인**: ① 로그에 무엇이 찍히든 원값 그대로 1년 보관 ② 호스트 egress 기본 허용 — 외부 차단은 네트워크(CloudStack) 한 겹뿐이고 출발 호스트에선 보이지 않음 ③ 로그 기반 보안 알림 없음
- **재발 방지**: 마스킹(수집 단계)·허용 목록(호스트 단계)·로그 알림(관제 단계) 3겹 — 하나가 뚫려도 다음이 잡음
- **한계·자원이 늘면**: 80번 유출은 도메인 기반 egress 프록시(허용 도메인만)로 막아야 함 — VM 1대 추가 필요. 시크릿 패턴은 정규식이라 형식이 다른 키는 놓칠 수 있음 → 애플리케이션 단에서 설정 덤프 금지가 우선
