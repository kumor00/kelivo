export const CONFIG = {
  projectName: 'kelivo-cloud',
  authPath: '/kelivo/api/v1/auth',
  configPath: '/kelivo/api/v1/config',
  configObjectKey: 'config/latest',
  appTokenHeader: 'x-kelivo-token',
  appTokenLength: 32,
  defaultConfigContentType: 'application/octet-stream',
  maxConfigBytes: 90 * 1024 * 1024,
} as const;

export function readAppToken(env: Env): string {
  const token = env.KELIVO_APP_TOKEN;
  if (typeof token !== 'string' || token.length !== CONFIG.appTokenLength) {
    throw new Error('KELIVO_APP_TOKEN 未配置或长度不为 32');
  }
  return token;
}
