# 네트워크·접근 제어 설계

> 실제 IP는 `terraform.tfvars`(커밋 금지)에서 주입한다. 이 문서는 **역할 이름**으로만 적는다.
> 원칙: 기본 차단(default deny) → 필요한 흐름만 허용. 관리 접근은 bastion 한 곳으로만.
> 11/29 변경: 자원 2배 증설로 **bastion을 mon에서 분리**(Small 1대), **NTP A안 적용**(5절)

## 1. 외부 경계 — CloudStack 가상 라우터 (Terraform)

### 1-1. 인바운드 (port forward + firewall)
| # | 공인 포트 | 대상 | 출발지 | 용도 | Terraform 자원 |
|---|---|---|---|---|---|
| E1 | 80/tcp | lb:80 | 0.0.0.0/0 | HTTPS로 301 리다이렉트 | `cloudstack_port_forward`, `cloudstack_firewall` |
| E2 | 443/tcp | lb:443 | 0.0.0.0/0 | 서비스 (TLS 1.2+) | 〃 |
| E3 | 2222/tcp | bastion:22 | **VPN SNAT /32만** | 관리 SSH | 〃 |

- 그 외 공인 포트는 열지 않는다. Grafana(3000)·Prometheus(9090)는 **외부 포트 없음** → SSH 터널로만 접근.

### 1-2. 아웃바운드 (egress firewall, 네트워크 단위)

> CloudStack egress 규칙의 CIDR은 **출발지(내부망)** 지정이라 목적지는 제한할 수 없다(11/22 확인). 목적지 제한이 필요하면 호스트 ufw outgoing 규칙으로 한다.
| # | 프로토콜/포트 | 목적지 | 용도 |
|---|---|---|---|
| O1 | 53/udp | 0.0.0.0/0 | DNS |
| O2 | 80/tcp, 443/tcp | 0.0.0.0/0 | 패키지 설치·업데이트 |
| O3 | 123/udp | 0.0.0.0/0 | NTP — 11/29 허용(5절 A안). 네트워크 단위 규칙이라 **mon 외 VM은 호스트 ufw outgoing으로 외부 123 차단** |

## 2. 내부 — 호스트별 ufw (default deny incoming)

| 호스트 | 포트 | 허용 출발지 | 용도 |
|---|---|---|---|
| **bastion** | 22/tcp | VPN SNAT(10.0.0.10/32) | 관리 진입점 |
| | 9100/tcp | mon | node exporter |
| **lb** | 80, 443/tcp | any (라우터 경유) | 서비스 |
| | 22/tcp | bastion | 관리 |
| | 9100, 9113/tcp | mon | node / nginx exporter |
| **web01·02** | 8000/tcp | lb, mon | 앱 (mon은 `/metrics` 수집) |
| | 22/tcp | bastion | 관리 |
| | 9100/tcp | mon | node exporter |
| **db** | 5432/tcp | web01, web02 | PostgreSQL (**web에서만**) |
| | 22/tcp | bastion, mon | 관리 / 15분 백업 pull(mon) |
| | 9100, 9187/tcp | mon | node / postgres exporter |
| **cache** | 6379/tcp | web01, web02 | Redis 레이트 리밋 카운터 (requirepass) |
| | 22/tcp | bastion | 관리 |
| | 9100, 9121/tcp | mon | node / redis exporter |
| **mon** | 22/tcp | bastion | 관리 |
| | 123/udp | 내부망 | 내부 NTP 서버 (chrony) |
| | 3100/tcp | 전 VM | Loki (Alloy 로그 push) |
| | 9090, 3000, 9093 | **127.0.0.1에만 바인드** | Prometheus·Grafana·Alertmanager (SSH 터널: `ssh -L 3000:127.0.0.1:3000 sd-mon`) |

