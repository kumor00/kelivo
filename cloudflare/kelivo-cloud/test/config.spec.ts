import { beforeEach, describe, expect, it } from 'vitest';
import { env, SELF } from 'cloudflare:test';
import { CONFIG } from '../src/config';

const TEST_TOKEN = 'local-development-token-placeholder';
const ENDPOINT = `https://example.com${CONFIG.configPath}`;

function authHeaders(token = TEST_TOKEN): Headers {
  return new Headers({ [CONFIG.authHeader]: token });
}

beforeEach(async () => {
  await env.KELIVO_CONFIG_BUCKET.delete(CONFIG.configObjectKey);
});

describe('云端配置接口', () => {
  it('缺少或错误的令牌返回 401', async () => {
    const missing = await SELF.fetch(ENDPOINT);
    expect(missing.status).toBe(401);
    const wrong = await SELF.fetch(ENDPOINT, {
      headers: authHeaders('wrong-token'),
    });
    expect(wrong.status).toBe(401);
  });

  it('上传后可以按原样下载配置', async () => {
    const payload = new Uint8Array([0x50, 0x4b, 3, 4, 10, 20, 30]);
    const put = await SELF.fetch(ENDPOINT, {
      method: 'PUT',
      headers: {
        ...Object.fromEntries(authHeaders()),
        'content-type': 'application/octet-stream',
        'content-length': String(payload.byteLength),
      },
      body: payload,
    });
    expect(put.status).toBe(200);
    const meta = (await put.json()) as { size: number; updatedAt: string };
    expect(meta.size).toBe(payload.byteLength);
    expect(Number.isNaN(Date.parse(meta.updatedAt))).toBe(false);

    const get = await SELF.fetch(ENDPOINT, { headers: authHeaders() });
    expect(get.status).toBe(200);
    expect(get.headers.get('content-type')).toBe('application/octet-stream');
    expect(get.headers.get('cache-control')).toBe('no-store');
    expect(get.headers.get('x-kelivo-updated-at')).toBe(meta.updatedAt);
    expect(new Uint8Array(await get.arrayBuffer())).toEqual(payload);
  });

  it('尚未上传时下载返回 404', async () => {
    const response = await SELF.fetch(ENDPOINT, { headers: authHeaders() });
    expect(response.status).toBe(404);
    expect(await response.json()).toEqual({ error: 'not_found' });
  });

  it('超过大小上限的配置返回 413', async () => {
    const response = await SELF.fetch(ENDPOINT, {
      method: 'PUT',
      headers: {
        ...Object.fromEntries(authHeaders()),
        'content-length': String(CONFIG.maxConfigBytes + 1),
      },
      body: 'x',
    });
    expect(response.status).toBe(413);
    expect(await response.json()).toEqual({ error: 'config_too_large' });
  });

  it('不支持的请求方法返回 405', async () => {
    const response = await SELF.fetch(ENDPOINT, {
      method: 'POST',
      headers: authHeaders(),
    });
    expect(response.status).toBe(405);
    expect(response.headers.get('allow')).toBe('GET, PUT');
  });
});
