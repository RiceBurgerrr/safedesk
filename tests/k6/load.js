// SafeDesk 부하 테스트 — 목표 50 RPS (docs/requirements.md 4절)에서 SLO 확인 + 여유 용량·첫 병목 찾기
//
// 실행:  k6 run -e BASE=https://<lb> [-e PROFILE=ramp|steady|write] tests/k6/load.js
//   ramp   (기본) 10 → 50 → 100 → 150 → 200 RPS 계단 — 어디서 SLO가 깨지는지
//   steady 50 RPS 5분 — 목표 부하에서 SLO 달성 여부
//   write  신고 접수(POST)만, 레이트 리밋 아래(분당 8회) — 쓰기 경로 지연 (암호화 on/off 비교용)
//   stress 200 → 400 → 600 → 800 RPS — 한계(첫 병목) 찾기. ramp에서 200 RPS까지 병목 없음(12/04)
//
// MIX=lookup  캐시를 타지 않는 접수번호 조회만 → lb 캐시 효과를 빼고 앱·DB의 한계를 본다
//
// 요청 구성 (읽기 위주 서비스):
//   public  /api/notices·/api/slots — lb 캐시 대상
//   lookup  /api/reports/{접수번호} — 캐시 안 됨, 매번 DB 조회 (앱·DB 병목은 여기서 드러남)
// POST는 레이트 리밋(IP당 분당 10회)이 있어 부하 시나리오에서 제외 → 보안 통제를 끄지 않고 측정
import http from "k6/http";
import { check } from "k6";

const BASE = __ENV.BASE || "https://192.168.0.10";
const PROFILE = __ENV.PROFILE || "ramp";
const MIX = __ENV.MIX || "normal";   // normal: 공개 70% + 조회 30% / lookup: 조회 100%
const params = { headers: { "Content-Type": "application/json" } };

const profiles = {
  ramp: {
    executor: "ramping-arrival-rate",
    startRate: 10, timeUnit: "1s", preAllocatedVUs: 50, maxVUs: 400,
    stages: [
      { target: 50, duration: "1m" },  { target: 50, duration: "2m" },
      { target: 100, duration: "1m" }, { target: 100, duration: "2m" },
      { target: 150, duration: "1m" }, { target: 150, duration: "2m" },
      { target: 200, duration: "1m" }, { target: 200, duration: "2m" },
    ],
  },
  stress: {
    executor: "ramping-arrival-rate",
    startRate: 100, timeUnit: "1s", preAllocatedVUs: 100, maxVUs: 1000,
    stages: [
      { target: 200, duration: "30s" }, { target: 200, duration: "1m" },
      { target: 400, duration: "30s" }, { target: 400, duration: "1m" },
      { target: 600, duration: "30s" }, { target: 600, duration: "1m" },
      { target: 800, duration: "30s" }, { target: 800, duration: "1m" },
    ],
  },
  steady: { executor: "constant-arrival-rate", rate: 50, timeUnit: "1s", duration: "5m", preAllocatedVUs: 50, maxVUs: 200 },
  write:  { executor: "constant-arrival-rate", rate: 8, timeUnit: "1m", duration: "5m", preAllocatedVUs: 2, maxVUs: 5, exec: "write" },
};

export const options = {
  insecureSkipTLSVerify: true,           // 자체서명 인증서
  scenarios: { main: profiles[PROFILE] },
  thresholds: {
    "http_req_failed": ["rate<0.01"],                              // 에러율 < 1%
    "http_req_duration{kind:public}": ["p(95)<300"],               // 조회 < 300ms
    "http_req_duration{kind:lookup}": ["p(95)<300"],
    "http_req_duration": ["p(95)<500"],                            // 전체 < 500ms
  },
  summaryTrendStats: ["avg", "med", "p(90)", "p(95)", "p(99)", "max"],
};

export function setup() {
  if (PROFILE === "write") return { receipts: [] };
  // 조회용 접수번호 5개 (레이트 리밋 한도 안)
  const receipts = [];
  for (let i = 0; i < 5; i++) {
    const r = http.post(`${BASE}/api/reports`, JSON.stringify({ category: "other", body: `k6 load test seed ${i} - no real data` }), params);
    if (r.status === 201) receipts.push(r.json("receipt"));
  }
  if (receipts.length === 0) throw new Error("시드 접수 실패 — 서비스 상태 확인");
  return { receipts };
}

export default function (data) {
  const x = MIX === "lookup" ? 1 : Math.random();
  let r;
  if (x < 0.5) {
    r = http.get(`${BASE}/api/notices`, { tags: { kind: "public", name: "notices" } });
  } else if (x < 0.7) {
    r = http.get(`${BASE}/api/slots`, { tags: { kind: "public", name: "slots" } });
  } else {
    const rc = data.receipts[Math.floor(Math.random() * data.receipts.length)];
    r = http.get(`${BASE}/api/reports/${rc}`, { tags: { kind: "lookup", name: "report_status" } });
  }
  check(r, { "status 200": (res) => res.status === 200 });
}

export function write() {
  const r = http.post(`${BASE}/api/reports`,
    JSON.stringify({ category: "other", body: "k6 write-path latency test - no real personal data" }),
    Object.assign({ tags: { kind: "write", name: "report_create" } }, params));
  check(r, { "status 201": (res) => res.status === 201 });
}
