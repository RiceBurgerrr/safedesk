# 사용한 오픈소스

| 이름 | 버전 | 라이선스 | 용도 | 출처 |
|---|---|---|---|---|
| Terraform | | BUSL-1.1 | IaC (도구로만 사용, 재배포 없음) | https://github.com/hashicorp/terraform |
| terraform-provider-cloudstack | | MPL-2.0 | CloudStack provider | https://github.com/cloudstack/terraform-provider-cloudstack |
| Nginx | | BSD-2-Clause | LB·TLS 종료 | https://nginx.org |
| PostgreSQL | | PostgreSQL License | DB | https://www.postgresql.org |
| Redis | | _(버전별 확인: ≤7.2 BSD-3, 7.4+ RSALv2/SSPL, 8.0+ AGPLv3 선택 가능)_ | 세션 캐시 | https://redis.io |
| Prometheus | | Apache-2.0 | 메트릭 | https://prometheus.io |
| Grafana | | AGPL-3.0 | 대시보드 (수정·재배포 없음) | https://grafana.com |
| Loki | | AGPL-3.0 | 로그 (수정·재배포 없음) | https://grafana.com/oss/loki |
| Alertmanager | | Apache-2.0 | 알림 | https://prometheus.io |
| k6 | | AGPL-3.0 | 부하 테스트 (도구로만 사용) | https://k6.io |
| tflint / Trivy / Checkov / Conftest / gitleaks | 0.66.0 / 0.76.2 / 3.4.6 / 0.71.1 / | MPL-2.0 / Apache-2.0 / Apache-2.0 / Apache-2.0 / MIT | 정적분석·정책·시크릿 스캔 (CI·로컬 실행만) | 각 GitHub |


## 앱 의존성 (`app/requirements.txt`, 수정·재배포 없이 pip 설치해 사용)

| 이름 | 버전 | 라이선스 | 용도 |
|---|---|---|---|
| FastAPI | 0.115.6 | MIT | 웹 프레임워크 |
| Uvicorn | 0.34.0 | BSD-3-Clause | ASGI 서버 |
| psycopg (binary, pool) | 3.2.3 | **LGPL-3.0** | PostgreSQL 드라이버 — 수정 없이 동적 사용(라이브러리 링크)이라 앱 코드 공개 의무 없음 |
| redis-py | 5.2.1 | MIT | Redis 클라이언트 |
| cryptography | 44.0.0 | Apache-2.0 / BSD-3-Clause | 신고 본문 암호화(Fernet) |
| prometheus-client | 0.21.1 | Apache-2.0 | 메트릭 |

> 인프라 도구 버전은 설치 후 실제 값으로 채운다.
