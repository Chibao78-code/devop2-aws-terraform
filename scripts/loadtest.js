// k6 load test for the drills in docs/runbook.md, "Incident drills (Task 10)".
//
// Run it from the repository root, with the DNS name of the load balancer
// (terraform output -raw alb_dns_name in envs/dev):
//
//   k6 run -e BASE_URL=http://<dns> scripts/loadtest.js
//   k6 run -e BASE_URL=http://<dns> -e PROFILE=scale scripts/loadtest.js
//   k6 run -e BASE_URL=http://<dns> -e PROFILE=deploy -e DURATION=20m scripts/loadtest.js
//
// Profiles, chosen with -e PROFILE=... (default: scale):
//
//   scale   Ramps up to RATE requests per second (a whole number, default 5,
//           which is 300 requests per minute: more than 2 instances x 60,
//           the dev scaling target), holds it for HOLD (default 12m) so the
//           group scales out, then ramps down and stops. The scale-in
//           happens after the run; watch it in the activity history of the
//           group.
//   deploy  A steady RATE requests per second (a whole number, default 2)
//           for DURATION (default 15m), long enough for an instance
//           refresh. Fails when any request fails, so the exit code of k6
//           is the result of the zero-downtime drill.
//
// k6 is not run by scripts/check.ps1. It sends real traffic to AWS, which
// adds load balancer charges.
//
// k6 documentation used (read 2026-12-22):
//   Executors ramping-arrival-rate and constant-arrival-rate:
//     https://grafana.com/docs/k6/latest/using-k6/scenarios/executors/ramping-arrival-rate/
//     https://grafana.com/docs/k6/latest/using-k6/scenarios/executors/constant-arrival-rate/
//   Thresholds: https://grafana.com/docs/k6/latest/using-k6/thresholds/
//   Environment variables (-e, __ENV):
//     https://grafana.com/docs/k6/latest/using-k6/environment-variables/
//   Checks: https://grafana.com/docs/k6/latest/using-k6/checks/

import http from 'k6/http';
import { check } from 'k6';

const PROFILE = (__ENV.PROFILE || 'scale').toLowerCase();

// The load balancer has no fixed name, so the URL always comes from -e.
if (!__ENV.BASE_URL || !/^https?:\/\/[^\s/]+\/?$/.test(__ENV.BASE_URL)) {
  throw new Error('Set BASE_URL to http://<dns name of the load balancer>, for example: k6 run -e BASE_URL=http://devop2-dev-alb-123.ap-southeast-1.elb.amazonaws.com scripts/loadtest.js');
}
const BASE_URL = __ENV.BASE_URL.replace(/\/$/, '');

// RATE is an integer option of the arrival-rate executors, so only a whole
// number above 0, written with digits only, is accepted.
function positiveInteger(name, fallback) {
  const raw = __ENV[name];
  if (raw === undefined) {
    return fallback;
  }
  if (!/^[1-9][0-9]*$/.test(raw)) {
    throw new Error(name + ' must be a whole number above 0 (requests per second), for example -e ' + name + '=5, got "' + raw + '"');
  }
  return Number(raw);
}

// Arrival-rate executors start iterations at a fixed rate, whatever the
// response time (open model). One iteration sends one request, so the rate
// in iterations per second is the request rate. No sleep() is needed.
const profiles = {
  scale: {
    executor: 'ramping-arrival-rate',
    startRate: 1,
    timeUnit: '1s',
    preAllocatedVUs: 10,
    maxVUs: 50,
    stages: [
      { target: positiveInteger('RATE', 5), duration: '1m' },
      { target: positiveInteger('RATE', 5), duration: __ENV.HOLD || '12m' },
      { target: 0, duration: '1m' },
    ],
  },
  deploy: {
    executor: 'constant-arrival-rate',
    rate: positiveInteger('RATE', 2),
    timeUnit: '1s',
    duration: __ENV.DURATION || '15m',
    preAllocatedVUs: 5,
    maxVUs: 20,
  },
};

if (!profiles[PROFILE]) {
  throw new Error('PROFILE must be scale or deploy, got ' + PROFILE);
}

const thresholds = {
  scale: {
    // A spike may slow the site down, but should not break it.
    http_req_failed: ['rate<0.01'],
  },
  deploy: {
    // Zero downtime: not one failed request during the instance refresh.
    http_req_failed: ['rate==0'],
    checks: ['rate==1'],
  },
};

export const options = {
  discardResponseBodies: false,
  scenarios: {
    [PROFILE]: profiles[PROFILE],
  },
  thresholds: thresholds[PROFILE],
};

export default function () {
  const res = http.get(BASE_URL + '/', { timeout: '10s', tags: { name: 'GET /' } });

  check(res, {
    'status is 200': (r) => r.status === 200,
    'body has a version': (r) => {
      try {
        return typeof r.json('version') === 'string';
      } catch (e) {
        return false;
      }
    },
  });
}
