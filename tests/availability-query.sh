#!/usr/bin/env bash
# 관측 기간 가용성 조회 — mon에서 실행:  ssh sd-mon 'bash -s' < tests/availability-query.sh > evidence/availability/availability-1212.txt
# Prometheus 데이터는 mon 재생성(12/10) 이후만 있음. 조회식(PromQL)과 결과를 함께 남긴다.
P=127.0.0.1:9090/api/v1/query
q(){ curl -sG "$P" --data-urlencode "query=$1" | python3 -c 'import sys,json;r=json.load(sys.stdin)["data"]["result"];print(r[0]["value"][1] if r else "없음(결과 없음)")'; }
HEALTH='max(up{job="safedesk-app"}) * on() max(up{job="node",host="lb"}) * on() max(up{job="node",host="db"})'
run(){ echo "## $1"; echo "PromQL: $2"; echo "결과: $(q "$2")"; echo; }
echo "# SafeDesk 관측 기간 가용성 — 조회 시각 $(date '+%F %T %Z') (Prometheus @ mon)"
echo "# 정상 정의: web 1대 이상 up, lb up, db up 이 동시에 성립 (서버 기준, 사용자 요청 기준 아님)"
echo
run "Prometheus 수집 시작 시각 (epoch)" 'min_over_time(timestamp(up{job="prometheus"})[7d:1m])'
run "관측 시간 (시간, 15초 수집 횟수 기준)" 'count_over_time(up{job="prometheus"}[7d]) * 15 / 3600'
run "1분 표본 수 (전체)" "count_over_time(($HEALTH)[7d:1m])"
run "1분 표본 수 (정상)" "sum_over_time(($HEALTH)[7d:1m])"
run "정상 비율" "avg_over_time(($HEALTH)[7d:1m])"
run "앱 요청 수 (/metrics 제외)" 'sum(increase(safedesk_http_requests_total[7d]))'
run "앱 5xx 비율" 'sum(increase(safedesk_http_requests_total{status=~"5.."}[7d])) / sum(increase(safedesk_http_requests_total[7d]))'
