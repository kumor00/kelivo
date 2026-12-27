import { LogLevel, shortenTraceId } from "../types";
import type { LogEntry, LogWriter } from "../types";

/**
 * 级别 -> console 方法映射：console 只有 debug/info/warn/error 4 个有级别语义的方法（log 属于
 * "无级别"的默认输出，Workers Logs 仪表盘不会给它标级别标签，所以不用）。
 * 跟踪复用 console.info，不额外加区分字段，按约定由调用方自行判断。
 */
const CONSOLE_METHOD: Record<Exclude<LogLevel, LogLevel.OFF>, "debug" | "info" | "warn" | "error"> = {
  [LogLevel.DEBUG]: "debug",
  [LogLevel.TRACE]: "info",
  [LogLevel.INFO]: "info",
  [LogLevel.WARN]: "warn",
  [LogLevel.ERROR]: "error",
};

/**
 * 默认输出器：按 CF Workers Logs 最佳实践传结构化对象而非字符串，字段会被自动索引。
 * message 里手动拼一份可读文本（含追踪 Id 和 项目.类.方法），同时把这些值再作为独立字段带一份，方便结构化筛选。
 * message 里的追踪 Id 只截取前 8 位方便肉眼扫读；traceId 结构化字段本身仍是完整值，供精确筛选用。
 */
export class ConsoleLogWriter implements LogWriter {
  write(entry: LogEntry): void {
    const scope = [entry.project, entry.class, entry.method].filter(Boolean).join(".");
    const method = CONSOLE_METHOD[entry.level as Exclude<LogLevel, LogLevel.OFF>];

    console[method]({
      message: `[${shortenTraceId(entry.traceId)}] [${scope}] ${entry.message}`,
      data: entry.data,
      logId: entry.logId,
      traceId: entry.traceId,
      project: entry.project,
      class: entry.class,
      method: entry.method,
    });
  }
}
