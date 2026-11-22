# 네트워크·접근 제어 설계

> 실제 IP는 `terraform.tfvars`(커밋 금지)에서 주입한다. 이 문서는 **역할 이름**으로만 적는다.
> 원칙: 기본 차단(default deny) → 필요한 흐름만 허용. 관리 접근은 mon(bastion) 한 곳으로만.

## 1. 외부 경계 — CloudStack 가상 라우터 (Terraform)

### 1-1. 인바운드 (port forward + firewall)
| # | 공인 포트 | 대상 | 출발지 | 용도 | Terraform 자원 |
|---|---|---|---|---|---|
| E1 | 80/tcp | lb:80 | 0.0.0.0/0 | HTTPS로 301 리다이렉트 | `cloudstack_port_forward`, `cloudstack_firewall` |
| E2 | 443/tcp | lb:443 | 0.0.0.0/0 | 서비스 (TLS 1.2+) | 〃 |
| E3 | 2222/tcp | mon:22 | **VPN SNAT /32만** | 관리 SSH (bastion) | 〃 |

- 그 외 공인 포트는 열지 않는다. Grafana(3000)·Prometheus(9090)는 **외부 포트 없음** → SSH 터널로만 접근.

### 1-2. 아웃바운드 (egress firewall, 네트워크 단위)

> CloudStack egress 규칙의 CIDR은 **출발지(내부망)** 지정이라 목적지는 제한할 수 없다(11/22 확인). 목적지 제한이 필요하면 호스트 ufw outgoing 규칙으로 한다.
| # | 프로토콜/포트 | 목적지 | 용도 |
|---|---|---|---|
| O1 | 53/udp | 0.0.0.0/0 | DNS |
| O2 | 80/tcp, 443/tcp | 0.0.0.0/0 | 패키지 설치·업데이트 |
| O3 | ⏸ 123/udp | — | NTP — **보류: 시계 drift 측정 후 결정** (4절) |

## 2. 내부 — 호스트별 ufw (default deny incoming)

| 호스트 | 포트 | 허용 출발지 | 용도 |
|---|---|---|---|
| **lb** | 80, 443/tcp | any (라우터 경유) | 서비스 |
| | 22/tcp | mon | 관리 |
| | 9100, 9113/tcp | mon | node / nginx exporter |
| **web01·02** | 8000/tcp | lb, mon | 앱 (mon은 `/metrics` 수집) |
| | 22/tcp | mon | 관리 |
| | 9100/tcp | mon | node exporter |
| **db** | 5432/tcp | web01, web02 | PostgreSQL (**web에서만**) |
| | 22/tcp | mon | 관리 + 백업 pull |
| | 9100, 9187/tcp | mon | node / postgres exporter |
| **cache** | 6379/tcp | web01, web02 | Redis 세션 (requirepass) |
| | 22/tcp | mon | 관리 |
| | 9100, 9121/tcp | mon | node / redis exporter |
| **mon** | 22/tcp | 라우터(E3) | bastion |
| | 3100/tcp | 전 VM | Loki (promtail 로그 push) |
| | 9090, 3000, 9093 | localhost만 | Prometheus·Grafana·Alertmanager (SSH 터널) |

- SSH는 전 호스트 **키 인증만** (`PasswordAuthentication no`, `PermitRootLogin no`).
- mon 외 호스트의 22번은 mon에서만 → 관리 접근 경로 1개, 접근 로그도 mon 한 곳에 집중.

## 3. 주요 흐름 요약
```
사용자 ─443→ lb ─8000→ web01/02 ─5432→ db
                              └─6379→ cache
관리자(VPN) ─2222→ mon ─22→ 각 호스트
각 호스트 ─promtail→ mon:3100 (Loki)      mon ─scrape→ 각 exporter
mon ─ssh→ db : pg_dump (15분, pull 방식) → mon에 보관
```

## 4. 결정 필요 / 메모
- **NTP — ⏸ 보류 (측정 후 결정)**: 처음엔 123/udp 없이 배포하고, VM 시계가 실제로 얼마나 틀어지는지 재서 정한다.
  - 측정: 각 VM에서 cron(1시간)으로 `로컬 시각 − HTTPS Date 헤더(443, 이미 허용)` 차이를 node_exporter textfile collector에 `safedesk_clock_offset_seconds`로 기록 → Grafana로 며칠간 추이 확인 (헤더 해상도 1초)
  - 판단 기준(초안): 하루 drift가 1초 미만이면 **C(아무것도 안 열고 kvm-clock 사용 + 오프셋 감시 알림)**, 그 이상이면 **A(mon만 외부 NTP, 다른 VM은 mon을 시간 서버로)**
  - 후보: A mon만 외부 NTP / B htpdate(443) / C 열지 않음(kvm-clock) / ~~D 목적지 IP 제한~~ (CloudStack egress는 출발지 CIDR만 지정 → 불가, 11/22 확인)
  - 보고서: "측정 기반 결정" 사례로 트레이드오프 절에 넣는다
- **백업 방식 (확정)**: db → mon push 대신 **mon이 db로 pull**. db에서 mon으로 가는 길을 새로 안 열어도 되고, db가 털려도 백업을 지우거나 조작할 수 없음.
- **S4 개선 설계 후보**: 지금 egress는 네트워크 전체에 443을 열어둔 상태. 사고 후 개선안으로 **호스트별 egress 허용 목록**(db·cache는 외부 통신 차단, ufw `default deny outgoing`)을 적용하고 전후 비교 → ⑧ "개선 설계와 전후 수치"
