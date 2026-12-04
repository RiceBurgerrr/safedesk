#!/bin/bash
set -euxo pipefail
chmod 0600 /etc/safedesk/backup_key
cat > /etc/cron.d/safedesk-backup <<CRON
*/15 * * * * root /usr/local/bin/safedesk-backup.sh
CRON
chmod 0644 /etc/cron.d/safedesk-backup
