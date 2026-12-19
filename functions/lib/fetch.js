// Fetches a page or image from a link someone pasted, safely: only public
// http(s) addresses, a time limit, a size limit, and a check on every
// redirect so a link can't be used to reach Google's internal addresses.

import { lookup } from 'node:dns/promises';
import { isIP } from 'node:net';

export class ImportError extends Error {
  /** @param {'bad-url'|'blocked'|'not-found'|'refused'|'rate-limited'|'too-big'|'timeout'|'fetch-failed'|'no-recipe'} code */
  constructor(code, message, { retryAfter } = {}) {
    super(message);
    this.code = code;
    /** Seconds the site asked us to wait (429 responses). */
    this.retryAfter = retryAfter;
  }
}

const USER_AGENT =
  'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) ' +
  'Chrome/131.0 Mobile Safari/537.36 CaitlynsCookbook/2.0';

/** True for loopback, private, link-local, carrier-grade NAT and similar. */
export function isPrivateAddress(ip) {
  if (isIP(ip) === 4) {
    const [a, b] = ip.split('.').map(Number);
    return (
      a === 0 || a === 10 || a === 127 ||
      (a === 100 && b >= 64 && b <= 127) ||
      (a === 169 && b === 254) ||
      (a === 172 && b >= 16 && b <= 31) ||
      (a === 192 && b === 168) ||
      (a === 192 && b === 0) ||
      (a === 198 && (b === 18 || b === 19)) ||
      a >= 224
    );
  }
  const v6 = ip.toLowerCase();
  if (v6 === '::' || v6 === '::1') return true;
  const mapped = v6.match(/^::ffff:(\d+\.\d+\.\d+\.\d+)$/);
  if (mapped) return isPrivateAddress(mapped[1]);
  return /^(fc|fd|fe8|fe9|fea|feb|ff)/.test(v6);
}

/** Checks a URL is http(s) and resolves only to public addresses. */
export async function checkUrl(raw) {
  let url;
  try {
    url = new URL(String(raw).trim());
  } catch {
    throw new ImportError('bad-url', "That doesn't look like a web address.");
  }
  if (url.protocol !== 'http:' && url.protocol !== 'https:') {
    throw new ImportError('bad-url', 'Only web links (http or https) can be imported.');
  }
  if (url.username || url.password) {
    throw new ImportError('bad-url', 'Links with a user name or password are not supported.');
  }
  const host = url.hostname.replace(/^\[|\]$/g, '');
  let addresses;
  try {
    addresses = isIP(host) ? [{ address: host }] : await lookup(host, { all: true });
  } catch {
    throw new ImportError('not-found', "Couldn't find that website.");
  }
  if (!addresses.length || addresses.some((a) => isPrivateAddress(a.address))) {
    throw new ImportError('blocked', "That address can't be imported.");
  }
  return url;
}

async function readLimited(res, maxBytes) {
  const declared = Number(res.headers.get('content-length') ?? 0);
  if (declared > maxBytes) throw new ImportError('too-big', 'That page is too large to import.');
  const reader = res.body.getReader();
  const chunks = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.length;
    if (total > maxBytes) {
      await reader.cancel();
      throw new ImportError('too-big', 'That page is too large to import.');
    }
    chunks.push(value);
  }
  return Buffer.concat(chunks);
}

/**
 * GETs [raw] and returns its body. Redirects are followed by hand (at most
 * 5), each one checked like the first address.
 * @returns {Promise<{url: string, contentType: string, body: Buffer}>}
 */
export async function safeFetch(raw, { maxBytes = 5_000_000, timeoutMs = 12_000, accept = 'text/html' } = {}) {
  let url = await checkUrl(raw);
  const signal = AbortSignal.timeout(timeoutMs);
  for (let hop = 0; hop <= 5; hop++) {
    let res;
    try {
      res = await fetch(url, {
        redirect: 'manual',
        signal,
        headers: {
          'user-agent': USER_AGENT,
          accept: `${accept},*/*;q=0.8`,
          'accept-language': 'en-US,en;q=0.9',
        },
      });
    } catch (e) {
      if (e?.name === 'TimeoutError' || e?.name === 'AbortError') {
        throw new ImportError('timeout', 'That website took too long to answer.');
      }
      throw new ImportError('fetch-failed', "Couldn't open that page.");
    }
    if (res.status >= 300 && res.status < 400 && res.headers.get('location')) {
      url = await checkUrl(new URL(res.headers.get('location'), url).toString());
      continue;
    }
    if (res.status === 429) {
      const after = Number(res.headers.get('retry-after'));
      throw new ImportError(
        'rate-limited',
        'That website is busy. Try again in a minute.',
        { retryAfter: Number.isFinite(after) && after > 0 ? after : undefined },
      );
    }
    if (res.status === 401 || res.status === 403) {
      throw new ImportError(
        'refused',
        "That website doesn't allow apps to read its pages. Open it in your browser and copy the ingredients and steps in.",
      );
    }
    if (!res.ok) {
      throw new ImportError(
        res.status === 404 ? 'not-found' : 'fetch-failed',
        res.status === 404
          ? "That page doesn't exist any more."
          : `The website refused the request (error ${res.status}).`,
      );
    }
    const body = await readLimited(res, maxBytes);
    return { url: url.toString(), contentType: res.headers.get('content-type') ?? '', body };
  }
  throw new ImportError('fetch-failed', 'That link redirects too many times.');
}
