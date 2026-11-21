# AI 활용 기록

- 지침: [docs/ai-guidelines.md](docs/ai-guidelines.md) (첫 커밋에 포함)
- 형식: 목적 / AI 출력 / 검증 방법 / 판정 / 조치 / 근거 / 교훈
- 판정: ✅ 그대로 사용 · 🔧 수정 후 사용 · ❌ 틀림(폐기·재설계)

## 요약

| # | 날짜 | 작업 | 판정 | 비고 |
|---|---|---|---|---|
| 01 | 11/20 | VM 구성 산정 | ❌ | 클라우드 한도 오가정 |
| 02 | 11/21 | Terraform 초안 | ✅ | 수업 레포 패턴 참조 후 작성, fmt·validate 통과 |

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
- **남은 검증**: `plan`·`apply` 실제 배포, tflint·Trivy·Checkov 정적분석 — 결과에 따라 이 항목 갱신
- **근거**: `evidence/terraform/01-validate.png` _(첨부 예정)_
- **교훈**: 플랫폼 고유 동작은 AI 지식이 아니라 수업 자료·공지를 입력으로 주면 첫 시도에 통과한다
