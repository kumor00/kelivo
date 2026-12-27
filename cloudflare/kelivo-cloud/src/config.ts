export const CONFIG = {
  projectName: 'kelivo-cloud',
  configPath: '/kelivo/api/v1/config',
  configObjectKey: 'config/latest',
  defaultConfigContentType: 'application/octet-stream',
  maxConfigBytes: 90 * 1024 * 1024,
} as const;
