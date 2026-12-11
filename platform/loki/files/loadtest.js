// Loki load test using only k6's built-in HTTP module (no xk6-loki extension).
// One scenario pushes generated logfmt lines to the JSON push API; the other
// runs range queries against the lines from this run. Settings come from the
// environment (platform/loki/values.yaml, loadTest).
import http from 'k6/http';
import { check } from 'k6';

const LOKI = __ENV.LOKI_URL;
const RUN = __ENV.RUN_ID || 'manual';
const DURATION = __ENV.DURATION || '5m';
const PUSH_RATE = parseInt(__ENV.PUSH_RATE || '10', 10);
const STREAMS = parseInt(__ENV.PUSH_STREAMS || '4', 10);
const LINES = parseInt(__ENV.PUSH_LINES_PER_STREAM || '50', 10);
const LINE_SIZE = parseInt(__ENV.PUSH_LINE_SIZE || '256', 10);
const QUERY_RATE = parseInt(__ENV.QUERY_RATE || '2', 10);
const QUERY_RANGE_SECONDS = 300;

export const options = {
  scenarios: {
    push: {
      executor: 'constant-arrival-rate',
      exec: 'push',
      rate: PUSH_RATE,
      timeUnit: '1s',
      duration: DURATION,
      preAllocatedVUs: Math.max(2, PUSH_RATE),
      maxVUs: Math.max(8, PUSH_RATE * 4),
    },
    // Starts after the first pushes so the queries have data to read.
    query: {
      executor: 'constant-arrival-rate',
      exec: 'query',
      rate: QUERY_RATE,
      timeUnit: '1s',
      startTime: '30s',
      duration: DURATION,
      preAllocatedVUs: Math.max(2, QUERY_RATE),
      maxVUs: Math.max(8, QUERY_RATE * 4),
    },
  },
  thresholds: {
    'http_req_failed{scenario:push}': ['rate<0.01'],
    'http_req_failed{scenario:query}': ['rate<0.01'],
    'http_req_duration{scenario:push}': ['p(95)<1000'],
    'http_req_duration{scenario:query}': ['p(95)<3000'],
  },
};

const LEVELS = ['debug', 'info', 'info', 'info', 'warn', 'error'];
const WORDS = (
  'request handled user session cache miss hit upstream timeout retry ' +
  'database query commit rollback queue publish consume token refresh ' +
  'pokemon trainer contact form submitted rendered page asset'
).split(' ');

function pick(list) {
  return list[Math.floor(Math.random() * list.length)];
}

function line(seq) {
  let text = `level=${pick(LEVELS)} seq=${seq} latency_ms=${Math.floor(Math.random() * 500)} msg="`;
  while (text.length < LINE_SIZE - 1) {
    text += `${pick(WORDS)} `;
  }
  return `${text.slice(0, LINE_SIZE - 1)}"`;
}

export function push() {
  const now = Date.now();
  const streams = [];
  for (let s = 0; s < STREAMS; s++) {
    const values = [];
    for (let j = 0; j < LINES; j++) {
      // Nanosecond timestamps: the current millisecond plus a per-line suffix.
      values.push([`${now}${String(j).padStart(6, '0')}`, line(j)]);
    }
    streams.push({ stream: { job: 'loki-loadtest', run: RUN, stream: `s${s}` }, values });
  }
  const res = http.post(`${LOKI}/loki/api/v1/push`, JSON.stringify({ streams }), {
    headers: { 'Content-Type': 'application/json' },
    tags: { name: 'push' },
  });
  check(res, { 'push accepted': (r) => r.status === 204 });
}

const SELECTOR = `{job="loki-loadtest", run="${RUN}"}`;
const QUERIES = [
  `sum by (level) (count_over_time(${SELECTOR} | logfmt [1m]))`,
  `${SELECTOR} |= "level=error"`,
  `quantile_over_time(0.95, ${SELECTOR} | logfmt | unwrap latency_ms [1m]) by (stream)`,
];

export function query() {
  const end = Date.now() / 1000;
  const params = [
    `query=${encodeURIComponent(pick(QUERIES))}`,
    `start=${end - QUERY_RANGE_SECONDS}`,
    `end=${end}`,
    'limit=100',
  ].join('&');
  const res = http.get(`${LOKI}/loki/api/v1/query_range?${params}`, {
    tags: { name: 'query_range' },
  });
  check(res, { 'query ok': (r) => r.status === 200 });
}
