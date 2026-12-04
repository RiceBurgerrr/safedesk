#!/bin/bash
# 모든 VM: 로그 수집 에이전트(Grafana Alloy) → mon Loki
# 수집: auth.log(관리자 접근 기록), ufw.log(차단 기록, S4), 역할별 서비스 로그
set -euxo pipefail
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://apt.grafana.com/gpg.key | gpg --dearmor --yes -o /etc/apt/keyrings/grafana.gpg
echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" > /etc/apt/sources.list.d/grafana.list
apt-get update -q
DEBIAN_FRONTEND=noninteractive apt-get install -y -q alloy
# 로그 읽기 권한만 (adm: syslog·nginx, safedesk: 앱 로그)
usermod -aG adm alloy
if getent group safedesk >/dev/null; then usermod -aG safedesk alloy; fi
install -m 0644 /opt/safedesk/config.alloy /etc/alloy/config.alloy
systemctl enable alloy
systemctl restart alloy
