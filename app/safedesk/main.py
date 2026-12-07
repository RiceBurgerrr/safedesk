"""SafeDesk — 학내 익명 상담·신고 접수 API.

보안 설계 (docs/requirements.md 데이터 분류):
  민감   신고 본문      → 암호화 저장, 캐시 금지(no-store), 로그 금지
  준민감 접속 IP        → 솔트 해시만 저장
  내부   관리자 접근    → 접근 로그(admin_access 이벤트) 1년 보관
  공개   공지·예약 시간 → lb 캐시 허용(Cache-Control: public)
"""
import logging
import time
from contextlib import asynccontextmanager
from datetime import datetime, timezone

import redis
from fastapi import Depends, FastAPI, Header, HTTPException, Request, Response
from fastapi.responses import JSONResponse, PlainTextResponse
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest
from psycopg_pool import ConnectionPool
from pydantic import BaseModel, Field

from . import logging_json
from .config import Settings
from .security import Cipher, ip_hash, new_receipt

S = Settings()
LOG = logging_json.setup(S.log_path)
CIPHER = Cipher(S.enc_key, S.encryption_enabled)
# check: 커넥션을 꺼낼 때마다 살아있는지 확인(왕복 1회, 내부망 1 ms 미만)
# 12/07 백업 복구 훈련 중 발견 — 오래 쉰 뒤 첫 요청이 끊긴 커넥션을 받아 POST 500 (노드마다 1회, ai-log #13)
POOL = ConnectionPool(S.database_url, min_size=1, max_size=10, open=False,
                      check=ConnectionPool.check_connection)
R = redis.Redis.from_url(S.redis_url, socket_timeout=1, socket_connect_timeout=1)

REQS = Counter("safedesk_http_requests_total", "HTTP 요청 수", ["method", "route", "status"])
LAT = Histogram("safedesk_http_request_seconds", "HTTP 지연", ["method", "route"],
                # 12/04 부하 테스트에서 실제 지연이 10ms 안팎 → 첫 구간(10ms)에 몰려 p95가 9.5ms로 고정돼 보였음
                # → 10ms 미만을 세분화 (ai-log #11)
                buckets=(0.001, 0.0025, 0.005, 0.0075, 0.01, 0.015, 0.025, 0.05, 0.1, 0.2, 0.3, 0.5, 1, 2, 5))
REPORTS = Counter("safedesk_reports_total", "신고 접수 수")
RATE_LIMITED = Counter("safedesk_rate_limited_total", "레이트 리밋 차단 수")

SCHEMA = """
CREATE TABLE IF NOT EXISTS reports (
    id          BIGSERIAL PRIMARY KEY,
    receipt     TEXT UNIQUE NOT NULL,
    category    TEXT NOT NULL,
    body_enc    BYTEA NOT NULL,
    ip_hash     TEXT NOT NULL,
    status      TEXT NOT NULL DEFAULT 'received',
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS slots (
    id          SERIAL PRIMARY KEY,
    starts_at   TIMESTAMPTZ NOT NULL,
    capacity    INT NOT NULL,
    booked      INT NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS notices (
    id          SERIAL PRIMARY KEY,
    title       TEXT NOT NULL,
    body        TEXT NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
"""


@asynccontextmanager
async def lifespan(app: FastAPI):
    POOL.open(wait=True, timeout=30)
    with POOL.connection() as c:
        c.execute(SCHEMA)
        # 여러 web 노드가 동시에 시작해도 시드는 한 번만 (advisory lock)
        c.execute("SELECT pg_advisory_xact_lock(42)")
        if c.execute("SELECT count(*) FROM notices").fetchone()[0] == 0:
            c.execute("INSERT INTO notices(title, body) VALUES (%s, %s)",
                      ("SafeDesk 운영 안내", "익명 상담·신고는 접수번호로만 조회할 수 있습니다. (테스트 데이터)"))
            c.execute("""INSERT INTO slots(starts_at, capacity)
                         SELECT date_trunc('hour', now()) + make_interval(hours => g), 3
                         FROM generate_series(24, 24*7, 2) g""")
    logging_json.event(LOG, "startup", node=S.node, encryption=S.encryption_enabled)
    yield
    POOL.close()


