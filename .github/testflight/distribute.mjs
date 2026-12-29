// Only successful main builds go to this invite-only group. No tester data is
// written to GitHub. Apple retains control of approval and device installation.
import { createPrivateKey, sign } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { setTimeout as sleep } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';

export const APP = '6817612398';
export const GROUP = '9f3f0b23-2214-4be4-9dc2-fd417789b6e7';
export const VERSION = '1.1.14';
const FIRST = '14.1'; // Direct invite already submitted by the account holder.
const API = 'https://api.appstoreconnect.apple.com';
const NOTES = 'Try the Wednesday home glute workout in Today, follow the timer or open the exercise videos, then check saved sets and weights in Progress. Try the Zone 2 and All Zones views during cardio.';
const pending = new Set(['WAITING_FOR_BETA_REVIEW', 'IN_BETA_REVIEW']);
const approved = new Set(['BETA_APPROVED', 'READY_FOR_BETA_TESTING', 'IN_BETA_TESTING']);
const log = message => { if (!process.env.NODE_TEST_CONTEXT) console.log('[Beta] ' + message); };

function client() {
  const { ASC_ISSUER_ID: iss, ASC_KEY_ID: kid, ASC_KEY_P8: pem } = process.env;
  if (!pem || !iss || !kid) throw new Error('App Store Connect credentials are missing');
  const body = pem.replace(/-----(BEGIN|END) PRIVATE KEY-----/g, '').replace(/[^A-Za-z0-9+/=]/g, '');
  const key = createPrivateKey({ key: Buffer.from(body, 'base64'), type: 'pkcs8', format: 'der' });
  const encode = obj => Buffer.from(JSON.stringify(obj)).toString('base64url');
  return async (path, method = 'GET', data) => {
    const url = new URL(path, API);
    if (url.origin !== API || !url.pathname.startsWith('/v1/')) throw new Error('Unexpected API path');
    const iat = Math.floor(Date.now()/1000) - 10;
    const input = encode({ alg: 'ES256', kid, typ: 'JWT' }) + '.' +
      encode({ iss, iat, exp: iat + 600, aud: 'appstoreconnect-v1' });
    const signature = sign('sha256', Buffer.from(input), { key, dsaEncoding: 'ieee-p1363' });
    const res = await fetch(url, {
      method, redirect: 'error', signal: AbortSignal.timeout(30000),
      headers: { Authorization: 'Bearer ' + input + '.' + signature.toString('base64url'),
        'Content-Type': 'application/json' },
      body: data ? JSON.stringify({data}) : undefined
    });
    if (res.status === 204) return {};
    const result = await res.json();
    if (!res.ok) {
      // Never log headers, API payloads, review contacts or tester addresses.
      const label = (result.errors || []).map(e => [e.code, e.source?.parameter, e.source?.pointer].filter(Boolean).join(' ')).join(', ');
      throw new Error(method + ' ' + url.pathname + ' HTTP ' + res.status + ' ' + label);
    }
    return result;
  };
}

export async function listBuilds(api) {
  let path = '/v1/builds?' + new URLSearchParams({
    'filter[app]': APP, 'filter[expired]': 'false', limit: '100',
    include: 'preReleaseVersion,buildBetaDetail,betaGroups,betaAppReviewSubmission',
    sort: 'uploadedDate'
  });
  const builds = [];
  while (path) {
    const page = await api(path);
    for (const item of page.data) {
      const related = name => {
        const rel = item.relationships?.[name]?.data;
        return rel && page.included?.find(x => x.type === rel.type && x.id === rel.id);
      };
      const version = related('preReleaseVersion')?.attributes;
      if (version?.platform !== 'IOS' || version.version !== VERSION) continue;
      const detail = related('buildBetaDetail');
      const review = related('betaAppReviewSubmission')?.attributes;
      const attributes = item.attributes;
      builds.push({
        id: item.id, number: attributes.version, processing: attributes.processingState,
        internal: attributes.buildAudienceType === 'INTERNAL_ONLY', detailId: detail?.id,
        state: detail?.attributes.externalBuildState, notify: detail?.attributes.autoNotifyEnabled,
        assigned: item.relationships?.betaGroups?.data?.some(g => g.id === GROUP) ?? false,
        review: review?.betaReviewState, submitted: Date.parse(review?.submittedDate)
      });
    }
    path = page.links?.next;
  }
  return builds;
}

