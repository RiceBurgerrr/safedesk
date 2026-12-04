#!/bin/bash
# bastion: 부하 테스트 도구 k6 (측정용 — 운영 환경이라면 bastion에 두지 않음)
set -euxo pipefail
V=$(curl -fsSI https://github.com/grafana/k6/releases/latest | awk -F/ 'tolower($0) ~ /^location/ {print $NF}' | tr -d '\r v')
curl -fsSL -o /tmp/k6.tgz "https://github.com/grafana/k6/releases/download/v$V/k6-v$V-linux-amd64.tar.gz"
tar xzf /tmp/k6.tgz -C /tmp
install -m 0755 "/tmp/k6-v$V-linux-amd64/k6" /usr/local/bin/k6
k6 version | tee /opt/safedesk/k6-version.txt
chown -R ubuntu:ubuntu /opt/safedesk/k6
