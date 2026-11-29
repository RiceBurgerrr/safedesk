# SafeDesk 앱

FastAPI 기반 익명 상담·신고 API. web01·web02에서 uvicorn으로 :8000 실행.

| 경로 | 분류 | 캐시 | 비고 |
|---|---|---|---|
| `GET /healthz` | 상태 | — | DB 실패 시 503 (lb·Prometheus 헬스체크) |
| `GET /metrics` | 상태 | — | Prometheus (mon에서만 접근, ufw) |
| `GET /api/notices` | 공개 | public 30s | lb 캐시 대상 |
| `GET /api/slots` | 공개 | public 5s | 예약 가능 시간 |
| `POST /api/reports` | **민감** | no-store | 본문 암호화 저장, IP는 솔트 해시, 레이트 리밋 |
| `GET /api/reports/{receipt}` | **민감** | no-store | 접수번호로 상태만 조회 (본문 반환 안 함) |
| `POST /api/bookings` | 민감 | no-store | 상담 예약, 레이트 리밋 |
| `GET /admin/reports` | 관리자 | no-store | Bearer 토큰, 접근마다 `admin_access` 로그 |

환경변수는 `safedesk/config.py` 참고 — 값은 `/etc/safedesk/app.env`(0600)에만 둔다.
`SAFEDESK_ENCRYPTION=off`는 암호화 성능 비교 실험용(운영 금지).

모든 데이터는 테스트용이다. 실제 개인정보를 넣지 않는다.
