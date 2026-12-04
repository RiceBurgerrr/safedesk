#!/bin/bash
set -euxo pipefail
chown redis:redis /etc/redis/safedesk.conf && chmod 0640 /etc/redis/safedesk.conf
grep -q "^include /etc/redis/safedesk.conf" /etc/redis/redis.conf || echo "include /etc/redis/safedesk.conf" >> /etc/redis/redis.conf
systemctl restart redis-server
