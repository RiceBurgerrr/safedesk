# AI 활용 기록

- 지침: [docs/ai-guidelines.md](docs/ai-guidelines.md) (AI 사용 전에 작성, 첫 커밋에 포함) · 에이전트 규칙: [CLAUDE.md](CLAUDE.md)
- 형식: 목적 / AI 출력 / 검증 방법 / 판정 / 조치 / 근거 / 교훈
- 판정: ✅ 그대로 사용 · 🔧 수정 후 사용 · ❌ 틀림(폐기·재설계)
- 원칙: **AI가 틀린 사례는 실제로 발생한 것만** 기록한다

## 활용 범위와 방법

**도구**: Claude (claude.ai 프로젝트 + 사용자 PC 폴더에 연결된 에이전트 기능)

| 구분 | AI(Claude)가 한 일 | 사람이 한 일 |
|---|---|---|
| 설계·문서 | 요구사항·네트워크 표·워크플로 도식·사고 기록·보고서 **초안** | 우선순위·SLO·보안 결정 확정, 초안 검토 |
| 코드 | Terraform, cloud-init, CI 워크플로, Conftest 정책, pre-commit 훅 **초안** | 실행·결과 확인, 커밋 |
| 검증 실행 | tflint·Trivy·Checkov·Conftest를 사용자 PC의 리눅스 환경에서 실행·결과 기록 | `terraform init/validate/plan/apply`(VPN·자격증명 필요), plan 검토 후 승인 |
| 장애 대응 | 에러 해석, 원인 **가설** 제시, 시각 대조 | 콘솔·서버 이벤트 확인, 캡처, 최종 판단 |
| 하지 않은 일 | apply/destroy 실행, 측정값 생성, 키·tfvars 열람 | — |

**검증 방법** (AI 출력 → 반영 전 거친 단계)

| 방법 | 잡아낸 사례 |
|---|---|
| 실제 환경 값과 대조 (콘솔 한도 화면) | #01 |
| `fmt` · `validate` | #02 (통과), #09 (실행 OS 차이) |
| **템플릿을 직접 렌더링해 YAML·결과 파일 검사** (validate가 못 보는 영역) | #05, #08 |
| 실제 실행 결과 | #06 |
| **도구별 공식 검사기** (promtool·amtool·loki -verify-config·alloy fmt/run·k6 inspect) | #10 |
| **독립된 두 측정값 대조** (앱 측 히스토그램 vs 클라이언트 측 k6) | #11 |
| **CI 파이프라인** (push 시 자동 fmt 검사) | #07 |
| **plan을 사람이 읽기** | #04 |
| **서버 측 기록 대조** (콘솔 이벤트 시각·자원 상태) + 다음 날 재현 | #03 |
| 정적분석 커버리지 확인 (도구가 실제로 몇 개 규칙을 적용했는지) | docs/static-analysis.md 3절 |
| 일부러 어긴 코드로 정책 시험 | tests/policy/ |

**통계** (12/12 기준): 16건 — ✅ 2 · 🔧 10 · ❌ 4

## 요약

