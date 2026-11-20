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
| tflint / Trivy / Checkov / Conftest / gitleaks | | MPL-2.0 / Apache-2.0 / Apache-2.0 / Apache-2.0 / MIT | 정적분석·정책·시크릿 스캔 | 각 GitHub |

> 버전은 설치 후 실제 값으로 채운다. 앱 의존성(pip)은 `app/requirements.txt` 확정 후 추가.