app = FastAPI(title="SafeDesk", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)


# ---------------------------------------------------------------------------
# 공통: 클라이언트 IP 해시, 요청 로그·메트릭
# ---------------------------------------------------------------------------
def client_hash(request: Request) -> str:
    peer = request.client.host if request.client else "0.0.0.0"
    ip = request.headers.get("x-real-ip", peer) if peer == S.trusted_proxy else peer
    return ip_hash(ip, S.ip_salt)


@app.middleware("http")
async def observe(request: Request, call_next):
    t0 = time.perf_counter()
    route = request.url.path
    status = 500
    try:
        resp = await call_next(request)
        status = resp.status_code
        r = request.scope.get("route")
        route = getattr(r, "path", route)  # /api/reports/{receipt} 처럼 템플릿으로 (카디널리티·접수번호 노출 방지)
        resp.headers["X-SafeDesk-Node"] = S.node
        return resp
    finally:
        dt = time.perf_counter() - t0
        if route != "/metrics":
            REQS.labels(request.method, route, str(status)).inc()
            LAT.labels(request.method, route).observe(dt)
            logging_json.event(LOG, "http", method=request.method, route=route, status=status,
                               ms=round(dt * 1000, 1), ip_hash=client_hash(request), node=S.node)


def rate_limit(request: Request) -> str:
    """쓰기 요청 레이트 리밋 (ip_hash 기준, 분당 N회). Redis 장애 시 차단하지 않고 통과(가용성 우선, 로그 남김)."""
    h = client_hash(request)
    key = f"rl:{h}:{int(time.time() // 60)}"
    try:
        n = R.incr(key)
        if n == 1:
            R.expire(key, 70)
    except redis.RedisError:
        logging_json.event(LOG, "rate_limit_unavailable", logging.WARNING, node=S.node)
        return h
    if n > S.rate_limit_per_min:
        RATE_LIMITED.inc()
        logging_json.event(LOG, "rate_limited", logging.WARNING, ip_hash=h)
        raise HTTPException(429, "요청이 너무 많습니다. 잠시 후 다시 시도하세요.")
    return h


def no_store(resp: Response) -> None:
    resp.headers["Cache-Control"] = "no-store"


# ---------------------------------------------------------------------------
# 상태·메트릭
# ---------------------------------------------------------------------------
@app.get("/healthz")
def healthz():
    """lb·Prometheus 헬스체크: DB·Redis 연결까지 확인."""
    checks = {}
    try:
        with POOL.connection(timeout=2) as c:
            c.execute("SELECT 1")
        checks["db"] = "ok"
    except Exception:
        checks["db"] = "fail"
    try:
        R.ping()
        checks["redis"] = "ok"
    except redis.RedisError:
        checks["redis"] = "fail"
    ok = checks["db"] == "ok"  # Redis 장애는 세션·레이트리밋 저하일 뿐 서비스는 유지
    return JSONResponse({"status": "ok" if ok else "degraded", "node": S.node, **checks},
                        status_code=200 if ok else 503)


@app.get("/metrics")
def metrics():
    return PlainTextResponse(generate_latest(), media_type=CONTENT_TYPE_LATEST)


# ---------------------------------------------------------------------------
# 공개 정보 (캐시 허용)
# ---------------------------------------------------------------------------
@app.get("/api/notices")
def notices(response: Response):
    with POOL.connection() as c:
        rows = c.execute("SELECT id, title, body, created_at FROM notices ORDER BY id DESC LIMIT 20").fetchall()
    response.headers["Cache-Control"] = "public, max-age=30"
    return [{"id": r[0], "title": r[1], "body": r[2], "created_at": r[3].isoformat()} for r in rows]


