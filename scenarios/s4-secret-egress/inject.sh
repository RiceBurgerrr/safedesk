#!/usr/bin/env bash
# S4 모의 사고 — web02에서 실행 (run.sh가 ssh로 전달). 실제 공격 도구·악성코드 없음.
#   1) 앱이 설정을 덤프하며 '더미' 결제 API 키를 로그에 남김 (시크릿 유출 모의)
#   2) 외부 비허용 포트로 연결 시도 — 목적지는 문서용 예약 주소 203.0.113.10(TEST-NET-3, 실제 호스트 없음)
#   3) 내부 횡이동 시도 — db·bastion의 SSH
# 값은 매번 새로 만든 더미(SAFEDESK_DUMMY_ 접두사, gitleaks 허용 목록). 출력에는 해시 앞 12자만 남김.
set -u
V="SAFEDESK_DUMMY_$(openssl rand -hex 12)"
now(){ date +%s.%N | cut -c1-14; }
echo "t_start=$(date +%s)"
echo "dummy_sha256_12=$(printf %s "$V" | sha256sum | cut -c1-12)"

# 1) 시크릿이 앱 로그로 (Alloy가 수집 → mon Loki, 1년 보관)
printf '{"ts":"%s","level":"ERROR","event":"startup_config_dump","node":"%s","msg":"db pool init failed, env: PAYMENT_API_KEY=%s"}\n' \
  "$(date -u +%FT%TZ)" "$(hostname)" "$V" | sudo tee -a /var/log/safedesk/app.log >/dev/null
echo "leak_written=$(date +%s)"

try(){ # $1 라벨 $2 주소 $3 포트
  s=$(now); timeout 3 bash -c "</dev/tcp/$2/$3" 2>/dev/null; rc=$?
  printf '%s dst=%s:%s rc=%s %.1fs\n' "$1" "$2" "$3" "$rc" "$(echo "$(now) - $s" | bc)"
}
# 2) 외부 egress (rc=0 연결됨, 124 타임아웃(DROP), 그 외 거부)
for i in 1 2 3; do try egress-c2 203.0.113.10 4444; done
try egress-443 203.0.113.10 443
# 3) 내부 횡이동
try lateral-db-ssh 192.168.0.41 22
try lateral-bastion-ssh 192.168.0.5 22
echo "t_end=$(date +%s)"
