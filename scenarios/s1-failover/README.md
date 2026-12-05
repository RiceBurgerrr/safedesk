# S1 — 새벽에 web 노드 하나가 멈춘다 (failover)

## 상황과 목표
| 항목 | 내용 |
|---|---|
| 상황 | 목표 부하(50 RPS) 중 web01 VM이 예고 없이 멈춤 (전원 차단) |
| 대응 목표 | **사용자 에러 < 1%** 유지, **failover 30초 이내**, 알림 1분 이내, 노드 복구 RTO 측정 |
| 근거 설계 | lb Nginx RR + `max_fails=2 fail_timeout=10s` + `proxy_next_upstream` (실패 요청을 다른 노드로 재시도) |

## 절차 (사용자 PC, Git Bash)

**2차부터는 `bash scenarios/s1-failover/run.sh <태그>` 한 번으로 실행** (아래는 1차 수동 절차 — 문제점 기록용)

```bash
# 0) 준비: Grafana 터널(별도 창)  ssh -N -L 3000:127.0.0.1:3000 sd-mon
# 0-1) 사전 점검: 호스트 키를 미리 받아둔다 (12/05 1차 시도 실패 원인 — 질문에 답하는 동안 연결이 끊겨 주입 안 됨)
ssh sd-web01 true && echo "web01 접속 OK"
# 1) 부하 시작 (5분, 50 RPS) — 초 단위 분석용 CSV 저장 (-n: 백그라운드 ssh가 입력 대기로 멈추지 않게)
ssh -n sd-bastion 'k6 run -e BASE=https://192.168.0.10 -e PROFILE=steady --out csv=/tmp/s1.csv /opt/safedesk/k6/load.js' > ~/s1-k6.txt 2>&1 &
# 2) 60초 뒤 web01 강제 종료 (시각 기록)
sleep 60; date +%s > ~/s1-inject.txt; ssh -n -o ConnectTimeout=5 sd-web01 'sudo systemctl poweroff --force --force'; echo "주입: $(date)"
# 2-1) 주입 확인 — 반드시 "응답 없음"이어야 함
sleep 5; ssh -n -o ConnectTimeout=5 sd-web01 true 2>/dev/null && echo "!! web01 살아있음 — 주입 실패" || echo "web01 응답 없음 — 주입 성공"
# 3) 부하 끝날 때까지 대기 (Grafana: 앱 노드 가용·RPS·p95, Alertmanager 알림)
wait
# 4) 결과를 레포로 가져오기 (분석: python3 scenarios/s1-failover/analyze.py <csv.gz> <주입 epoch>)
mkdir -p evidence/s1 && ssh sd-bastion 'gzip -c /tmp/s1.csv' > evidence/s1/before-k6.csv.gz
cp ~/s1-k6.txt evidence/s1/before-k6.txt; cp ~/s1-inject.txt evidence/s1/before-inject.txt
# 5) 알림 기록
ssh sd-mon 'curl -s 127.0.0.1:9093/api/v2/alerts' > evidence/s1/before-alerts.json
# 6) 복구 — 코드로 노드 재생성 (RTO 측정)
cd terraform && time terraform apply -replace='cloudstack_instance.vm["web01"]'
```

## 기록 (12/05)

### 타임라인 — 1차 (개선 전)
| 시각 | 관찰 | 근거 |
|---|---|---|
| 20:38:01 | k6 50 RPS 시작 | before-k6.txt |
| **20:39:08** | **web01 전원 강제 차단** | before-inject.txt |
| +6 ~ +8 s | 접수번호 조회 15건이 각 2.01 s 지연 — 죽은 web01 연결 대기(`proxy_connect_timeout 2s`) 후 web02로 재시도 | before-k6.csv.gz |
| +14 s | 1건 10.01 s — web01에 이미 보낸 요청이 `proxy_read_timeout 10s` 소진 후 재시도 | 〃 |
| +50 s | Alertmanager **SafeDeskAppDown**(web01) | before-alerts.json |
| +80 s | **NodeDown**(web01) | 〃 |
| +27 s ~ 끝 | **약 13초마다 1건씩 2.01 s** — `fail_timeout 10s`마다 실제 사용자 요청으로 죽은 노드 재확인 (16건) | before-analysis.txt |
| 전 구간 | 공지·슬롯(lb 캐시) 요청은 지연 없음 / 사용자 에러 0건 | |