- SSH는 전 호스트 **키 인증만** (`PasswordAuthentication no`, `PermitRootLogin no`).
- 각 호스트 22번은 bastion에서만 (db만 백업용으로 mon 추가) → 관리 접근 경로 1개, 접근 로그도 bastion에 집중.
- **아웃바운드(ufw outgoing)**: 12/10(S4 개선)부터 **기본 차단** + 아래 허용 목록. (이전: 기본 허용, mon 외 VM의 외부 123만 차단)

### 2-1. 나가는 방향 허용 목록 (ufw default deny outgoing, 코드: `roles.tf` `out_*`)

| 대상 | 허용 (목적지:포트) | 이유 |
|---|---|---|
| 전 VM 공통 | any:53 (udp·tcp), any:67/udp, any:80/tcp | DNS, **DHCP 임대 갱신(막으면 IP를 잃음)**, Ubuntu 보안 업데이트(서명 검증) |
| 전 VM (구축 단계만) | any:443/tcp | apt·pip·Grafana 저장소·k6 — **cloud-init 마지막에 삭제**(`egress_lockdown`) |
| mon 외 전 VM | mon:123/udp, mon:3100/tcp | 내부 NTP(A안), 로그 전송(Alloy) |
| bastion | 각 VM:22, lb:80·443 | 관리 SSH, k6 |
| lb | web01·02:8000 | 앱 |
| web01·02 | db:5432, cache:6379 | DB, 레이트 리밋 |
| mon | any:123/udp, 각 VM:9100, lb:9113, db:9187·22, cache:9121, web01·02:8000 | 외부 NTP, 지표 수집, 15분 백업 pull |
| db, cache | (공통만) | 바깥으로 먼저 나갈 일이 없음 |

- 차단은 ufw 로그(`[UFW BLOCK] … OUT=`)로 남고 Loki ruler가 `EgressBlocked`(80·443 제외) 알림 — S4 실측 +8 s
- 남은 위험: 80번으로의 유출 — 도메인 기반 egress 프록시가 필요(상용화 시)
- 주의: ufw 로그는 분당 3건·묶음 10건 한도 → 잡음이 한도를 쓰면 사고 기록이 누락됨(S4에서 실제 발생, 자체 측정 스크립트 원인 → chrony 기준으로 교체)

## 3. 주요 흐름 요약
```
사용자 ─443→ lb ─8000→ web01/02 ─5432→ db
                              └─6379→ cache
관리자(VPN) ─2222→ bastion ─22→ 각 호스트
각 호스트 ─Alloy(마스킹)→ mon:3100 (Loki)      mon ─scrape→ 각 exporter
mon ─ssh→ db : pg_dump (15분, pull 방식) → mon에 보관
```

## 4. 결정 필요 / 메모
- **NTP — ⏸ 보류 (측정 후 결정)**: 처음엔 123/udp 없이 배포하고, VM 시계가 실제로 얼마나 틀어지는지 재서 정한다.
  - 측정: 각 VM에서 cron(1시간)으로 `로컬 시각 − HTTPS Date 헤더(443, 이미 허용)` 차이를 node_exporter textfile collector에 `safedesk_clock_offset_seconds`로 기록 → Grafana로 며칠간 추이 확인 (헤더 해상도 1초)
  - 판단 기준(초안): 하루 drift가 1초 미만이면 **C(아무것도 안 열고 kvm-clock 사용 + 오프셋 감시 알림)**, 그 이상이면 **A(mon만 외부 NTP, 다른 VM은 mon을 시간 서버로)**
  - 후보: A mon만 외부 NTP / B htpdate(443) / C 열지 않음(kvm-clock) / ~~D 목적지 IP 제한~~ (CloudStack egress는 출발지 CIDR만 지정 → 불가, 11/22 확인)
  - 보고서: "측정 기반 결정" 사례로 트레이드오프 절에 넣는다
