# 워크플로 도식

> Mermaid로 작성 (GitHub에서 바로 렌더링). 보고서용 이미지는 `mmdc`로 export → `docs/diagrams/wf-*.png` (12/12 현행 구성 반영)
> 포트·접근 규칙은 [network.md](../network.md) 기준.

## W1. 요청 처리 흐름

```mermaid
sequenceDiagram
    autonumber
    actor U as 학생
    participant LB as lb (Nginx)
    participant W as web01·02
    participant R as cache
    participant D as db
    participant M as mon

    U->>LB: HTTP :80
    LB-->>U: 301 → HTTPS
    U->>LB: HTTPS :443 (TLS 1.2+)
    alt 공개 정보 (공지·예약 시간)
        LB-->>U: 캐시 HIT → 바로 응답
    end
    LB->>W: :8000 RR · 실패 노드 제외·재시도
    W->>R: :6379 레이트 리밋 카운터 (IP 해시별)
    alt 신고 접수 (민감)
        W->>W: 본문 암호화 · IP 솔트 해시
        W->>D: :5432 INSERT (TLS)
        D-->>W: 접수 번호
    else 처리 상태 조회
        W->>D: :5432 SELECT
    end
    W-->>LB: 응답
    LB-->>U: 응답 (민감 응답 no-store)
    W--)M: 로그(본문·IP 없음) → Alloy 마스킹 → Loki
    M--)W: /metrics 수집
```

## W2. CI·배포 흐름

```mermaid
flowchart TB
    subgraph LOCAL["① 개발 PC"]
        direction LR
        A[코드 수정<br/>AI 초안 포함] --> B{pre-commit<br/>gitleaks · terraform fmt}
    end
    subgraph CI["② GitHub Actions (push·PR마다)"]
        direction LR
        D[terraform fmt -check<br/>terraform validate] --> E[tflint · Trivy · Checkov] --> F[Conftest 자체 정책 P1~P3<br/>+ 위반 코드 차단 시험] --> G[gitleaks<br/>커밋 이력 전체]
    end
    subgraph DEPLOY["③ 배포 (VPN 연결된 본인 PC, 사람이 직접)"]
        direction LR
        H[terraform plan -out] --> J{plan 요약 숫자를<br/>예상과 대조} --> K[terraform apply<br/>설정 변경은 -replace<br/>web은 한 대씩] --> L[서버에서 직접 확인<br/>ufw status · 응답 코드<br/>evidence/ 기록]
    end
    LOCAL -- "통과 → git push (실패하면 ①로)" --> CI
    CI -- "전부 통과 (실패·plan 불일치면 ①로)" --> DEPLOY
```

- CI 러너는 VPN 밖이라 `plan`을 못 돌린다 → CI에서는 HCL 정적 검사, plan 기반 정책 검사는 배포 직전 로컬에서.
- `apply`·`destroy`는 CI·AI가 실행하지 않는다 (docs/ai-guidelines.md).

## W3-a. 시나리오 S4 — 시크릿 유출·비정상 egress 대응

```mermaid
flowchart TB
    subgraph INJ["사고 (모의)"]
        direction LR
        S0[web02 로그에 더미 키 노출<br/>SAFEDESK_DUMMY_*] --- S0b[외부 4444·443 연결<br/>db·bastion SSH 시도]
    end
    subgraph PREVENT["① 예방 — 호스트·수집 단계"]
        direction LR
        P1[Alloy가 키 값만 마스킹<br/>Loki에 원값 저장 0건] --- P2[ufw 허용 목록 밖 egress<br/>출발지에서 차단·기록]
    end
    subgraph DETECT["② 탐지"]
        direction LR
        S1[Loki ruler<br/>SecretInLogs · EgressBlocked · LateralBlocked] --> S2[Alertmanager 알림<br/>실측 +8 s]
    end
    subgraph TRIAGE["③ 분석"]
        direction LR
        S3[Loki 조회 collect.py<br/>어느 호스트·언제·어디로] --> S4[AI 분석 보조<br/>원값이 없어 로그 그대로 입력]
    end
    subgraph CONTAIN["④ 봉쇄·제거"]
        direction LR
        S6[격리: 해당 web 앱 중지<br/>lb가 다른 노드로 우회] --> S7[키 교체 -replace random_password<br/>VM은 코드로 재생성]
    end
    subgraph IMPROVE["⑤ 개선"]
        direction LR
        S8[Terraform 변경<br/>egress 허용 목록·마스킹·알림] --> S9[같은 run.sh로 재현<br/>전후 수치 비교] --> S10[포스트모템]
    end
    INJ --> PREVENT --> DETECT --> TRIAGE --> CONTAIN --> IMPROVE
```

## W3-b. 시나리오 S1 — web 노드 장애 → failover

```mermaid
flowchart TD
    F0[k6 50 RPS 실행 중 run.sh] --> F1[web01 전원 강제 차단<br/>주입 시각 기록 · 주입 성공 확인]
    F1 --> F2[Nginx 연결 실패<br/>proxy_next_upstream으로 web02 재시도]
    F2 --> F3[web02 단독 처리<br/>사용자 에러 0 · 지연 분포 관찰]
    F1 --> F4[Prometheus up=0<br/>SafeDeskAppDown +50 s · NodeDown +80 s]
    F4 --> F5[원인 확인 Grafana]
    F5 --> F6[web01 복구<br/>terraform apply -replace 약 2분]
    F6 --> F7[fail_timeout 후 web01 재투입<br/>부하 분산 복귀]
    F3 --> F8[측정: SLO 초과 건수 · 최대 지연<br/>재확인 간격]
    F7 --> F8
    F8 --> F9[개선: 연결 2s→300ms · 응답 10s→3s<br/>fail_timeout 10s→30s → 같은 조건 재측정<br/>SLO 초과 32→1건]
```
