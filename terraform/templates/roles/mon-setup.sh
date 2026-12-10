#!/bin/bash
# mon: 백업 cron + 모니터링 스택 (Prometheus·Alertmanager: Ubuntu 패키지 / Loki·Grafana: Grafana apt 저장소)
# 설정 파일은 /opt/safedesk/mon 에 먼저 두고 패키지 설치 후 복사 (dpkg 설정 파일 충돌 방지)
set -euxo pipefail
S=/opt/safedesk/mon

# --- 백업 ---
chmod 0600 /etc/safedesk/backup_key
echo "*/15 * * * * root /usr/local/bin/safedesk-backup.sh" > /etc/cron.d/safedesk-backup
chmod 0644 /etc/cron.d/safedesk-backup

# --- Prometheus · Alertmanager (내부 전용: 127.0.0.1) ---
install -d /etc/prometheus/rules
install -m 0644 $S/prometheus.yml /etc/prometheus/prometheus.yml
install -m 0644 $S/alerts.yml /etc/prometheus/rules/safedesk.yml
install -m 0644 $S/alertmanager.yml /etc/prometheus/alertmanager.yml
echo 'ARGS="--web.listen-address=127.0.0.1:9090 --storage.tsdb.retention.time=30d"' > /etc/default/prometheus
echo 'ARGS="--web.listen-address=127.0.0.1:9093 --cluster.listen-address="' > /etc/default/prometheus-alertmanager
promtool check config /etc/prometheus/prometheus.yml
systemctl restart prometheus prometheus-alertmanager

# --- Loki · Grafana ---
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://apt.grafana.com/gpg.key | gpg --dearmor --yes -o /etc/apt/keyrings/grafana.gpg
echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" > /etc/apt/sources.list.d/grafana.list
apt-get update -q
DEBIAN_FRONTEND=noninteractive apt-get install -y -q -o Dpkg::Options::=--force-confnew loki grafana

install -m 0644 $S/loki.yml /etc/loki/config.yml
install -d -o loki /var/lib/loki && install -d /etc/loki/rules/fake
install -m 0644 $S/loki-rules.yml /etc/loki/rules/fake/safedesk.yml   # S4: 로그 기반 보안 알림
systemctl enable loki && systemctl restart loki

install -m 0644 $S/grafana-datasources.yml /etc/grafana/provisioning/datasources/safedesk.yaml
install -m 0644 $S/grafana-dashboards.yml /etc/grafana/provisioning/dashboards/safedesk.yaml
install -d -o grafana -g grafana /var/lib/grafana/dashboards/safedesk
install -m 0644 $S/dashboard-safedesk.json /var/lib/grafana/dashboards/safedesk/overview.json
# Grafana: 127.0.0.1만, 관리자 비밀번호는 Terraform 생성값, 외부 통신(통계·업데이트 확인) 끔
cat $S/grafana.env >> /etc/default/grafana-server
systemctl enable grafana-server && systemctl restart grafana-server
