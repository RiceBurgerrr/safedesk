# 사고 기록: 첫 배포(apply) 실패와 state 누락 — 2026-11-21

> 상태: **해결** (11/22 재배포 성공). 남은 일: 11/21 망가진 네트워크 정리(관리자). 확정되지 않은 원인은 "추정"으로 표시.
> 시각 출처: **파일 수정 시각(초 단위)** = `tfplan`, `terraform.tfstate` / 그 외는 작업 메시지 기준 근사값.
> 서버 기준 정확한 시각은 콘솔 이벤트(VM.CREATE 등)로 보강 예정. 캡처는 `evidence/terraform/`에 보관.

## 1. 요약
첫 `terraform apply`에서 **클라우드가 VM 배포 자체에 실패**했다(서버 측 1시간 후 `VM.CREATE ERROR`). 그 전에 Terraform은 provider 대기 시간(기본 900초)에서 먼저 타임아웃났고, egress 방화벽 생성도 실패했다. 타임아웃 난 VM은 클라우드에는 생성됐지만 **Terraform state에 기록되지 않아** `terraform destroy`로 정리할 수 없는 상태가 됐다. VM은 Starting 상태에 멈춰 Stop·Destroy도 되지 않았다.

## 2. 타임라인
| 시각(근사) | 관찰 | 조치 |
|---|---|---|
| 15:10 | `plan` 실패: CloudStack API 401 (zone·template·offering 조회 전부) | tfvars 키 값에 콤마가 섞여 서명 불일치 → 수정 (tfvars 수정 15:12) |
| **15:12:06** | `plan -out tfplan` 완료 (tfplan 파일 시각) → 직후 `apply tfplan` 시작 | |
| **15:12:33** | 서버 이벤트 `VM.CREATE` Scheduled·Started (콘솔 Events) | |
| 15:16 | 3분 30초 경과, 콘솔에서 VM 전부 Starting | 대기 (정상 범위로 판단) |
| **15:27:33** | apply 종료 (terraform.tfstate 마지막 기록 시각) — **VM.CREATE 시작 후 정확히 900초**. 에러: VM 6대 `Timeout while waiting for async job to finish`, egress 방화벽 `errorcode 530 Failed to create firewall rule` | |
| 15:31 | `terraform state list` → 네트워크·egress·data만 있음, **VM 6대 누락** | destroy 보류 (네트워크만 지우려다 실패할 것으로 판단) |
| 15:32 | 코드 수정 (아래 4절) | provider 바이너리에서 `timeout` 속성 존재 확인 후 반영 |
| 15:38 | VM 여전히 Starting, Stop 불가 | 상태 변화 대기. 계속 멈춰 있으면 Slack #민원상담에 강제 정리 요청 |
| 15:41 | VM 여전히 Starting | 상태 변화 대기 (콘솔 로그아웃 — 클라우드 측 작업에는 영향 없음) |
| **16:12:42** | 서버 이벤트 `VM.CREATE` **ERROR** — `Error while deploying Vm` (VM.CREATE 시작 후 정확히 1시간) — 캡처 `evidence/terraform/03-events-vmcreate.png`, `04-event-error-detail.png` | |
| 16:52 | 5대(lb·web01·web02·cache·mon) **Stopped**, db(Medium)만 Starting — 캡처 `evidence/terraform/02-console-stuck.png` | Starting→Stopped는 클라우드가 시작 실패 후 멈춘 것으로 추정 → 이벤트에서 원인 확인 후 5대 Expunge 삭제, db는 대기 |
| 11/21 밤 | VM 6대 전부 콘솔에서 Expunge 완료 (db 포함) | |
| 11/22 16:30 | `terraform destroy` → egress 규칙 삭제 실패 `530 Failed to delete egress firewall rule` ×2 | |
| 11/22 16:32 | 콘솔 확인: 네트워크 상태 **Allocated**(한 번도 Implemented 안 됨), egress 규칙 2개 **실제로 존재**. `state rm` egress 후 destroy → `530 Failed to delete network` | |
| 11/22 16:33 | 콘솔 UI에서도 egress 규칙 삭제 불가 | 사용자 권한으로 정리 불가 → 관리자 요청(평일) 대상 |
| 11/22 16:35 | 망가진 네트워크를 state에서 제외(`state rm cloudstack_network.main`) | 관리자 정리 대기, 새 네트워크로 진행 |
| 11/22 ~16:40 | **시험 배포**: `apply -target` 로 새 네트워크 + lb 1대 → **약 1분 만에 생성 완료** (Still creating 50초 로그 후 완료) | 같은 코드·같은 설정으로 정상 동작 → 11/21 실패는 **클라우드 측 일시 장애**로 판단 |
| 11/22 ~16:43 | 나머지 5대 + 포트포워딩·방화벽·egress `apply -parallelism=2` → **20초 미만**에 완료, 에러 없음 | |
| 11/22 16:44 | mon(bastion) 키 접속 성공, `cloud-init status: done`, ufw 규칙 설계와 일치, drift 첫 기록(-1초, 해상도 내) | **서비스 인프라 복구** |
| 11/22 16:46 | 검증: SSH 출발지 10.0.0.10 보존 확인 / egress 443 허용 / 허용 목록 밖(1.1.1.1:22) 차단 | mon:22 ufw를 VPN SNAT 주소로 좁히도록 코드 수정 |

