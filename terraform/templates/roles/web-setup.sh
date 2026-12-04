#!/bin/bash
# web01·web02: 앱 설치·기동 (cloud-init runcmd에서 1회 실행)
set -euxo pipefail
id safedesk >/dev/null 2>&1 || useradd --system --home /opt/safedesk --shell /usr/sbin/nologin safedesk
mkdir -p /var/log/safedesk && chown safedesk:safedesk /var/log/safedesk && chmod 0750 /var/log/safedesk
python3 -m venv /opt/safedesk/venv
/opt/safedesk/venv/bin/pip install --no-cache-dir -q -r /opt/safedesk/app/requirements.txt
chown -R root:root /opt/safedesk/app && chmod -R a+rX /opt/safedesk/app
systemctl daemon-reload
systemctl enable --now safedesk
