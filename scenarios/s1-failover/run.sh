#!/usr/bin/env bash
# S1 실험을 한 번에 실행 (레포 루트에서, Git Bash):  bash scenarios/s1-failover/run.sh after
# 12/05 수동 실행에서 겪은 문제를 반영:
#   - 호스트 키 질문 대기 중 연결 끊김 → 시작 전에 접속 확인
#   - 백그라운드 ssh 입력 대기로 정지 → ssh -n
#   - 전원 차단 후 ssh가 3분 47초 대기 → timeout + ServerAlive
#   - 명령을 나눠 치다 장애 주입 시점이 밀림 → 한 스크립트로 고정 (부하 시작 60초 후 주입)
set -u
TAG=${1:-after}
OUT=evidence/s1
mkdir -p "$OUT"

timeout 20 ssh -n sd-web01 true || { echo "web01 접속 불가 — 중단 (호스트 키 확인: ssh sd-web01 true)"; exit 1; }
ssh -n sd-bastion 'rm -f /tmp/s1.csv'

ssh -n sd-bastion 'k6 run -e BASE=https://192.168.0.10 -e PROFILE=steady --out csv=/tmp/s1.csv /opt/safedesk/k6/load.js' > "$OUT/$TAG-k6.txt" 2>&1 &
K6=$!
echo "부하 시작: $(date)  (5분, 50 RPS)"
sleep 60

date +%s > "$OUT/$TAG-inject.txt"
echo "장애 주입: $(date)"
timeout 10 ssh -n -o ConnectTimeout=5 -o ServerAliveInterval=2 -o ServerAliveCountMax=2 sd-web01 'sudo systemctl poweroff --force --force' >/dev/null 2>&1 || true

sleep 5
if timeout 10 ssh -n -o ConnectTimeout=5 sd-web01 true >/dev/null 2>&1; then
  echo "경고: web01 살아있음 — 주입 실패 (결과 무효)"
else
  echo "확인: web01 응답 없음 — 주입 성공"
fi

wait "$K6"
echo "부하 종료: $(date)"
ssh -n sd-bastion 'gzip -c /tmp/s1.csv' > "$OUT/$TAG-k6.csv.gz"
ssh -n sd-mon 'curl -s 127.0.0.1:9093/api/v2/alerts' > "$OUT/$TAG-alerts.json"
ls -la "$OUT"/"$TAG"-*
