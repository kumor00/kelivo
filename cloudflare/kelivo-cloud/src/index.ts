import { handleAuth } from './api/v1/auth';
import { handleConfig } from './api/v1/config';
import { CONFIG } from './config';
import { Logger, LogLevel } from './logger/index';

export default {
  async fetch(
    request: Request,
    env: Env,
    ctx: ExecutionContext,
  ): Promise<Response> {
    const logger = new Logger(ctx, {
      project: CONFIG.projectName,
      level: LogLevel.INFO,
    });
    const url = new URL(request.url);
    logger.info('收到云端请求', {
      class: 'Worker',
      method: 'fetch',
      data: {
        method: request.method,
        path: url.pathname,
      },
    });
    try {
      if (url.pathname === CONFIG.authPath) {
        return await handleAuth(request, env, logger);
      }
      if (url.pathname === CONFIG.configPath) {
        return await handleConfig(request, env, logger);
      }
      return Response.json({ error: 'not_found' }, { status: 404 });
    } catch (error) {
      logger.error('处理云端请求失败', {
        class: 'Worker',
        method: 'fetch',
        data: {
          method: request.method,
          path: url.pathname,
          message: error instanceof Error ? error.message : String(error),
        },
      });
      return Response.json({ error: 'internal_error' }, { status: 500 });
    }
  },
} satisfies ExportedHandler<Env>;
