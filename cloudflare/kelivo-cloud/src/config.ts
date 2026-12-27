export const CONFIG = {
  projectName: 'kelivo-cloud',
  configPath: '/kelivo/api/v1/config',
  configObjectKey: 'config/latest',
  authHeader: 'x-kelivo-token',
  defaultConfigContentType: 'application/octet-stream',
  maxConfigBytes: 90 * 1024 * 1024,
  minServiceTokenLength: 16,
} as const;

export function readServiceToken(env: Env): string {
  const token = env.KELIVO_SERVICE_TOKEN;
  if (typeof token !== 'string' || token.length < CONFIG.minServiceTokenLength) {
    throw new Error('KELIVO_SERVICE_TOKEN 未配置或长度不足');
  }
  return token;
}
