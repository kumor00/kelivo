/**
 * 日志级别：数值越大越严重，OFF 关闭全部输出。
 * 数值顺序按用户约定：调试(1) < 跟踪(2) < 信息(3) < 警告(4) < 错误(5) < 关闭(6)。
 */
export enum LogLevel {
  DEBUG = 1,
  TRACE = 2,
  INFO = 3,
  WARN = 4,
  ERROR = 5,
  OFF = 6,
}

export const LOG_LEVEL_NAMES: Record<LogLevel, string> = {
  [LogLevel.DEBUG]: "debug",
  [LogLevel.TRACE]: "trace",
  [LogLevel.INFO]: "info",
  [LogLevel.WARN]: "warn",
  [LogLevel.ERROR]: "error",
  [LogLevel.OFF]: "off",
};

const LOG_LEVEL_BY_NAME: Record<string, LogLevel> = Object.fromEntries(
  Object.entries(LOG_LEVEL_NAMES).map(([level, name]) => [name, Number(level) as LogLevel]),
);

/**
 * 解析日志级别配置（例如从 env.LOG_LEVEL 读取），支持级别名或数字字符串。
 * 无法识别时回退到 fallback，避免因配置笔误导致日志模块抛异常。
 */
export function parseLogLevel(value: string | number | undefined, fallback: LogLevel = LogLevel.INFO): LogLevel {
  if (value === undefined) return fallback;
  if (typeof value === "number") {
    return value in LOG_LEVEL_NAMES ? (value as LogLevel) : fallback;
  }
  const normalized = value.trim().toLowerCase();
  if (normalized in LOG_LEVEL_BY_NAME) return LOG_LEVEL_BY_NAME[normalized];
  const asNumber = Number(normalized);
  return asNumber in LOG_LEVEL_NAMES ? (asNumber as LogLevel) : fallback;
}

/**
 * 消息可以是字符串，也可以是返回字符串的函数。
 * 传函数时才能真正懒求值——传字符串字面量的话，构造字符串的开销在调用 logger.xxx() 之前就已经发生了。
 */
export type MessageInput = string | (() => string);

const TRACE_ID_MAX_LENGTH = 128;
const TRACE_ID_DISPLAY_LENGTH = 8;

/**
 * 清洗外部传入的 traceId（例如跨 Worker 传递时来自上游请求头）：
 * 去掉换行等控制字符，避免在文本日志里伪造出多行/多字段；同时限长，避免被用来撑大日志/D1 存储占用。
 */
export function sanitizeTraceId(value: string): string {
  // eslint-disable-next-line no-control-regex
  const stripped = value.replace(/[\x00-\x1f\x7f]/g, "");
  return stripped.slice(0, TRACE_ID_MAX_LENGTH);
}

/**
 * 取 traceId 前 8 位，仅用于控制台可读文本里的展示，完整值仍然保留在结构化字段（traceId）里不受影响。
 * traceId 绝大多数情况下是 crypto.randomUUID() 生成的随机值，前 8 位十六进制已有约 32 位熵，
 * 直接截取跟算一遍哈希（如 CRC32）在展示场景下没有实质区别，没必要为此再实现一套哈希算法。
 */
export function shortenTraceId(traceId: string): string {
  return traceId.slice(0, TRACE_ID_DISPLAY_LENGTH);
}

export interface LogMeta {
  /** 类名称，未传时使用 logger.child() 绑定的类名 */
  class?: string;
  /** 方法名称 */
  method?: string;
  /** 附加数据，例如请求体、响应体；会被原样写进 console/D1 并可能长期留存，不要塞密码、token 等敏感字段 */
  data?: unknown;
}

/** 一条日志经过懒求值展开后的最终形态，是写入器唯一需要关心的数据结构 */
export interface LogEntry {
  logId: string;
  traceId: string;
  level: LogLevel;
  levelName: string;
  project: string;
  class?: string;
  method?: string;
  message: string;
  data?: unknown;
  timestamp: number;
}

/** 底层输出接口：console/D1 都实现这个接口，Logger 不关心具体写到哪 */
export interface LogWriter {
  write(entry: LogEntry): void | Promise<void>;
}

export interface LoggerOptions {
  /** 项目/模块名称，构造后不可变 */
  project: string;
  /** 日志级别阈值，默认 INFO */
  level?: LogLevel;
  /** 本次请求的追踪 ID，不传则自动生成；跨 Worker 传递时用于串联链路 */
  traceId?: string;
  /** 输出目标，默认只有 ConsoleLogWriter */
  writers?: LogWriter[];
}

/** `GlobalLogger` 的构造参数：不含 traceId，因为它不持有任何单次请求的状态 */
export interface GlobalLoggerOptions {
  /** 项目/模块名称，构造后不可变 */
  project: string;
  /** 日志级别阈值，默认 INFO */
  level?: LogLevel;
  /** 输出目标，默认只有 ConsoleLogWriter */
  writers?: LogWriter[];
}

/** `GlobalLogger` 日志方法的 meta 参数：比 `LogMeta` 多一个可选的 traceId，用于串联当前调用所在的请求链路 */
export interface GlobalLogMeta extends LogMeta {
  /** 当前调用所属的追踪 ID，不传则每次调用各自生成一个新的（不做跨调用关联） */
  traceId?: string;
}
