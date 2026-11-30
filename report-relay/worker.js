// PassPad problem-report relay (a Cloudflare Worker, free plan).
//
// The starters (START, JOIN, UPDATE) POST a report here; the worker files it as a GitHub issue with
// a token only it knows. The token never ships inside the PassPad download, where anyone could
// pull it out. Setup: report-relay/README.md.
//
// Secrets/vars: GITHUB_TOKEN (fine-grained, Issues: read and write on the one repo), REPO
// ("ianmadez/passpad").

const MAX_BODY_BYTES = 24_000;
const MAX_TITLE = 120;
const MAX_REPORT = 20_000;
/** Per worker instance: a burst guard, not a hard limit. */
const PER_IP_PER_HOUR = 5;
const SOURCES = new Set(['starter', 'join', 'update', 'page']);

const seen = new Map();

function tooMany(ip) {
  const now = Date.now();
  const recent = (seen.get(ip) ?? []).filter((t) => now - t < 3_600_000);
  recent.push(now);
  seen.set(ip, recent);
  return recent.length > PER_IP_PER_HOUR;
}

const json = (status, data) =>
  new Response(JSON.stringify(data), { status, headers: { 'content-type': 'application/json' } });

/** Plain text only: no @mentions (they ping people) and no HTML. */
const clean = (text, max) =>
  String(text ?? '')
    .replaceAll('\u0000', '')
    .replaceAll(/@(?=\w)/g, '@​')
    .slice(0, max);

export default {
  async fetch(request, env) {
    if (request.method !== 'POST') return new Response('PassPad report relay', { status: 200 });
    const length = Number(request.headers.get('content-length') ?? 0);
    if (length > MAX_BODY_BYTES) return json(413, { error: 'too large' });
    const ip = request.headers.get('cf-connecting-ip') ?? 'unknown';
    if (tooMany(ip)) return json(429, { error: 'too many reports, try later' });

    let report;
    try {
      const text = await request.text();
      if (text.length > MAX_BODY_BYTES) return json(413, { error: 'too large' });
      report = JSON.parse(text);
    } catch {
      return json(400, { error: 'bad json' });
    }
    const source = SOURCES.has(report?.source) ? report.source : 'starter';
    const title = clean(report?.title, MAX_TITLE).trim() || `[${source}] problem report`;
    const fence = '```';
    const body = [
      `Sent automatically from the PassPad ${source} (version ${clean(report?.version, 20) || '?'}).`,
      '',
      fence,
      clean(report?.body, MAX_REPORT),
      fence,
    ].join('\n');

    const response = await fetch(`https://api.github.com/repos/${env.REPO}/issues`, {
      method: 'POST',
      headers: {
        authorization: `Bearer ${env.GITHUB_TOKEN}`,
        accept: 'application/vnd.github+json',
        'user-agent': 'passpad-report-relay',
        'x-github-api-version': '2022-11-28',
      },
      body: JSON.stringify({ title, body, labels: ['bug', 'auto-report'] }),
    });
    if (!response.ok) return json(502, { error: `github ${response.status}` });
    const issue = await response.json();
    return json(201, { url: issue.html_url });
  },
};
