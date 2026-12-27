import { CONFIG } from '../../config';
import { AccessService } from '../../core/access.service';
import type { Logger } from '../../logger/index';

export async function handleAuth(
  request: Request,
  env: Env,
  logger: Logger,
): Promise<Response> {
  if (request.method !== 'POST') {
    return Response.json(
      { error: 'method_not_allowed' },
      { status: 405, headers: { allow: 'POST' } },
    );
  }
  const token = request.headers.get(CONFIG.appTokenHeader) ?? '';
  const valid = await new AccessService(env).verifyAppToken(token);
  if (!valid) {
    logger.warn('应用访问令牌校验失败', {
      class: 'ApiAuth',
      method: 'handleAuth',
      data: { status: 401 },
    });
    return Response.json({ error: 'unauthorized' }, { status: 401 });
  }
  logger.info('应用访问令牌校验通过', {
    class: 'ApiAuth',
    method: 'handleAuth',
    data: { status: 200 },
  });
  return Response.json({ ok: true }, { headers: { 'cache-control': 'no-store' } });
}
