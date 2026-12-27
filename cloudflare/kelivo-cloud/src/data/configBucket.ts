import { CONFIG } from '../config';

export class ConfigBucket {
  constructor(private readonly bucket: R2Bucket) {}

  getLatest(): Promise<R2ObjectBody | null> {
    return this.bucket.get(CONFIG.configObjectKey);
  }

  putLatest(body: ReadableStream, contentType: string): Promise<R2Object> {
    return this.bucket.put(CONFIG.configObjectKey, body, {
      httpMetadata: {
        contentType,
        cacheControl: 'no-store',
      },
    });
  }
}
