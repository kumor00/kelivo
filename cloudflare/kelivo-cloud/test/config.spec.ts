import { beforeEach, describe, expect, it } from 'vitest';
import { env, SELF } from 'cloudflare:test';
import { CONFIG } from '../src/config';

const TEST_TOKEN = '0123456789abcdef0123456789abcdef';
const AUTH_ENDPOINT = `https://example.com${CONFIG.authPath}`;
const CONFIG_ENDPOINT = `https://example.com${CONFIG.configPath}`;

function tokenHeaders(
  token: string | null = TEST_TOKEN,
  extra: Record<string, string> = {},
): Record<string, string> {
  return {
    ...(token === null ? {} : { [CONFIG.appTokenHeader]: token }),
    ...extra,
  };
}

beforeEach(async () => {
  await env.KELIVO_CONFIG_BUCKET.delete(CONFIG.configObjectKey);
});

describe('应用访问令牌校验', () => {
  it('正确的 32 位令牌返回 200', async () => {
    const response = await SELF.fetch(AUTH_ENDPOINT, {
      method: 'POST',
      headers: tokenHeaders(),
    });
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ ok: true });
  });

  it('缺少或错误的令牌返回 401', async () => {
    for (const token of [null, '', 'wrong', `${TEST_TOKEN}x`]) {
      const response = await SELF.fetch(AUTH_ENDPOINT, {
        method: 'POST',
        headers: tokenHeaders(token),
      });
      expect(response.status).toBe(401);
      expect(await response.json()).toEqual({ error: 'unauthorized' });
    }
  });
});

describe('云端配置接口', () => {
  it('未通过应用令牌校验返回 401', async () => {
    for (const method of ['GET', 'PUT']) {
      const response = await SELF.fetch(CONFIG_ENDPOINT, {
        method,
        headers: tokenHeaders('wrong'),
      });
      expect(response.status).toBe(401);
    }
  });

  it('上传后可以按原样下载配置', async () => {
    const payload = new Uint8Array([0x50, 0x4b, 3, 4, 10, 20, 30]);
    const put = await SELF.fetch(CONFIG_ENDPOINT, {
      method: 'PUT',
      headers: tokenHeaders(TEST_TOKEN, {
        'content-type': 'application/octet-stream',
        'content-length': String(payload.byteLength),
      }),
      body: payload,
    });
    expect(put.status).toBe(200);
    const meta = (await put.json()) as { size: number; updatedAt: string };
    expect(meta.size).toBe(payload.byteLength);
    expect(Number.isNaN(Date.parse(meta.updatedAt))).toBe(false);

    const get = await SELF.fetch(CONFIG_ENDPOINT, {
      headers: tokenHeaders(),
    });
    expect(get.status).toBe(200);
    expect(get.headers.get('content-type')).toBe('application/octet-stream');
    expect(get.headers.get('cache-control')).toBe('no-store');
    expect(get.headers.get('x-kelivo-updated-at')).toBe(meta.updatedAt);
    expect(new Uint8Array(await get.arrayBuffer())).toEqual(payload);
  });

  it('尚未上传时下载返回 404', async () => {
    const response = await SELF.fetch(CONFIG_ENDPOINT, {
      headers: tokenHeaders(),
    });
    expect(response.status).toBe(404);
    expect(await response.json()).toEqual({ error: 'not_found' });
  });

  it('超过大小上限的配置返回 413', async () => {
    const response = await SELF.fetch(CONFIG_ENDPOINT, {
      method: 'PUT',
      headers: tokenHeaders(TEST_TOKEN, {
        'content-length': String(CONFIG.maxConfigBytes + 1),
      }),
      body: 'x',
    });
    expect(response.status).toBe(413);
    expect(await response.json()).toEqual({ error: 'config_too_large' });
  });

  it('不支持的请求方法返回 405', async () => {
    const response = await SELF.fetch(CONFIG_ENDPOINT, {
      method: 'POST',
      headers: tokenHeaders(),
    });
    expect(response.status).toBe(405);
    expect(response.headers.get('allow')).toBe('GET, PUT');
  });
});