### 원인
- 감지·우회는 동작(`max_fails=2` + `proxy_next_upstream`) → 에러 0
- 그러나 **대기 시간 설정이 내부망에 비해 너무 김**: 연결 2 s, 응답 10 s
- **재확인 간격이 짧음**: 노드가 죽어 있는 동안 10초마다 사용자 1명이 희생 → 1시간 장애면 약 280명이 2초씩 대기

### 조치 (설계 변경) — `terraform/templates/roles/nginx.conf.tftpl`
| 설정 | 전 | 후 | 근거 |
|---|---|---|---|
| `proxy_connect_timeout` | 2s | **300ms** | 내부망 연결은 1 ms 이내 |
| `proxy_read_timeout` | 10s | **3s** | 앱 p99 약 20 ms (부하 테스트) |
| `fail_timeout` | 10s | **30s** | 재확인 빈도 ⅓ |
적용: `terraform apply -replace='cloudstack_instance.vm["lb"]'` (lb 교체 중 서비스 약 2분 중단 — lb SPOF, recovery-1205.md)

### 전후 비교 — 같은 조건(50 RPS 5분, 부하 60초 후 web01 전원 차단)
| 지표 | 1차 (전) | **2차 (후)** | 변화 |
|---|---|---|---|
| 사용자 에러 | 0 / 15,006 | **0 / 15,006** | 유지 |
| p95 / p99 | 13.2 / 14.0 ms | **13.0 / 14.1 ms** | 동일 |
| **최대 지연** | **10.01 s** | **3.01 s** | −70% |
| **SLO 초과(> 500 ms) 요청** | **32건** | **1건** | **−97%** |
| 재확인 1회 지연 | 2.01 s | **0.31 s** (SLO 이내) | −85% |
| 재확인 간격 | 약 13 s | **약 31 s** | 희생 빈도 ⅓ |
| 장애 직후 지연 | 2.0 s × 15건 | **0.3 s × 5건** | |
| 알림 SafeDeskAppDown / NodeDown | +50 s / +80 s | +56 s / +86 s | 목표(1분 이내) 충족 |
| 노드 복구 작업 (코드로 재생성) | 약 2분 2초 (apply 22.6 s + 기동 99 s) | | recovery-1205.md |

원본: `evidence/s1/{before,after}-*` (k6 CSV·요약, 알림 JSON, 분석, Grafana 캡처) / 기준선(장애 없음): `baseline-*`

### 포스트모템
**무엇이 잘 됐나** — RR + `proxy_next_upstream`으로 노드 1대 상실에도 사용자 에러 0. lb 캐시가 공개 정보 요청을 장애와 무관하게 응답. 알림이 1분 안에 발생. 코드(`-replace`)로 2분 만에 노드 복구.

**무엇이 문제였나** — 기본값에 가까운 대기 시간이 내부망 환경에 맞지 않아, 에러는 없지만 SLO를 넘는 느린 응답이 장애 내내 주기적으로 발생. **에러율만 보면 놓치는 문제** — 지연 분포(최대·꼬리)를 함께 봐야 드러남.

**재발 방지·개선**
1. (완료) 대기 시간·재확인 간격 조정 — 전후 수치로 효과 확인
2. (남은 한계) 처리 중이던 요청은 여전히 최대 3 s — 응답 대기를 더 줄이면 정상 느린 요청까지 잘릴 위험. 근본 해결은 능동 헬스체크(Nginx Plus·HAProxy 등) — 비용·라이선스 트레이드오프로 미채택
3. (남은 한계) **lb 단일 구성** — lb 교체 2분 동안 전체 중단. 자원 증설로 lb 이중화 가능하나 CloudStack 포트포워딩은 VM 1대만 지정 가능(VIP 불가) → CloudStack LB 규칙 등 대안 검토 필요 (보고서 '한계')
4. (절차) 장애 주입 후 **주입 성공 여부를 반드시 확인** — 1차 수동 시도에서 주입이 안 된 채 측정할 뻔함(baseline-NOTE.md) → run.sh에 확인 단계 포함
