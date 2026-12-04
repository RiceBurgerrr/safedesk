#!/bin/bash
# lb: 자체서명 TLS 인증서 생성 + Nginx 설정 적용
set -euxo pipefail
mkdir -p /etc/nginx/tls /var/cache/nginx/safedesk
if [ ! -f /etc/nginx/tls/safedesk.key ]; then
  openssl req -x509 -newkey rsa:2048 -sha256 -days 365 -nodes \
    -subj "/CN=safedesk.local" \
    -keyout /etc/nginx/tls/safedesk.key -out /etc/nginx/tls/safedesk.crt
  chmod 0600 /etc/nginx/tls/safedesk.key
fi
rm -f /etc/nginx/sites-enabled/default
ln -sf /etc/nginx/sites-available/safedesk /etc/nginx/sites-enabled/safedesk
# 기본 access_log(IP 포함) 끄기 — 서버 블록의 익명 로그만 남긴다
sed -i 's#^\s*access_log /var/log/nginx/access.log;#\taccess_log off;#' /etc/nginx/nginx.conf
nginx -t
systemctl reload nginx || systemctl restart nginx