| # | 날짜 | 작업 | 판정 | 비고 |
|---|---|---|---|---|
| 01 | 11/20 | VM 구성 산정 | ❌ | 클라우드 한도 오가정 |
| 02 | 11/21 | Terraform 초안 | ✅ | 수업 레포 패턴 참조 후 작성, fmt·validate 통과 |
| 03 | 11/21~22 | 첫 배포 실패 원인 진단 | ❌ | 클라이언트 타임아웃으로 오진, 실제는 클라우드 측 배포 실패 |
| 04 | 11/22 | mon SSH 제한 반영 plan | 🔧 | egress CIDR 의미 오해(영구 drift) + mon 교체 예측 틀림 |
| 05 | 11/29 | NTP용 cloud-init 템플릿 | 🔧 | 설정 파일 작성 순서 버그 — 배포 전 렌더링 검증으로 발견 |
| 06 | 11/29 | bastion 경유 수집 명령 | 🔧 | `-i` 키가 ProxyJump 경유지에 적용 안 됨 → 실행 실패 |
| 07 | 11/29 | NTP·bastion Terraform 수정 | 🔧 | fmt 미준수로 커밋 → CI(iac)가 차단 |
| 08 | 12/03 | 역할별 서비스 cloud-init (Nginx) | 🔧 | 배포 대상 버전에 없는 문법(`http2 on`) + add_header 상속 누락 — 배포 전 리뷰로 발견 |
| 09 | 12/04 | 앱 파일 수집 `fileset` | 🔧 | 중괄호 glob이 Windows에서 문법 에러 — 사용자 PC validate로 발견 |
| 10 | 12/04 | 모니터링·로그·부하 테스트 설정 | ✅ | 도구별 공식 검사기로 배포 전 검증 (#08 교훈 적용) |
| 11 | 12/04 | 지연 히스토그램·에러율 패널 | 🔧 | 구간 설계가 실제 지연보다 거침(p95 9.5ms 고정) + 5xx 없을 때 No data — 부하 테스트 중 발견 |
| 12 | 12/05 | S1 장애 주입 결과 판단 | ❌ | 'Broken pipe = 주입 성공'·'측정 구간 5~10초' 두 번 오판 — 데이터로 정정 |
| 13 | 12/07 | 앱 DB 커넥션 풀 | 🔧 | 꺼낼 때 연결 확인 누락 → 오래 쉰 뒤 첫 신고 POST 500 — 백업 복구 훈련 중 발견 |
| 14 | 12/10 | S4 배포 plan 예측 | ❌ | user_data 변경이면 VM 교체라고 예측 → 실제 in-place(cloud-init 재실행 안 됨) — 사용자가 plan 숫자로 발견 |
| 15 | 12/10 | 시계 오차 측정 스크립트 | 🔧 | 외부 HTTPS 의존 → egress 잠금 후 10분마다 차단 로그로 ufw 로그 한도 소진, 측정도 조용히 실패 |
| 16 | 12/12 | 보고서·구성도의 Redis 역할 | 🔧 | 기획 단계의 '세션 저장' 서술을 코드와 대조하지 않고 옮김 → 실제는 레이트 리밋 카운터만 — 외부 검토(다른 AI)로 발견 |

---

## #01 VM 구성이 계정 한도를 초과 (❌)

- **목적**: 서비스 규모(목표 50 RPS)와 이중화 요구에 맞는 VM 구성 산정
- **AI 출력**: 2주차 실습 자료의 한도(16 VM / 16 vCPU / 32GB)를 계정 한도로 가정하고, 7 VM · 9 vCPU · 18GB 구성을 제안
- **검증 방법**: Solid Cloud 콘솔의 계정 한도 화면과 대조
- **판정**: ❌ — 실제 한도는 인스턴스 8 · vCPU 8 · 메모리 16GiB · 스토리지 120GiB. vCPU·메모리 모두 초과
- **조치**: 6 VM(lb·web01·web02·db·cache·mon), 8 vCPU / 16GB / 120GB로 재설계. bastion을 mon에 합침. 자원 증설은 Slack #민원상담에 요청(11/20)
- **근거**: [evidence/ai/01-quota.png](evidence/ai/01-quota.png) — Solid Cloud 계정 한도 화면 (한도 영역만 잘라내 식별 정보 없음)
- **교훈**: 환경 제약은 자료가 아니라 실제 콘솔 값으로 먼저 확정하고 AI에게 입력으로 준다 → CLAUDE.md에 한도 규칙 추가

---

## #02 Terraform 초안 (✅)

- **목적**: 6 VM·격리 네트워크·포트포워딩·인바운드/egress 방화벽·호스트 ufw를 Terraform으로 정의
- **AI에 준 입력**: docs/network.md(포트 표), 수업 Terraform 레포(w3·w9) 구조, 강사 공지(VPN SNAT 출발지 10.0.0.10/32)
  - 수업 레포를 먼저 읽게 한 이유: provider 속성을 AI가 추측하면 틀릴 가능성이 높음(#01 교훈)
  - 수업 레포에서 반영한 플랫폼 특이사항: provider 0.5.0의 source NAT IP null 버그 우회(data source 조회), 템플릿 필터 `^...$` 앵커, 콘솔 키페어 주입 불가 → cloud-init으로 키 주입
- **AI 출력**: `terraform/` (플랫폼 무관 roles.tf·variables.tf + CloudStack 전용 cs_*.tf)
- **검증 방법**: `terraform init` → `fmt -check -recursive` → `validate` (사용자 PC)
- **판정**: ✅ 전부 통과 (수정 없음)
- **이후 검증 결과** (11/22): 실제 배포 성공(첫 배포 실패는 클라우드 측 원인 → #03), tflint·Trivy·Checkov·Conftest 통과(docs/static-analysis.md). 단 plan 단계에서 egress CIDR 의미 오류가 발견됨 → #04. **validate 통과가 의미까지 보장하지는 않았다**
- **근거**: [evidence/terraform/01-validate.png](evidence/terraform/01-validate.png)
- **교훈**: 플랫폼 고유 동작은 AI 지식이 아니라 수업 자료·공지를 입력으로 주면 첫 시도에 통과한다

---

## #03 첫 배포 실패 원인을 잘못 진단 (❌)

- **목적**: 첫 `terraform apply` 실패(VM 6대 타임아웃 + egress 방화벽 530)의 원인 파악과 해결책
- **AI 출력**:
  - 진단: "공유 클라우드가 느려서 provider 대기 시간(기본 900초)이 먼저 끝났다. VM이 실패한 게 아니라 Terraform이 기다리다 포기한 것"
  - egress 530: "가상 라우터가 뜨기 전에 규칙을 만들려 한 순서 문제"
  - 해결책: provider `timeout` 2400초로 상향, egress에 `depends_on` 추가 후 재배포
- **검증 방법**:
  1. 콘솔 Events의 서버 시각 대조 — `VM.CREATE` 시작 15:12:33 → Terraform 종료 15:27:33(정확히 900초) → **서버가 16:12:42(정확히 1시간)에 `Error while deploying Vm`** 기록
  2. 네트워크 상태 확인 — 끝까지 **Allocated**(가상 라우터가 한 번도 정상 기동 안 됨), egress 규칙은 생성·삭제 모두 530
  3. 다음 날 같은 코드로 시험 배포 — lb 1대 약 1분, 나머지 5대 20초 미만에 성공
- **판정**: ❌ — "900초 타임아웃"은 맞았지만 **근본 원인 진단이 틀림**. 클라우드도 1시간 뒤 배포에 실패했으므로, 제시한 해결책(대기 시간 상향)으로는 실패를 막을 수 없었다. egress 530도 순서 문제가 아니라 라우터 부재의 결과
- **조치**:
  - 원인을 "클라우드 측 가상 라우터 생성 실패(일시 장애) 추정"으로 정정 (docs/incidents/2026-11-21-first-apply.md)
  - timeout 상향은 **state 누락 방지 목적**으로만 유지 (목적을 주석에 명시)
  - 재배포 절차 변경: 전체 배포 전에 `-target`으로 1대 시험 배포 → 정상이면 `-parallelism=2`로 나머지
- **근거**: [03-events-vmcreate.png](evidence/terraform/03-events-vmcreate.png), [04-event-error-detail.png](evidence/terraform/04-event-error-detail.png), [02-console-stuck.png](evidence/terraform/02-console-stuck.png), [사고 기록](docs/incidents/2026-11-21-first-apply.md)
- **교훈**: AI는 눈앞의 클라이언트 에러 메시지만 보고 그럴듯한 원인을 단정했다. **서버 측 기록(이벤트 시각·자원 상태)과 대조하기 전까지 AI 진단은 가설로 취급**한다. 장애 대응에서 AI는 가설 후보를 빨리 내는 데 쓰고, 확정은 증거로 한다

---

## #04 egress CIDR 의미 오해 + 변경 방식 예측 틀림 (🔧)

- **목적**: mon:22 ufw를 VPN SNAT 주소로 좁히는 코드 수정을 실제 VM에 반영
- **AI 출력**:
  1. egress 방화벽 코드 `cidr_list = ["0.0.0.0/0"]` (11/21 작성, 수업 레포와 같은 값)
  2. 예측: "cloud-init(user_data)이 바뀌어 mon은 **교체(replace)**로 나올 것"
- **검증 방법**: `terraform plan` 출력을 사람이 읽고 대조
- **판정**: 🔧 두 가지 모두 실제와 달랐음
  1. CloudStack egress 규칙의 CIDR은 **목적지가 아니라 출발지(내부망)** — 클라우드가 `192.168.0.0/24`로 바꿔 저장해 **plan마다 영구 차이(drift)** 발생. 목적지 제한도 이 provider로는 불가
  2. 실제 plan은 mon **제자리 수정(update in-place)**. cloud-init은 첫 부팅에만 실행되므로 그대로 apply했다면 **state는 바뀌었는데 실제 ufw는 그대로**인 불일치가 생겼을 것
- **조치**:
  1. `cidr_list = [var.network_cidr]`로 수정 + 의미 주석 → 재plan에서 egress 차이 사라짐 확인
  2. `terraform apply -replace='cloudstack_instance.vm["mon"]'`로 재생성 → `ufw status`에서 22/tcp ← 10.0.0.10 확인
  3. docs/network.md에 "egress는 출발지 CIDR, 목적지 제한은 호스트 ufw" 반영 (NTP 후보 D 불가 확정)
- **근거**: [05-plan-mon-inplace-egress-drift.txt](evidence/terraform/05-plan-mon-inplace-egress-drift.txt) (수정 전: egress `192.168.0.0/24 → 0.0.0.0/0` 차이, mon `update in-place`), [06-plan-mon-replace.txt](evidence/terraform/06-plan-mon-replace.txt) (수정 후: egress 차이 없음, mon `replaced, as requested`) — 공인 IP 마스킹. 재생성 후 mon `ufw status`: `22/tcp ALLOW IN 10.0.0.10`
- **교훈**: `validate` 통과 ≠ 의도대로 동작. **plan을 사람이 읽는 단계**가 AI 코드의 의미 오류를 잡았다. 클라우드 자원 속성의 의미는 이름이 아니라 실제 저장값으로 확인한다

---

## #05 chrony 설정 파일 작성 순서 버그 (🔧)

- **목적**: NTP A안(mon만 외부 NTP, 나머지는 mon과 동기화)을 cloud-init 템플릿에 반영
- **AI 출력**: `write_files`로 `/etc/chrony/chrony.conf` 작성 + `packages`에 `chrony` 추가
- **검증 방법**: `terraform validate`는 템플릿 내용을 검사하지 않으므로, 템플릿을 Terraform과 같은 규칙으로 **직접 렌더링**해 YAML 파싱·결과 파일 내용 확인 (mon=서버, web01=클라이언트)
- **판정**: 🔧 — YAML·설정 내용은 정상이었지만, 렌더링 결과를 보다가 **cloud-init이 write_files를 패키지 설치보다 먼저 실행**한다는 점을 놓친 것을 발견. 설정 파일이 먼저 생기고 chrony 패키지가 나중에 설치되면 패키지 기본 설정(외부 pool)과 충돌해 어느 쪽이 남을지 보장되지 않음 → 기본 설정이 남으면 클라이언트 VM이 외부 NTP로 나가려다 ufw에 막혀 **조용히 동기화 실패**
- **조치**: 해당 파일에 `defer: true` (패키지 설치 후 작성) + 이유 주석
- **근거**: `terraform/templates/base.cloudinit.tftpl` 커밋 이력, 배포 후 `chronyc sources`로 확인 예정
- **교훈**: validate 통과는 문법만 보장한다. 설정이 "언제, 어떤 순서로" 적용되는지는 렌더링 결과와 실행 단계를 따라가 봐야 보인다

---

## #06 bastion 경유 파일 수집 명령 실패 (🔧)

- **목적**: 7일치 drift 기록(VM 6대)을 사용자 PC로 수집
- **AI 출력**: `scp -i ~/.ssh/safedesk -o ProxyJump=ubuntu@<공인IP>:2222 ubuntu@<내부IP>:...` 반복문
- **검증 방법**: 사용자가 실제 실행
- **판정**: 🔧 — mon은 받아졌지만 내부 5대는 `Permission denied (publickey)`. `-i`로 준 키는 최종 목적지에만 쓰이고 **ProxyJump 경유지 접속에는 넘어가지 않음**. AI가 "agent가 필요할 수 있다"고만 언급하고 명령 자체는 고치지 않았음
- **조치**: `ssh-agent`에 키 등록 또는 `~/.ssh/config`에 `sd-bastion` / `sd-<역할>` 별칭 + `ProxyJump` 등록 → `scp sd-db:...` 형태로 수집 성공
- **근거**: 사용자 터미널 출력(11/29), `evidence/ntp/*.csv` 수집 결과
- **교훈**: "~일 수도 있다"는 단서를 붙인 명령은 결국 실패한다. 알고 있는 함정은 처음부터 명령에 반영해서 준다

---

## #07 Terraform fmt 미준수 코드가 커밋됨 → CI가 차단 (🔧)

- **목적**: NTP A안·bastion 분리 반영 (variables.tf, roles.tf 수정)
- **AI 출력**: 수정한 HCL — `=` 정렬 등 공식 포맷 미준수. AI 환경에서는 Terraform 실행 불가라 fmt를 돌리지 못했고, 사용자에게 `validate`·`plan`만 요청함
- **검증 방법**: GitHub Actions `iac.yml`의 `terraform fmt -check -recursive` 단계 (push 시 자동)
- **판정**: 🔧 — `roles.tf`, `variables.tf` fmt 위반으로 CI 실패, 이후 단계(validate·tflint·Trivy·Checkov·Conftest) 모두 스킵
- **조치**:
  1. 사용자 PC에서 `terraform fmt -recursive` 후 재커밋
  2. **재발 방지**: pre-commit 훅에 Terraform fmt 검사 추가 — .tf 파일이 스테이징되면 커밋 전에 차단 (CI보다 앞단에서)
- **근거**: Actions `iac` 실패 로그(11/29), `.githooks/pre-commit` 변경 이력
- **교훈**: AI가 실행할 수 없는 검사는 "사람에게 무엇을 돌려달라고 할지"까지 빠짐없이 넘겨야 한다. 그리고 그 누락을 CI가 잡았다 — **파이프라인이 사람과 AI 둘 다의 실수를 막는 안전망**으로 동작한 사례

---

## #08 Nginx 설정 — 배포 대상 버전에 없는 문법 + 보안 헤더 상속 누락 (🔧)

- **목적**: lb 역할 cloud-init — TLS 종료, 301, Round Robin + max_fails, 공개 경로 캐시, IP 없는 접근 로그
- **AI 출력**: `nginx.conf.tftpl`
  1. HTTP/2를 `http2 on;`으로 선언 — **nginx 1.25.1 이상** 문법
  2. 캐시 location 안에 `add_header X-Cache-Status`만 선언
- **검증 방법**: 배포 전 렌더링 결과 리뷰 (YAML·크기 검증은 통과했으나 설정 의미는 사람이 읽어야 함). 대상 OS 패키지 버전(Ubuntu 24.04 = nginx 1.24)과 대조
- **판정**: 🔧
  1. 그대로 배포했다면 `nginx -t` 실패 → **lb가 뜨지 않아 서비스 전체 불통**
  2. nginx는 location에 `add_header`가 하나라도 있으면 상위 블록의 `add_header`를 상속하지 않음 → 캐시 경로 응답에서 **nosniff·X-Frame-Options·no-referrer 헤더가 빠짐**
- **조치**: `listen 443 ssl http2`(1.24 문법)로 변경, 캐시 location에 보안 헤더 재선언 + 이유 주석
- **근거**: `terraform/templates/roles/nginx.conf.tftpl` 커밋 이력. 배포 후 `curl -skI https://…/api/notices`로 헤더 확인 예정
- **교훈**: AI는 "최신 문법"을 기본값으로 쓴다. **배포 대상의 실제 패키지 버전**을 입력으로 주거나 결과를 그 버전과 대조해야 한다

---

## #09 `fileset` 중괄호 패턴이 Windows에서 실패 (🔧)

- **목적**: 앱 소스(`requirements.txt`, `safedesk/*.py`)를 user_data에 넣기 위해 파일 목록 수집
- **AI 출력**: `fileset(local.app_dir, "{requirements.txt,safedesk/*.py}")`
- **검증 방법**: 사용자 PC(Windows)에서 `terraform validate`
- **판정**: 🔧 — `failed to glob pattern "..\\app\\{requirements.txt,safedesk\\*.py}": syntax error in pattern`. Windows에서 경로 구분자가 `\`로 바뀌면서 glob의 이스케이프 문자로 해석됨. AI의 검증 환경(리눅스)과 CI(리눅스)에서는 드러나지 않는 **실행 OS 의존 버그**
- **조치**: 중괄호를 없애고 `fileset`을 두 번 호출해 `concat` + 이유 주석
- **근거**: 사용자 validate 출력(12/04), `terraform/roles.tf` 커밋 이력
- **교훈**: "어디서 실행되는가"도 검증 조건이다. 실제 apply를 하는 환경(Windows)에서 validate를 돌리는 단계가 리눅스 CI가 못 잡는 문제를 잡았다

---

## #10 모니터링·로그·부하 테스트 설정 — 공식 검사기로 사전 검증 (✅)

- **목적**: mon(Prometheus·Alertmanager·Loki·Grafana), 전 VM 로그 에이전트(Alloy), k6 부하 스크립트 작성
- **AI 출력**: `terraform/templates/roles/mon/*`, `config.alloy.tftpl`, `agent-setup.sh`, `tests/k6/load.js`, Grafana 대시보드 JSON(18패널)
- **검증 방법**: Terraform validate는 이 파일들의 문법을 보지 않으므로(#05·#08 교훈) **각 도구의 공식 검사기**를 받아 렌더링 결과에 실행
  | 대상 | 검사기 (버전) | 결과 |
  |---|---|---|
  | prometheus.yml | `promtool check config` (3.16.0) | SUCCESS |
  | 알림 규칙 7개 | `promtool check rules` | SUCCESS: 7 rules |
  | alertmanager.yml | `amtool check-config` (0.35.1) | 통과 |
  | loki.yml | `loki -verify-config` (3.7.11) | config is valid |
  | config.alloy | `alloy fmt` + `alloy run` 파싱 (1.22.0) | 모든 노드 평가 완료 |
  | k6 스크립트 3개 프로필 | `k6 inspect` (2.4.0) | 시나리오 정상 해석 |
  | user_data 크기 | 계산 | mon ≈17KB, web ≈20KB (한도 32KB) |
- **판정**: ✅ 수정 없이 통과
- **남은 검증**: 실제 배포 후 서비스 기동·타깃 수집·로그 유입 (Ubuntu 패키지 Prometheus는 2.x라 검사기 버전과 차이)
- **교훈**: 설정의 "의미"는 사람이 읽고, "문법"은 그 도구 자신에게 검사시킨다. 검사기를 먼저 돌리는 습관으로 #08 같은 배포 후 장애를 예방

---

## #11 지연 히스토그램 구간 설계 + 에러율 패널 쿼리 (🔧)

- **목적**: 앱 지연·에러율을 Prometheus로 수집해 Grafana에서 SLO 판정
- **AI 출력**:
  1. 앱 히스토그램 구간 `(0.01, 0.025, 0.05, …)` — 첫 구간 10 ms
  2. 에러율 패널 `sum(rate(5xx)) / clamp_min(sum(rate(all)), …)`
- **검증 방법**: 부하 테스트(ramp, 200 RPS) 중 Grafana 관찰 + **k6 클라이언트 측 결과와 대조**
- **판정**: 🔧
  1. 대시보드 p95가 부하와 무관하게 **9.52 ms에 고정**. k6 실측 조회 p95는 12.6 ms(lb·네트워크 포함) → 앱 측 실제 지연은 10 ms 이하인데, 첫 구간(0~10 ms) 안에서 선형 보간된 값만 나온 것. 구간이 실제 지연 분포보다 거칠어 **측정이 아니라 구간 경계값을 보여 준 셈**
  2. 5xx가 한 건도 없으면 분자 시계열이 존재하지 않아 결과가 **"No data"** (0%가 맞음)
- **조치**:
  1. 구간에 1·2.5·5·7.5·15 ms 추가 (`app/safedesk/main.py`)
  2. `(sum(rate(5xx)) or vector(0)) / …` 로 수정, 대시보드 PromQL 12개 `promtool`로 문법 재검사
  3. SLO 판정 기준을 **클라이언트 측(k6) p95**로 명시, 앱 측 값은 참고용 (docs/verification.md 2절)
- **근거**: `evidence/load/01-grafana-ramp-bastion.png`(9.52 ms 고정, 에러율 No data), `evidence/load/k6-ramp-bastion.txt`
- **교훈**: 문법 검사(#10)를 통과해도 **측정 설계가 데이터에 맞는지**는 실제 데이터를 넣어 봐야 안다. 독립된 두 측정(서버 측 vs 클라이언트 측)을 대조하는 것이 측정 오류를 잡는 방법

---

## #12 S1 장애 주입 결과를 두 번 잘못 판단 (❌)

- **목적**: S1(web01 전원 차단) 실험 진행 중 주입 성공 여부와 측정 구간 판단
- **AI 출력**:
  1. 1차 시도: 터미널의 `ssh_dispatch_run_fatal: Broken pipe`를 보고 **"web01이 정상적으로 꺼졌다는 뜻"**이라고 판단
  2. 2차 시도: `주입: 20:42:55` 출력과 k6 종료(20:43:01)를 보고 **"장애 후 측정 구간이 5~10초뿐이라 짧다"**고 판단
- **검증 방법**: 수집된 데이터와 대조 — Grafana(web01 RPS·up), k6 CSV 초별 분석, Alertmanager 알림 시각, `inject.txt` 기록 시각
- **판정**: ❌ 둘 다 틀림
  1. 실제로는 호스트 키 질문에 답하는 2분 동안 ProxyJump 연결이 끊겨 **명령이 전달되지 않음** — web01 RPS 유지, 실패 0, 알림 0
  2. 실제 주입은 `inject.txt`의 **20:39:08**. "20:42:55"는 전원이 끊긴 서버의 응답을 ssh가 3분 47초 기다리다 타임아웃된 시각. 측정 구간은 약 3분 50초로 **충분했음** (SafeDeskAppDown +50 s가 근거)
- **조치**: 1차 데이터는 "장애 없는 기준선"으로 재분류(baseline-NOTE.md), 2차는 정상 결과로 분석. 재발 방지로 **한 번에 도는 run.sh** 작성 — 시작 전 접속 확인, `ssh -n`, 전원 차단 ssh에 timeout, **주입 후 생존 확인 단계** 포함 → 3차(개선 후) 실행은 문제없이 완료
- **근거**: `evidence/s1/baseline-*`, `before-*`, `scenarios/s1-failover/run.sh`
- **교훈**: 장애 실험에서 터미널 메시지는 **원인이 아니라 증상**이다. "꺼졌다", "짧다" 같은 판단은 독립된 기록(메트릭·알림·타임스탬프 파일)으로 확인한 뒤에 내린다

---

## #13 커넥션 풀이 끊긴 연결을 그대로 내줌 — 신고 접수 500 (🔧)

- **목적**: 앱(FastAPI)의 PostgreSQL 연결 관리 — 12/03 AI가 작성한 `app/safedesk/main.py`
- **AI 출력**: `ConnectionPool(S.database_url, min_size=1, max_size=10, open=False)` — 풀 크기만 지정, 꺼낼 때 연결 상태 확인(`check`) 없음. 부하 테스트(800 RPS)·S1에서는 연결이 계속 쓰여서 문제가 드러나지 않음
- **검증 방법**: 백업 복구 훈련(12/07) 시작 시 신고 3건 접수 → **500, 500, 201**. 훈련과 무관한 에러라 web01·web02 journal 확인 → 둘 다 `discarding closed connection … [BAD]` 직후 POST 500. `systemctl restart postgresql`로 의도적으로 연결을 끊고 재현 → 신고 4건 **전부 500**, 이후 8건 전부 201
- **판정**: 🔧 수정 필요 — 이틀간 요청이 없는 사이 끊긴 연결을 첫 요청이 받아 실패. POST는 nginx가 다른 노드로 재시도하지 않으므로(멱등 아님) 사용자 에러로 노출. **익명 신고 서비스에서 신고 접수 실패는 치명적**(신고자가 재시도하지 않을 수 있음)
- **조치**: `check=ConnectionPool.check_connection` 추가(꺼낼 때마다 확인, 내부망 1 ms 미만) → web01 → web02 순차 `-replace`로 무중단 배포 → DB 재시작 후 같은 재현으로 확인
- **근거**: `scenarios/backup-restore/README.md` '발견', `evidence/backup/restore-run.txt`
- **교훈**: 부하 테스트는 "계속 쓰이는 연결"만 검증한다. **쉬었다가 다시 오는 요청**(야간·주말 뒤 첫 신고)과 **의존 서비스 재시작**은 별도 시나리오로 확인해야 드러난다

---

## #14 user_data만 바뀌면 VM이 교체된다고 예측 — 실제는 in-place (❌)

- **목적**: S4 개선(ufw egress 허용 목록·Alloy 마스킹·Loki 룰)을 7대 전체에 배포
- **AI 출력**: "plan 요약이 `7 to add, 0 to change, 7 to destroy`인지 확인하고 apply"
- **검증 방법**: 사용자가 plan 요약을 예측과 대조 → `0 to add, 7 to change, 0 to destroy`
- **판정**: ❌ CloudStack 프로바이더는 `user_data` 변경을 **그 자리 수정**으로 처리. cloud-init은 첫 부팅에만 실행되므로 apply가 "성공"해도 서버 설정은 개선 전 그대로 → S4 개선 후 측정이 무효가 될 뻔함
- **조치**: 계획 폐기 → `-replace` 7개로 재계획 → `7 to add, 1 to change(포트포워딩 대상 VM ID), 7 to destroy` 확인 후 apply (51초). 앱 수정 배포(12/05·12/07)에서 이미 `-replace`를 쓰고 있었는데 같은 원리를 놓침
- **근거**: `docs/verification.md` 5절, 대화 기록
- **교훈**: plan을 실행 전에 **예측과 숫자로 대조**한다. "성공"한 apply가 실제 변경을 보장하지 않는다 — 설정 변경 후에는 서버에서 직접 확인(`ufw status`, 403 응답 등)

---

## #15 시계 오차 측정이 외부 HTTPS에 의존 — egress 잠금 후 탐지를 가림 (🔧)

- **목적**: NTP 드리프트 측정(11/20, NTP 결정 근거) — 10분마다 시계 오차를 기록하고 `ClockSkew` 알림
- **AI 출력**: `clock-offset.sh` — google.com HTTPS 응답의 Date 헤더와 로컬 시계를 비교 (전 VM, cron 10분)
- **검증 방법**: S4 개선 후 실행 결과에서 **전 VM이 같은 시각에 142.251.x.x:443으로 나가다 차단**(호스트마다 정확히 10건) → 분 단위 집계로 10분 주기 확인 → 같은 시각 journal에 `CRON ... clock-offset.sh`
- **판정**: 🔧 두 가지 문제
  1. ufw 로그는 **분당 3건·묶음 10건**으로 제한 → 이 스크립트가 묶음 10건을 소진해 **사고 시 web02의 443·횡이동 시도가 차단은 됐으나 기록되지 않음** (4444 3건만 기록)
  2. 443이 막힌 뒤로 측정이 **조용히 실패** (CSV에 ERR, 메트릭은 옛 값 유지 → `ClockSkew`가 영원히 안 뜸)
- **조치**: 기준을 chrony로 변경(`chronyc -c tracking`, 일반 VM은 mon·mon은 외부 pool) — 외부 HTTPS 제거. 스크립트를 `templates/roles/clock-offset.sh`로 분리, 운영 VM에는 즉시 반영 후 다음 cron 주기 차단 0건 확인
- **근거**: `evidence/s4/after-result.txt` 2b, `scenarios/s4-secret-egress/README.md`
- **교훈**: egress를 허용 목록으로 바꿀 때는 **우리가 넣은 스크립트·에이전트의 외부 통신부터 목록화**해야 한다. 그리고 측정 스크립트는 실패를 **알려야** 한다(조용한 실패 금지)

---

## #16 보고서·구성도에 Redis를 세션 저장소로 서술 — 실제 구현과 불일치 (🔧)

- **목적**: 최종 보고서(docs/REPORT.md)와 구성도(arch.svg), README 작성
- **AI 출력**: cache(Redis)를 "세션 저장, 공개 정보 캐시, 레이트 리밋", 장애 시 "세션 손실"로 서술. 11월 기획 문서의 표현을 그대로 이어받음
- **검증 방법**: 다른 AI(GPT)에게 보고서 검토를 맡긴 결과 "앱 코드에서 세션 저장을 찾을 수 없다"는 지적 → `app/safedesk/main.py`에서 Redis 사용처 확인: `R.incr`·`R.expire`(레이트 리밋), `R.ping`(헬스체크)뿐
- **판정**: 🔧 서술이 틀림. 앱은 세션이 없는 무상태 API이고, 공개 정보 캐시는 Nginx가 담당. 배점 항목 "도식과 구현의 일치"에 직접 걸리는 오류
- **조치**: 보고서 4장·5장, 구성도, W1 도식, README, network.md를 "레이트 리밋 카운터(IP 해시별 분당)"로 수정. 코드 확인 중 Redis 장애 시 레이트 리밋이 통과(fail-open)하는 설계도 보고서 트레이드오프에 추가
- **근거**: `app/safedesk/main.py` `rate_limit()`, 수정 전 보고서는 git 이력
- **교훈**: 기획 문서의 설계 의도와 최종 구현은 달라질 수 있다. 보고서를 쓸 때는 이전 문서가 아니라 **코드를 원본으로** 대조한다. 같은 이유로 보고서 수치도 요약 문서가 아니라 원본 로그(`evidence/`)와 대조했어야 했다(같은 검토에서 측정 구간 표기 오류 3건이 함께 발견됨)
