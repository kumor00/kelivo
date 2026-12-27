import { CONFIG } from '../../config';
import { AccessService } from '../../core/access.service';
import { ConfigRequestError, ConfigService } from '../../core/config.service';
import type { Logger } from '../../logger/index';

function jsonError(code: string, status: number, extraHeaders?: HeadersInit): Response {
  return Response.json({ error: code }, { status, headers: extraHeaders });
}

export async function handleConfig(
  request: Request,
  env: Env,
  logger: Logger,
): Promise<Response> {
  const token = request.headers.get(CONFIG.appTokenHeader) ?? '';
  if (!(await new AccessService(env).verifyAppToken(token))) {
    logger.warn('云端配置请求应用令牌无效', {
      class: 'ApiConfig',
      method: 'handleConfig',
      data: { method: request.method, status: 401 },
    });
    return jsonError('unauthorized', 401);
  }
  const service = new ConfigService(env);
  try {
    switch (request.method) {
      case 'GET': {
        const download = await service.download();
        if (download === null) {
          logger.info('云端还没有已上传的配置', {
            class: 'ApiConfig',
            method: 'handleConfig',
            data: { method: 'GET', status: 404 },
          });
          return jsonError('not_found', 404);
        }
        logger.info('已返回云端配置', {
          class: 'ApiConfig',
          method: 'handleConfig',
          data: { method: 'GET', status: 200, size: download.meta.size },
        });
        return new Response(download.body, {
          status: 200,
          headers: {
            'content-type': download.contentType,
            'content-length': String(download.meta.size),
            'cache-control': 'no-store',
            'x-kelivo-updated-at': download.meta.updatedAt,
          },
        });
      }
      case 'PUT': {
        const meta = await service.save(request);
        logger.info('已保存云端配置', {
          class: 'ApiConfig',
          method: 'handleConfig',
          data: { method: 'PUT', status: 200, size: meta.size },
        });
        return Response.json(meta, {
          status: 200,
          headers: { 'cache-control': 'no-store' },
        });
      }
      default:
        return jsonError('method_not_allowed', 405, {
          allow: 'GET, PUT',
        });
    }
  } catch (error) {
    if (error instanceof ConfigRequestError) {
      logger.warn('云端配置请求被拒绝', {
        class: 'ApiConfig',
        method: 'handleConfig',
        data: {
          method: request.method,
          status: error.status,
          code: error.code,
        },
      });
      return jsonError(error.code, error.status);
    }
    throw error;
  }
}
