import { readAppToken } from '../config';

const encoder = new TextEncoder();

export class AccessService {
  constructor(private readonly env: Env) {}

  async verifyAppToken(provided: string): Promise<boolean> {
    const expected = readAppToken(this.env);
    const [providedHash, expectedHash] = await Promise.all([
      crypto.subtle.digest('SHA-256', encoder.encode(provided)),
      crypto.subtle.digest('SHA-256', encoder.encode(expected)),
    ]);
    return crypto.subtle.timingSafeEqual(providedHash, expectedHash);
  }
}