- **백업 방식 (확정)**: db → mon push 대신 **mon이 db로 pull**. db에서 mon으로 가는 길을 새로 안 열어도 되고, db가 털려도 백업을 지우거나 조작할 수 없음.
- **S4 개선 (12/10 적용)**: 호스트별 egress 허용 목록 → 2-1절, 전후 비교는 `scenarios/s4-secret-egress/README.md`

## 5. NTP 보류 결정을 위한 시계 drift 실측 (11/22 ~ 11/29)

> 원본: `evidence/ntp/*.csv` (VM별 10분 간격, 약 990회) · 그래프: `evidence/ntp/drift.png`
> 측정: 로컬 시각 − HTTPS `Date` 헤더 (해상도 1초, 네트워크 지연 포함) · NTP 미개방 상태

![drift](../evidence/ntp/drift.png)

| VM | 측정 기간 | 시작 offset | 11/29 offset | 기울기(선형회귀) | 측정 실패 |
|---|---|---|---|---|---|
| lb | 6.87일 | −1 s | −2 s | **−0.19 s/일** | 3 |
| web01 | 6.87일 | 0 s | −4 s | **−0.50 s/일** | 1 |
| web02 | 6.87일 | 0 s | −3 s | **−0.50 s/일** | 2 |
| cache | 6.87일 | 0 s | −4 s | **−0.48 s/일** | 0 |
| db | 6.87일 | −1 s | −3 s | **−0.31 s/일** | 2 |
| mon | 6.86일 | −1 s | −3 s | **−0.28 s/일** | 1 |

**관찰**
1. 모든 VM이 같은 방향(느려짐)으로 **선형** 누적 — 하루 0.2~0.5초. 스스로 되돌아오지 않는다
2. VM 사이 차이도 벌어진다 — 7일 만에 lb(−2.3초)와 web01(−3.9초) 사이 **약 1.6초**. 30일이면 약 7초 차이 예상
3. 측정 실패가 **11/23 20:00에 5대 동시** 발생 → VM 문제가 아니라 그 시각 외부 통신(클라우드 egress 또는 기준 서버) 일시 장애로 판단

**판단 기준 대비**: 초안 기준 "하루 drift < 1초면 C(열지 않음)"는 **충족**(최대 0.5초/일).
그러나 drift가 무한히 누적되고 VM 간 차이도 커진다는 점은 기준을 정할 때 고려하지 않았다.

**결정 (11/29): A안** — 장기 운영에서 무한 누적은 감시만으로 감당할 수 없고, 보안 사고 분석(S4)에서 여러 VM 로그의 순서를 맞추려면 VM 간 시각 일치가 필요하다.
공격 표면 증가는 **외부 NTP 통신 지점을 mon 1대로 제한**해 최소화한다.
- egress 방화벽에 123/udp 추가 (네트워크 단위) → mon 외 VM은 ufw outgoing으로 외부 123 차단, `mon:123`만 허용
- mon: chrony 서버(외부 pool 동기화 + 내부망 `allow`, 외부 단절 시에도 `local stratum 10`으로 내부 일치 유지)
- 나머지: chrony 클라이언트(`server mon`)
- Conftest P3 허용 목록에 udp 123 추가 (정책 변경 이력은 git)
- **검증 계획**: 같은 drift 스크립트를 계속 돌려 적용 전(선형 누적)과 적용 후(0 근처 유지)를 비교

| 안 | 내용 | 장점 | 단점 |
|---|---|---|---|
| C | 그대로 열지 않음 + offset 감시 알림(예: |offset| > 2초) | 공격 표면 그대로 | 알림이 나면 수동 보정 필요, 장기 운영 부적합 |
| A | mon만 외부 NTP(123/udp), 나머지는 mon을 시간 서버로 | 외부로 나가는 NTP는 1대, VM 간 시각 일치 | egress 규칙 추가(네트워크 단위라 다른 VM은 ufw outgoing으로 막아야 함), mon 의존 |
| B | htpdate로 443 Date 헤더 기준 주기 보정 | 새 포트 없음 | 1초 정밀도, 비표준 |
