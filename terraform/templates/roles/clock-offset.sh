#!/bin/sh
# 시계 오차 기록 (10분마다, cron) → node_exporter textfile → ClockSkew 알림
# 12/10 변경: 기준을 외부 HTTPS(Date 헤더, google.com)에서 chrony로.
#   S4에서 443을 잠근 뒤 이 스크립트가 10분마다 전 VM에서 차단 로그 10건씩을 만들었고
#   (ufw 로그 한도 분당 3건·묶음 10건을 소진 → 실제 사고 기록이 누락), 측정도 조용히 실패하고 있었음
# 기준: 일반 VM은 mon(NTP A안), mon은 외부 pool. chronyc -c tracking 5번째 필드 = 시스템 시계 오차(초)
set -u
CSV=/var/log/safedesk/clock-offset.csv
PROM=/var/lib/prometheus/node-exporter/clock_offset.prom
mkdir -p /var/log/safedesk
[ -f "$CSV" ] || echo "local_epoch,ref,offset_s" > "$CSV"
now=$(date -u +%s)
t=$(chronyc -c tracking 2>/dev/null)
off=$(echo "$t" | cut -d, -f5)
ref=$(echo "$t" | cut -d, -f2)
if [ -z "$off" ] || [ "$ref" = "" ]; then
  echo "$now,,ERR" >> "$CSV"
  exit 0
fi
echo "$now,$ref,$off" >> "$CSV"
printf '# HELP safedesk_clock_offset_seconds local clock minus chrony reference (mon, or external pool on mon)\n# TYPE safedesk_clock_offset_seconds gauge\nsafedesk_clock_offset_seconds %s\nsafedesk_clock_offset_last_check_timestamp_seconds %s\n' "$off" "$now" > "$PROM.tmp" && mv "$PROM.tmp" "$PROM"
