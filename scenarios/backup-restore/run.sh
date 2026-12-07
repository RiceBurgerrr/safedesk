#!/usr/bin/env bash
# 백업 복구 훈련 (RPO/RTO 측정) — 레포 루트에서, Git Bash:  bash scenarios/backup-restore/run.sh
# 시나리오: 운영자 실수로 safedesk DB 삭제(dropdb) → 탐지 → mon의 최신 백업으로 복구
#   - 복구 경로: mon --(운영자 PC, ssh 파이프)--> db. mon→db 쓰기 경로는 설계상 없음(백업 키는 pg_dump 전용)
#   - 덤프는 PC 디스크에 남지 않음(파이프)
#   - 백업 직후 '신고 3건'을 넣고 사고 → 이 3건이 RPO만큼 유실되는 걸 확인
set -u
OUT=evidence/backup; mkdir -p "$OUT"
LOG="$OUT/restore-run.txt"; : > "$LOG"
say(){ echo "$(date '+%H:%M:%S') $*" | tee -a "$LOG"; }
LB=https://192.168.0.10

# 0) 접속 확인 (호스트 키 질문이 중간에 뜨면 실험이 꼬임 — S1 교훈)
for h in sd-bastion sd-mon sd-db; do timeout 20 ssh -n "$h" true || { echo "$h 접속 불가 — 중단 (ssh $h true 로 호스트 키 먼저)"; exit 1; }; done

# 1) 15분 백업 주기와 겹치지 않게: 백업 후 2~8분 구간에서 시작
r=$((10#$(date +%M) % 15))
if [ $r -lt 2 ]; then w=$(( (2-r)*60 )); elif [ $r -gt 8 ]; then w=$(( (17-r)*60 )); else w=0; fi
[ $w -gt 0 ] && { say "백업 주기 회피: ${w}초 대기"; sleep $w; }

# 2) 사고 전 상태
B=$(ssh -n sd-mon 'sudo ls -1t /var/backups/safedesk/ | grep ^safedesk- | head -1')
BTS=$(ssh -n sd-mon "sudo stat -c %Y /var/backups/safedesk/$B")
BSZ=$(ssh -n sd-mon "sudo stat -c %s /var/backups/safedesk/$B")
say "최신 백업: $B (완료 $(date -d @$BTS '+%H:%M:%S'), ${BSZ} bytes)"
ssh -n sd-mon 'sudo tail -3 /var/log/safedesk/backup.log' | sed 's/^/  backup.log: /' | tee -a "$LOG"
cnt(){ ssh -n sd-db "sudo -u postgres psql -tAc 'SELECT count(*) FROM reports' safedesk" 2>/dev/null; }
C0=$(cnt); say "백업 시점 이후 상태 — reports ${C0}건"

# 3) 백업 이후 신고 3건 접수 (유실 대상)
ssh -n sd-bastion "printf '%s' '{\"category\":\"other\",\"body\":\"RPO 측정용 더미 신고입니다\"}' > /tmp/br.json
  for i in 1 2 3; do curl -sk -o /dev/null -w '%{http_code} ' -H 'Content-Type: application/json' --data-binary @/tmp/br.json $LB/api/reports; done; echo" | sed 's/^/  POST: /' | tee -a "$LOG"
C1=$(cnt); say "사고 직전 — reports ${C1}건 (백업 후 +$((C1-C0)))"

# 4) 프로브: bastion에서 1초마다 /healthz (최대 15분)
ssh -n sd-bastion "rm -f /tmp/br-probe.txt; nohup timeout 900 bash -c 'while :; do echo \$(date +%s) \$(curl -sk -m 2 -o /dev/null -w %{http_code} $LB/healthz); sleep 1; done' > /tmp/br-probe.txt 2>&1 &"
sleep 5

# 5) 사고 주입
T0=$(date +%s); say "사고 주입: dropdb --force safedesk"
ssh -n sd-db 'sudo -u postgres dropdb --force safedesk' 2>&1 | tee -a "$LOG"
ssh -n sd-db "sudo -u postgres psql -tAc \"SELECT 1 FROM pg_database WHERE datname='safedesk'\"" | grep -q 1 \
  && { say "경고: DB 남아있음 — 주입 실패"; exit 1; } || say "확인: safedesk DB 없음 — 주입 성공"

# 6) 탐지 대기 (실제 운영이라면 알림을 보고 운영자가 판단하는 구간) — 여기선 503 확인 후 30초 뒤 복구 시작
for i in $(seq 1 30); do ssh -n sd-bastion 'tail -1 /tmp/br-probe.txt' | grep -q ' 5' && break; sleep 2; done
say "탐지: /healthz 5xx 확인"; sleep 30

# 7) 복구
T1=$(date +%s); say "복구 시작: createdb + pg_restore ($B)"
ssh -n sd-db 'sudo -u postgres createdb -O safedesk safedesk' 2>&1 | tee -a "$LOG"
ssh -n sd-mon "sudo cat /var/backups/safedesk/$B" | ssh sd-db 'sudo -u postgres pg_restore -d safedesk --exit-on-error' 2>&1 | tee -a "$LOG"
T2=$(date +%s); say "pg_restore 완료 ($((T2-T1))초)"

# 8) 서비스 복귀 대기 — 끊긴 커넥션은 풀이 버리고 새로 맺음. 60초 안에 안 돌아오면 앱 재시작(기록)
T3=""
for i in $(seq 1 60); do
  c=$(timeout 5 ssh -n sd-bastion "curl -sk -m 2 -o /dev/null -w %{http_code} $LB/healthz")
  [ "$c" = 200 ] && { T3=$(date +%s); break; }; sleep 1
done
if [ -z "$T3" ]; then
  say "60초 내 미복귀 → web01·web02 앱 재시작"
  ssh -n sd-web01 'sudo systemctl restart safedesk'; ssh -n sd-web02 'sudo systemctl restart safedesk'
  for i in $(seq 1 60); do c=$(timeout 5 ssh -n sd-bastion "curl -sk -m 2 -o /dev/null -w %{http_code} $LB/healthz"); [ "$c" = 200 ] && { T3=$(date +%s); break; }; sleep 1; done
fi
say "서비스 복귀: /healthz 200"

# 9) 결과
C2=$(cnt)
sleep 10; ssh -n sd-bastion "pkill -f '[t]imeout 900 bash'; cat /tmp/br-probe.txt" > "$OUT/restore-probe.txt"
ssh -n sd-mon 'curl -s 127.0.0.1:9093/api/v2/alerts' > "$OUT/restore-alerts.json"
{
echo "== 결과 =="
echo "백업 완료 → 사고:  $((T0-BTS))초  ← 실측 RPO (데이터 유실 구간)"
echo "유실 데이터:        reports $((C1-C2))건 (사고 직전 ${C1} → 복구 후 ${C2}, 백업 시점 ${C0})"
echo "사고 → 복구 시작:   $((T1-T0))초  (탐지+판단, 훈련에선 503 확인 후 30초로 고정)"
echo "복구 작업:          $((T2-T1))초  (createdb + pg_restore, ${BSZ} bytes)"
echo "복구 → 서비스 복귀: $((T3-T2))초"
echo "총 RTO(사고→복귀):  $((T3-T0))초"
echo "probe 5xx 구간:     $(awk '$2!=200{n++} END{print n+0}' "$OUT/restore-probe.txt")초"
echo "설계 목표: RPO ≤ 15분(백업 주기) / BackupStale 알림 30분"
} | tee -a "$LOG"
