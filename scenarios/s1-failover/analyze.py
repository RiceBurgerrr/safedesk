#!/usr/bin/env python3
"""S1 failover 분석 — k6 CSV(--out csv=…)에서 초 단위로 에러·지연을 집계하고 장애 구간을 찾는다.

사용: python3 analyze.py k6-s1.csv.gz [장애주입_epoch]
출력: 초별 요청 수·에러 수·p95, 첫/마지막 에러 시각, 장애 구간 요약
"""
import csv, gzip, sys, statistics
from collections import defaultdict
from datetime import datetime, timezone, timedelta

KST = timezone(timedelta(hours=9))
path = sys.argv[1]
inject = int(sys.argv[2]) if len(sys.argv) > 2 else None
op = gzip.open if path.endswith(".gz") else open

dur = defaultdict(list)     # sec -> [ms]
fail = defaultdict(int)     # sec -> count
total = defaultdict(int)
with op(path, "rt", newline="") as f:
    for r in csv.DictReader(f):
        sec = int(float(r["timestamp"]))
        if r["metric_name"] == "http_req_duration":
            dur[sec].append(float(r["metric_value"]))
        elif r["metric_name"] == "http_req_failed":
            total[sec] += 1
            if float(r["metric_value"]) > 0:
                fail[sec] += 1

secs = sorted(total)
p95 = lambda xs: statistics.quantiles(xs, n=20)[18] if len(xs) >= 20 else max(xs)
t = lambda s: datetime.fromtimestamp(s, KST).strftime("%H:%M:%S")

print(f"구간 {t(secs[0])} ~ {t(secs[-1])} ({len(secs)}초), 총 {sum(total.values())}건, 실패 {sum(fail.values())}건 "
      f"({sum(fail.values())/sum(total.values())*100:.3f}%)")
base = [x for s in secs[:max(1, len(secs)//6)] for x in dur[s]]
print(f"정상 구간(앞 1/6) p95 = {p95(base):.1f} ms")
slow = [s for s in secs if dur[s] and p95(dur[s]) > 3 * p95(base) + 20]
errs = [s for s in secs if fail[s]]
if inject:
    print(f"장애 주입 {t(inject)}")
for name, xs in [("에러 발생 초", errs), ("지연 급증 초(p95 > 정상×3+20ms)", slow)]:
    if xs:
        rel = f" (주입 후 {xs[0]-inject:+d}s ~ {xs[-1]-inject:+d}s)" if inject else ""
        print(f"{name}: {len(xs)}초, {t(xs[0])} ~ {t(xs[-1])}{rel}")
    else:
        print(f"{name}: 없음")

print("\n초별 (주입 전후 60초 또는 전체 앞 60초)")
lo = (inject - 10) if inject else secs[0]
for s in [s for s in secs if lo <= s <= lo + 70]:
    d = dur[s]
    print(f"{t(s)}  req={total[s]:3d}  fail={fail[s]:3d}  p95={p95(d) if d else 0:8.1f} ms  max={max(d) if d else 0:8.1f} ms")