## 3. 원인
| # | 현상 | 원인 | 확정 여부 |
|---|---|---|---|
| 1 | Terraform 타임아웃 | provider 비동기 대기 기본 900초 | **확정** — 서버 VM.CREATE 시작 15:12:33 → Terraform 종료 15:27:33 = 900초 |
| 1-b | **VM 배포 실패 (근본 원인)** | **가상 라우터 생성 실패 추정**: 네트워크가 끝까지 Allocated(라우터가 떠야 Implemented) → VM이 붙을 네트워크가 준비되지 않아 1시간 후 실패 | 라우터 실패 정황 강함(Allocated, egress 생성·삭제 모두 530). 라우터가 왜 실패했는지는 관리자 로그 필요 |
| 2 | state 누락 | 타임아웃 시 provider가 생성 중인 VM ID를 state에 쓰지 못함 | 확인 (`state list`) |
| 3 | egress 생성·삭제 실패 | 규칙은 DB에 기록됐지만 라우터가 없어 적용·삭제 불가 | 1-b의 결과로 판단. depends_on 추가는 순서 보강일 뿐 원인 해결은 아님 |
| 4 | Starting→Stopped / db만 Starting 고착 | 1-b와 같은 원인으로 추정. 5대는 1시간 후 실패 처리돼 Stopped, db는 미처리 | 관리자 확인 필요 |

## 4. 조치와 설계 변경
- `provider.tf`: `timeout = var.async_timeout` (기본 2400초) — **state 누락 방지용일 뿐, 배포 실패 자체는 못 막음** (클라우드가 1시간 뒤 실패했으므로). 근본 원인 해결 전 재배포 보류
- `cs_access.tf`: `cloudstack_egress_firewall`에 `depends_on = [cloudstack_instance.vm]`
- 정리 절차: VM이 Running/Error가 되면 콘솔에서 **Expunge** 삭제 → `terraform destroy` → 콘솔에서 인스턴스·네트워크·공인 IP 비었는지 확인
- _(재배포 결과 기록 예정)_

## 4-1. 전후 비교
| 항목 | 11/21 (실패) | 11/22 (재배포) |
|---|---|---|
| 네트워크 상태 | Allocated에서 멈춤 | Implemented |
| VM 생성 | 1시간 후 `Error while deploying Vm` | lb 1대 약 1분, 나머지 5대 20초 미만 |
| egress 규칙 | 생성 530 → 삭제도 530 | 정상 생성 (VM 이후 생성되도록 depends_on) |
| 배포 방식 | 6대 동시 | lb 1대 시험 → 나머지 parallelism=2 |

## 5. 교훈 (보고서 '재현성' 절 소재)
- **큰 배포 전에 작은 시험 배포**: 6대를 한 번에 올리기 전에 1대로 플랫폼 상태를 확인하면 실패 비용(1시간 + 수동 정리)을 줄인다
- `tfplan`(바이너리)에는 tfvars 값(API 키 포함)이 평문으로 들어간다 → .gitignore(`tfplan*`)로 커밋 차단 + **사용 후 삭제** (시크릿 관리 절)
- Terraform은 실패해도 롤백하지 않는다. 생성 중 타임아웃은 **state 밖의 고아 자원**을 만들고, 그 자원은 한도(100% 사용 설계)를 잡아먹어 재배포를 막는다.
- 실패 직후 `destroy`부터 하면 안 된다. **`state list`로 Terraform이 아는 자원부터 확인**해야 했다.
- 대기 중 Ctrl+C로 끊는 것도 같은 결과를 낳는다.
- 플랫폼 특성(느린 생성, 라우터 지연 생성)은 기본값이 아니라 실측으로 정해야 한다.
- **첫 판단('느려서 Terraform이 먼저 포기')은 틀렸다.** 서버 이벤트 시각을 대조하니 클라우드도 실패했다 → 클라이언트 쪽 로그만 보고 원인을 단정하지 말 것

## 6. 남은 일
- [ ] 콘솔 이벤트로 서버 기준 시각 보강 (VM.CREATE 시작·NETWORK.CREATE·라우터 생성)
- [x] VM 정리 완료 (11/21 밤, 6대 Expunge)
- [ ] 망가진 네트워크·egress 규칙 정리 → 관리자 요청 (평일)
- [x] 새 네트워크로 lb 1대 시험 배포 → 약 1분 만에 성공 (11/22)
- [x] 나머지 5대 `-parallelism=2`로 배포 — 20초 미만 (11/21 실패 시 1시간 후 실패와 대비)
- [ ] 재배포 소요 시간 측정 (이번 실패와 비교)
- [ ] egress 530 원인 확정 → 확정되면 ai-log #03(❌)
- [ ] 캡처: apply 에러 화면, state list, 콘솔 Starting 화면(공인 IP 마스킹)
