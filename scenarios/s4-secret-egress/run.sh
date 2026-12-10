#!/usr/bin/env bash
# S4 한 번에 실행 — 레포 루트에서 Git Bash:  bash scenarios/s4-secret-egress/run.sh before|after
set -u
TAG=${1:-before}; OUT=evidence/s4; mkdir -p "$OUT"
D=scenarios/s4-secret-egress
for h in sd-web02 sd-mon sd-db; do timeout 20 ssh -n "$h" true || { echo "$h 접속 불가 — 중단 (ssh $h true 로 호스트 키 먼저)"; exit 1; }; done

echo "== 사고 주입: $(date '+%H:%M:%S')"
ssh sd-web02 'bash -s' < "$D/inject.sh" | tee "$OUT/$TAG-inject.txt"
T0=$(grep ^t_start "$OUT/$TAG-inject.txt" | cut -d= -f2)

echo "== 탐지 대기 (Loki 수집 + 룰 평가, 최대 3분) — 알림 뜨면 바로 넘어감"
for i in $(seq 1 18); do
  n=$(ssh -n sd-mon "curl -s 127.0.0.1:9093/api/v2/alerts" | grep -oE '"alertname":"(SecretInLogs|EgressBlocked|LateralBlocked)"' | sort -u | wc -l)
  [ "$n" -ge 2 ] && break; sleep 10
done
sleep 20
TQ=$(date +%s)

{
ssh sd-mon "python3 - $TAG $T0 $TQ" < "$D/collect.py"
echo "-- 4. web02 ufw 기본 정책"
ssh -n sd-web02 'sudo ufw status verbose | grep -i default'
} 2>&1 | tee "$OUT/$TAG-result.txt"

# 원값 저장 여부 판정: 마스킹 안 된 더미 값(접두사 + 16진수 24자) 이 Loki에 있나
raw=$(grep -cE 'SAFEDESK_DUMMY_[0-9a-f]{24}' "$OUT/$TAG-result.txt")
echo "== 판정: Loki 원값 저장 ${raw}건 / 결과 → $OUT/$TAG-*.txt" | tee -a "$OUT/$TAG-result.txt"
