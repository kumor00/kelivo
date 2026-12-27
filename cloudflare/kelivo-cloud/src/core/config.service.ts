import { CONFIG, readServiceToken } from '../config';
import { ConfigBucket } from '../data/configBucket';
import type { ConfigDownload, ConfigMetadata } from '../types';

const encoder = new TextEncoder();

export class ConfigRequestError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
  ) {
    super(code);
    this.name = 'ConfigRequestError';
  }
}

function parseContentLength(value: string | null): number {
  if (value === null || !/^\d+$/.test(value)) {
    throw new ConfigRequestError(411, 'content_length_required');
  }
  const length = Number(value);
  if (!Number.isSafeInteger(length) || length <= 0) {
    throw new ConfigRequestError(400, 'invalid_content_length');
  }
  if (length > CONFIG.maxConfigBytes) {
    throw new ConfigRequestError(413, 'config_too_large');
  }
  return length;
}

function normalizeContentType(value: string | null): string {
  const contentType = value?.trim();
  if (!contentType || !/^[\w.+-]+\/[\w.+-]+(?:\s*;.*)?$/.test(contentType)) {
    return CONFIG.defaultConfigContentType;
  }
  return contentType;
}

export class ConfigService {
  constructor(private readonly env: Env) {}

  async isAuthorized(provided: string): Promise<boolean> {
    const expected = readServiceToken(this.env);
    const [providedHash, expectedHash] = await Promise.all([
      crypto.subtle.digest('SHA-256', encoder.encode(provided)),
      crypto.subtle.digest('SHA-256', encoder.encode(expected)),
    ]);
    return crypto.subtle.timingSafeEqual(providedHash, expectedHash);
  }

  private get bucket(): ConfigBucket {
    return new ConfigBucket(this.env.KELIVO_CONFIG_BUCKET);
  }

  async download(): Promise<ConfigDownload | null> {
    const object = await this.bucket.getLatest();
    if (object === null) return null;
    return {
      body: object.body,
      contentType:
        object.httpMetadata?.contentType ?? CONFIG.defaultConfigContentType,
      meta: {
        size: object.size,
        updatedAt: object.uploaded.toISOString(),
      },
    };
  }

  async save(request: Request): Promise<ConfigMetadata> {
    const contentLength = parseContentLength(
      request.headers.get('content-length'),
    );
    if (request.body === null) {
      throw new ConfigRequestError(400, 'config_body_required');
    }
    const contentType = normalizeContentType(
      request.headers.get('content-type'),
    );
    const saved = await this.bucket.putLatest(request.body, contentType);
    if (saved.size !== contentLength) {
      throw new ConfigRequestError(400, 'config_size_mismatch');
    }
    return {
      size: saved.size,
      updatedAt: saved.uploaded.toISOString(),
    };
  }
}