@app.get("/api/slots")
def slots(response: Response):
    with POOL.connection() as c:
        rows = c.execute("""SELECT id, starts_at, capacity - booked FROM slots
                            WHERE starts_at > now() ORDER BY starts_at LIMIT 50""").fetchall()
    response.headers["Cache-Control"] = "public, max-age=5"
    return [{"id": r[0], "starts_at": r[1].isoformat(), "remaining": r[2]} for r in rows]


# ---------------------------------------------------------------------------
# 민감: 신고 접수·조회 (캐시 금지)
# ---------------------------------------------------------------------------
class ReportIn(BaseModel):
    category: str = Field(pattern=r"^(harassment|discrimination|safety|counseling|other)$")
    body: str = Field(min_length=10, max_length=5000)


@app.post("/api/reports", status_code=201)
def create_report(data: ReportIn, response: Response, h: str = Depends(rate_limit)):
    no_store(response)
    receipt = new_receipt()
    blob = CIPHER.encrypt(data.body)
    with POOL.connection() as c:
        c.execute("INSERT INTO reports(receipt, category, body_enc, ip_hash) VALUES (%s, %s, %s, %s)",
                  (receipt, data.category, blob, h))
    REPORTS.inc()
    logging_json.event(LOG, "report_created", category=data.category, ip_hash=h, node=S.node)  # 본문·접수번호 미기록
    return {"receipt": receipt, "status": "received"}


@app.get("/api/reports/{receipt}")
def report_status(receipt: str, response: Response):
    no_store(response)
    with POOL.connection() as c:
        row = c.execute("SELECT status, created_at FROM reports WHERE receipt = %s", (receipt,)).fetchone()
    if not row:
        raise HTTPException(404, "접수번호를 찾을 수 없습니다.")
    return {"status": row[0], "created_at": row[1].isoformat()}


class BookingIn(BaseModel):
    slot_id: int


@app.post("/api/bookings", status_code=201)
def book(data: BookingIn, response: Response, h: str = Depends(rate_limit)):
    no_store(response)
    with POOL.connection() as c:
        row = c.execute("""UPDATE slots SET booked = booked + 1
                           WHERE id = %s AND booked < capacity AND starts_at > now()
                           RETURNING starts_at""", (data.slot_id,)).fetchone()
    if not row:
        raise HTTPException(409, "마감되었거나 없는 시간입니다.")
    logging_json.event(LOG, "booking_created", slot_id=data.slot_id, ip_hash=h)
    return {"slot_id": data.slot_id, "starts_at": row[0].isoformat(), "receipt": new_receipt()}


# ---------------------------------------------------------------------------
# 관리자 (토큰 인증 + 접근 로그)
# ---------------------------------------------------------------------------
def admin(request: Request, authorization: str = Header(default="")) -> str:
    import hmac as _h
    token = authorization.removeprefix("Bearer ").strip()
    ok = bool(token) and _h.compare_digest(token, S.admin_token)
    logging_json.event(LOG, "admin_access", logging.INFO if ok else logging.WARNING,
                       path=request.url.path, granted=ok, ip_hash=client_hash(request), node=S.node)
    if not ok:
        raise HTTPException(401, "인증 필요")
    return "admin"


@app.get("/admin/reports")
def admin_reports(response: Response, _: str = Depends(admin), limit: int = 20):
    no_store(response)
    with POOL.connection() as c:
        rows = c.execute("""SELECT receipt, category, body_enc, status, created_at FROM reports
                            ORDER BY id DESC LIMIT %s""", (min(limit, 100),)).fetchall()
    return [{"receipt": r[0], "category": r[1], "body": CIPHER.decrypt(r[2]), "status": r[3],
             "created_at": r[4].isoformat()} for r in rows]
