# 정적 분석 결과와 조치

> 대상: `terraform/` (11/22 기준) · 실행: 로컬(리눅스) + GitHub Actions `iac.yml`
> 원본 출력: `evidence/static/`

## 1. 결과 요약

| 도구 | 버전 | 결과 | 조치 |
|---|---|---|---|
| tflint | 0.66.0 (terraform ruleset, preset `all`) | 경고 1건 → **0건** | `terraform_standard_module_structure` 예외 처리 (2절) |
| Trivy (`trivy config`) | 0.76.2 | 실패 0건 | — |
| Checkov | 3.4.6 | 통과 0 / 실패 0 / **검사 자원 0개** | — (3절) |

## 2. 조치하지 않은(예외) 항목

| 도구 | 규칙 | 내용 | 예외 사유 |
|---|---|---|---|
| tflint | `terraform_standard_module_structure` | 루트에 `main.tf`가 없음 | 홈랩 이전을 위해 **플랫폼 무관 파일(variables·roles·templates)**과 **CloudStack 전용 파일(cs_*.tf)**을 의도적으로 분리. `main.tf`로 합치면 교체 경계가 사라짐. 설정: `terraform/.tflint.hcl` |

## 3. "0건"의 의미 — 커버리지 확인

결과가 깨끗하다고 안전하다고 보지 않고, **실제로 몇 개의 규칙이 우리 자원에 적용됐는지** 확인했다.

| 도구 | 적용된 규칙 | CloudStack 관련 |
|---|---|---|
| Trivy | 52개 PASS | **1개**뿐 (`CLDSTK-0001` user_data에 민감 정보 없음). 나머지 51개는 AWS 15·Azure 12·GCP 24 — 해당 자원이 없어 자동 통과 |
| Checkov | 0개 | **CloudStack 미지원** (`resource_count: 0`) |
| tflint | Terraform 언어 규칙만 | CloudStack 전용 플러그인 없음 |

→ **결론**: 상용 정적분석 도구로는 이 인프라의 보안 설정(방화벽 출발지, 포트포워딩 대상, egress 범위)을 **사실상 검사하지 못한다.**
"High 0건" 목표는 형식상 달성했지만 근거로는 약하다.

## 4. 보완: 직접 작성한 정책 (Policy as Code)

빈 커버리지를 메우기 위해 이 인프라의 보안 요구사항을 Conftest 0.71.1(OPA/Rego) 정책으로 작성했다 → `terraform/policy/safedesk.rego`

| # | 정책 | 근거 요구사항 |
|---|---|---|
| P1 | 관리 포트(22·2222 등 80/443 외)는 `0.0.0.0/0`에 열지 않는다 | SSH는 VPN SNAT 주소에서만 |
| P2 | SSH 포트포워딩(private 22)은 bastion으로만 (11/29 mon에서 분리) | 관리 경로 단일화 |
| P3 | egress는 허용 목록(53·123/udp, 80·443/tcp)만, `all` 프로토콜 금지 | egress 최소화 (123은 11/29 drift 실측 후 추가) |

각 정책은 **일부러 규칙을 어긴 코드로 실제로 걸러지는지** 시험했다 (안내서 권장 방식) — `tests/policy/run.sh`, 결과 `evidence/static/conftest.txt`

| 입력 | 기대 | 결과 |
|---|---|---|
| 실제 코드 `terraform/*.tf` | 통과 | ✅ 4 tests, 4 passed |
| `bad/p1_ssh_world.tf` — 관리 SSH 2222를 변수로 0.0.0.0/0에 개방 | P1 1건 | ✅ 차단 |
| `bad/p2_ssh_to_db.tf` — SSH 포워딩을 db로 | P2 1건 | ✅ 차단 |
| `bad/p3_egress_smtp_all.tf` — SMTP 25/tcp + protocol all (11/29 이전엔 NTP 123을 위반 예시로 사용) | P3 2건 | ✅ 둘 다 차단 |

**설계 포인트**
- `--combine`으로 모든 .tf를 합쳐 검사 → `var.X`로 숨긴 값도 `variables.tf` 기본값으로 해석 (P1 위반 예시가 변수 경유)
- 값을 정적으로 알 수 없는 포트(변수·함수)는 관리 포트로 간주(보수적 판단)
- **한계**: tfvars로 기본값을 덮어쓰는 경우는 HCL 검사로 못 본다 → `variables.tf`의 validation(0.0.0.0/0 금지)으로 이중 방어. plan JSON 기반 검사는 배포 직전 로컬에서 (W2 도식)

## 5. 자동화

- `.github/workflows/iac.yml`: push/PR마다 fmt → validate → tflint → Trivy(HIGH·CRITICAL 시 실패) → Checkov → **Conftest(정책 + 위반 코드 시험)**
- `.github/workflows/security.yml`: gitleaks (커밋 이력 전체)
- plan/apply는 CI에서 하지 않음 (러너가 VPN 밖, apply는 사람이 plan 확인 후 직접)