async function addNotes(api, id) {
  const path = '/v1/betaBuildLocalizations';
  const {data} = await api('/v1/builds/' + id + '/betaBuildLocalizations');
  const english = data.find(x => x.attributes.locale.toLowerCase() === 'en-us');
  if (english?.attributes.whatsNew?.trim()) return;
  if (english) {
    await api(path + '/' + english.id, 'PATCH', {
      type: 'betaBuildLocalizations', id: english.id, attributes: {whatsNew: NOTES}
    });
  } else {
    await api(path, 'POST', {
      type: 'betaBuildLocalizations', attributes: {locale: 'en-US', whatsNew: NOTES},
      relationships: {build: {data: {type: 'builds', id}}}
    });
  }
}
const inReview = b => pending.has(b.state) || ['WAITING_FOR_REVIEW', 'IN_REVIEW'].includes(b.review);
const cleared = b => approved.has(b.state) || b.review === 'APPROVED';

export async function distribute(api, uploads, builds) {
  const {data: group} = await api('/v1/betaGroups/' + GROUP + '?include=app');
  if (group.id !== GROUP || group.attributes.isInternalGroup !== false ||
      group.attributes.publicLinkEnabled || group.relationships?.app?.data?.id !== APP) {
    throw new Error('Expected the private external group for Zone Alert HR');
  }
  const busy = builds.find(inReview);
  const capped = builds.filter(b => b.submitted >= Date.now()-86400000).length >= 6;
  if (busy) log('Build ' + busy.number + ' is already in Apple review. Keeping that submission intact.');
  if (capped) log('Daily beta submission limit reached. Rechecking on schedule.');
  const defer = Boolean(busy) || capped;
  for (const b of builds) {
    if (!uploads.has(b.number) || b.internal || b.processing !== 'VALID' || !b.detailId) continue;
    if (b.review === 'REJECTED' || b.state === 'BETA_REJECTED' || b.state === 'EXPIRED') {
      log('Skipping rejected or expired build ' + b.number);
      continue;
    }
    if (inReview(b)) continue;
    const ready = cleared(b);
    // Never resubmit the original individual invitation.
    if (b.number === FIRST && !ready) continue;
    if (!ready && b.state !== 'READY_FOR_BETA_SUBMISSION') {
      log('Build ' + b.number + ' is ' + (b.state || 'processing') + '. No changes.');
      continue;
    }
    if (ready && b.assigned && b.notify) continue;
    if (!ready) await addNotes(api, b.id);
    if (!b.notify) {
      await api('/v1/buildBetaDetails/' + b.detailId, 'PATCH', {
        type: 'buildBetaDetails', id: b.detailId, attributes: {autoNotifyEnabled: true}
      });
    }
    // Prepare the new build while the previous one is waiting. Do not add the
    // group until a slot opens, since Apple may submit it automatically.
    if (!ready && defer) {
      log('Prepared ' + b.number + ' and queued it for the next available review slot.');
      break;
    }
    if (!b.assigned) {
      await api('/v1/builds/' + b.id + '/relationships/betaGroups', 'POST',
        [{type: 'betaGroups', id: GROUP}]);
      log('Assigned ' + b.number + ' to Zone Alert Beta with auto-notify enabled.');
    }
    if (ready) continue;
    // Linking a group can start the review automatically. Recheck before POST.
    const latest = await listBuilds(api);
    const active = latest.find(x => x.id === b.id);
    if (!active?.assigned || !active.notify) {
      log('Waiting for group and notification changes to propagate.');
      break;
    }
    if (latest.some(inReview) || cleared(active) || active.state !== 'READY_FOR_BETA_SUBMISSION') break;
    await api('/v1/betaAppReviewSubmissions', 'POST', {
      type: 'betaAppReviewSubmissions', relationships: {build: {data: {type: 'builds', id: b.id}}}
    });
    log('Requested external TestFlight review for ' + b.number + '.');
    break;
  }
}

async function main() {
  const api = client();
  const uploads = new Set(readFileSync(process.argv[2], 'utf8').trim().split(/\s+/));
  const run = process.env.UPLOADED_RUN;
  const target = run && run + '.' + process.env.UPLOADED_ATTEMPT;
  if (target) uploads.add(target);
  let builds = await listBuilds(api);
  // Keep macOS free. Processing or a pending earlier review is not an upload failure.
  for (let i = 0; target && i < 6; i++) {
    const item = builds.find(b => b.number === target);
    if (item && item.processing !== 'PROCESSING' && item.detailId) break;
    if (builds.some(inReview)) break;
    await sleep(20000);
    builds = await listBuilds(api);
  }
  log('Checking ' + VERSION + ' for successful uploads. Found ' + builds.length + ' current iOS build(s).');
  if (target && !builds.some(b => b.number === target && b.processing === 'VALID')) {
    log('Build ' + target + ' is not ready. Scheduled checks will continue.');
  }
  await distribute(api, uploads, builds);
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch(err => { console.error('[Beta] ' + err.message); process.exitCode = 1; });
}
