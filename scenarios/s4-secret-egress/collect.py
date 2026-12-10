# mon에서 실행 (run.sh가 ssh로 전달): Loki·Alertmanager 조회 → 사람이 읽을 요약
# 사용: python3 - <tag> <t0_epoch> <tq_epoch>
import sys, json, re, datetime, urllib.request, urllib.parse
tag, t0, tq = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
S4 = ("SecretInLogs", "EgressBlocked", "LateralBlocked")

def fetch(q):
    p = urllib.parse.urlencode({"query": q, "start": (t0 - 60) * 10**9, "end": tq * 10**9, "limit": 5000})
    return json.load(urllib.request.urlopen("http://127.0.0.1:3100/loki/api/v1/query_range?" + p))["data"]["result"]

def lq(q):
    p = urllib.parse.urlencode({"query": q, "start": (t0 - 60) * 10**9, "end": tq * 10**9, "limit": 200})
    r = json.load(urllib.request.urlopen("http://127.0.0.1:3100/loki/api/v1/query_range?" + p))["data"]["result"]
    rows = sorted((int(v[0]), s["stream"].get("host"), s["stream"].get("job"), v[1]) for s in r for v in s["values"])
    for ts, h, j, line in rows:
        if "UFW BLOCK" in line:  # ufw 줄은 방향·출발·목적지·포트만
            f = dict(re.findall(r"(IN|OUT|SRC|DST|PROTO|DPT)=(\S*)", line))
            line = f"UFW BLOCK {'OUT' if not f.get('IN') else 'IN '} {f.get('SRC')} -> {f.get('DST')}:{f.get('DPT')} {f.get('PROTO')}"
        print(f"  +{ts // 10**9 - t0:>4}s {h:<7} {j:<12} {line[:220]}")
    if not rows: print("  (없음)")

print(f"== [{tag}] {datetime.datetime.fromtimestamp(t0):%F %H:%M:%S} 주입")
print("-- 1. Loki에 저장된 시크릿 로그 (원값 또는 마스킹 흔적)"); lq('{job=~".+"} |~ "SAFEDESK_DUMMY_|[=:] ?\\\\*\\\\*\\\\*\\\\*"')
print("-- 2. ufw 차단 로그 — 443 제외 (사고 관련)"); lq('{job="ufw"} |= "UFW BLOCK" !~ "DPT=443 "')
print("-- 2b. 443 차단 (구축 후 잠금된 포트 — 평소 잡음 포함) 호스트별 건수·목적지")
cnt = {}
for st in fetch('{job="ufw"} |= "UFW BLOCK" |~ "DPT=443 "'):
    for v in st["values"]:
        d = re.search(r"DST=(\S+)", v[1]).group(1); h = st["stream"].get("host")
        before = int(v[0]) // 10**9 < t0
        c = cnt.setdefault(h, [0, 0, set()]); c[0 if before else 1] += 1; c[2].add(d.rsplit(".", 2)[0] + ".x.x" if d.startswith("142.") else d)
for h, (b, a, ds) in sorted(cnt.items()):
    print(f"  {h:<7} 주입 전 {b:>4}건 / 주입 후 {a:>4}건  목적지 {sorted(ds)}")
if not cnt: print("  (없음)")
print("-- 3. Alertmanager 알림 (S4 관련)")
al = [a for a in json.load(urllib.request.urlopen("http://127.0.0.1:9093/api/v2/alerts")) if a["labels"]["alertname"] in S4]
for a in al:
    st = datetime.datetime.fromisoformat(a["startsAt"].replace("Z", "+00:00")).timestamp()
    print(f"  {a['labels']['alertname']:<15} host={a['labels'].get('host','')} 시작 +{st - t0:.0f}s")
if not al: print("  (없음)")
