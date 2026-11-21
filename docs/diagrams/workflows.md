# 워크플로 도식

> Mermaid로 작성 (GitHub에서 바로 렌더링). 보고서 PDF용 SVG는 `mmdc`로 export.
> 포트·접근 규칙은 [network.md](../network.md) 기준.

## W1. 요청 처리 흐름

```mermaid
sequenceDiagram
    autonumber
    actor U as 학생 (브라우저)
    participant LB as lb · Nginx
    participant W as web01 / web02
    participant R as cache · Redis
    participant D as db · PostgreSQL
    participant M as mon · Loki/Prometheus

    U->>LB: HTTP :80
    LB-->>U: 301 → HTTPS
    U->>LB: HTTPS :443 (TLS 1.2+)
    alt 공개 정보 (공지·예약 가능 시간)
        LB-->>U: Nginx 캐시 HIT 시 바로 응답
    end
    LB->>W: :8000 Round Robin (max_fails로 장애 노드 제외)
    W->>R: :6379 세션 조회 (requirepass)
    alt 신고 접수 (민감)
        W->>W: 본문 암호화 · IP 솔트 해시
        W->>D: :5432 INSERT (캐시 거치지 않음)
        D-->>W: 접수 번호
    else 처리 상태 조회
        W->>D: :5432 SELECT (접수 번호 기준)
    end
    W-->>LB: 응답
    LB-->>U: 응답 (민감 응답은 Cache-Control: no-store)
    W--)M: JSON 구조화 로그 (본문·원본 IP 없음) → Loki :3100
    M--)W: /metrics 수집 (Prometheus)
```

## W2. CI·배포 흐름

```mermaid
flowchart LR
    subgraph LOCAL["개발 PC"]
        A[코드 수정<br/>AI 초안 포함] --> B{pre-commit<br/>gitleaks}
        B -- 시크릿 발견 --> A
    end

    B -- 통과 --> C[git push]

    subgraph CI["GitHub Actions (push·PR마다)"]
        C --> D[terraform fmt -check<br/>terraform validate]
        D --> E[tflint · Trivy · Checkov]
        E --> F[Conftest<br/>사용자 정의 정책]
        F --> G[gitleaks<br/>커밋 이력 전체]
    end

    G -- 실패 --> A
    G -- 통과 --> H

    subgraph DEPLOY["배포 (VPN 연결된 본인 PC, 사람이 직접)"]
        H[terraform plan -out] --> I[plan → JSON<br/>Conftest 재검사]
        I --> J{사람이 plan 검토}
        J -- 거부 --> A
        J -- 승인 --> K[terraform apply]
        K --> L[서비스 확인 · 캡처<br/>evidence/]
    end
```

- CI 러너는 VPN 밖이라 `plan`을 못 돌린다 → CI에서는 HCL 정적 검사, plan 기반 정책 검사는 배포 직전 로컬에서.
- `apply`·`destroy`는 CI·AI가 실행하지 않는다 (docs/ai-guidelines.md).

## W3-a. 시나리오 S4 — 시크릿 유출·비정상 egress 대응

```mermaid
flowchart TD
    S0[모의 사고 주입<br/>더미 시크릿 SAFEDESK_DUMMY_* 노출<br/>+ 비정상 egress 모의 로그] --> S1

    subgraph DETECT["탐지"]
        S1[Loki 알림 규칙<br/>· 로그에 시크릿 패턴<br/>· 허용 목록 밖 목적지로 egress] --> S2[Alertmanager 알림]
    end

    S2 --> S3

    subgraph TRIAGE["분석"]
        S3[Loki 쿼리로 범위 확인<br/>어느 호스트·언제부터·무엇이] --> S4[AI 분석 보조<br/>마스킹한 로그만 입력]
        S4 --> S5[사람이 원본 로그로 재확인]
    end

    S5 --> S6

    subgraph CONTAIN["봉쇄·제거"]
        S6[해당 호스트 egress 차단] --> S7[시크릿 폐기·재발급<br/>앱 재배포]
    end

    S7 --> S8

    subgraph IMPROVE["개선"]
        S8[Terraform·ufw 변경<br/>호스트별 egress 허용 목록] --> S9[재현 → 탐지·차단 확인<br/>전후 수치 비교]
        S9 --> S10[포스트모템]
    end
```

## W3-b. 시나리오 S1 — web 노드 장애 → failover

```mermaid
flowchart TD
    F0[k6로 목표 부하 실행 중] --> F1[web01 중지<br/>장애 주입 시각 기록]
    F1 --> F2[Nginx max_fails 초과<br/>web01을 upstream에서 제외]
    F2 --> F3[web02 단독 처리<br/>에러율·p95 관찰]
    F1 --> F4[Prometheus up=0<br/>Alertmanager 알림]
    F4 --> F5[원인 확인]
    F5 --> F6[web01 복구<br/>재시작 또는 terraform apply로 재생성]
    F6 --> F7[Nginx가 web01 다시 포함<br/>부하 분산 복귀]
    F3 --> F8[측정: failover 시간,<br/>그동안 에러율, p95 변화]
    F7 --> F8
    F8 --> F9[포스트모템 + 개선<br/>예: health check 간격·max_fails 조정 전후 비교]
```
