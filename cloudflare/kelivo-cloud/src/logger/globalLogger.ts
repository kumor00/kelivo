import type { ExecutionContext } from "@cloudflare/workers-types";
import { LogLevel, LOG_LEVEL_NAMES, sanitizeTraceId } from "./types";
import type { GlobalLogMeta, GlobalLoggerOptions, LogEntry, LogWriter, MessageInput } from "./types";
import { ConsoleLogWriter } from "./writers/consoleLogWriter";
import { dispatchLogEntry, resolveMessage } from "./logDispatch";

/**
 * 不持有任何单次请求的状态（project/level/writers 构造后不变，traceId 按调用传入），
 * 因此可以 new 一次放进全局变量/模块级常量复用，不会有 Logger 那种 isolate 复用串号的问题。
 * 每次调用都要传入当前请求的 ctx，才能把异步写入（如 D1）正确挂到这次请求的 waitUntil 上；
 * 需要跟同一请求内其它日志共享 traceId 的话，通过 meta.traceId 传入。
 */
export class GlobalLogger {
  private readonly project: string;
  private readonly level: LogLevel;
  private readonly writers: LogWriter[];

  constructor(options: GlobalLoggerOptions) {
    this.project = options.project;
    this.level = options.level ?? LogLevel.INFO;
    this.writers = options.writers ?? [new ConsoleLogWriter()];
  }

  debug(ctx: ExecutionContext, message: MessageInput, meta?: GlobalLogMeta): void {
    this.log(ctx, LogLevel.DEBUG, message, meta);
  }

  trace(ctx: ExecutionContext, message: MessageInput, meta?: GlobalLogMeta): void {
    this.log(ctx, LogLevel.TRACE, message, meta);
  }

  info(ctx: ExecutionContext, message: MessageInput, meta?: GlobalLogMeta): void {
    this.log(ctx, LogLevel.INFO, message, meta);
  }

  warn(ctx: ExecutionContext, message: MessageInput, meta?: GlobalLogMeta): void {
    this.log(ctx, LogLevel.WARN, message, meta);
  }

  error(ctx: ExecutionContext, message: MessageInput, meta?: GlobalLogMeta): void {
    this.log(ctx, LogLevel.ERROR, message, meta);
  }

  private log(ctx: ExecutionContext, level: LogLevel, message: MessageInput, meta?: GlobalLogMeta): void {
    // 级别未达到阈值时直接返回，message 若是函数则完全不会被调用
    if (level < this.level) return;

    const entry: LogEntry = {
      logId: crypto.randomUUID(),
      // 不传 meta.traceId 时每次调用各自生成一个新的，不做跨调用关联
      traceId: sanitizeTraceId(meta?.traceId ?? crypto.randomUUID()),
      level,
      levelName: LOG_LEVEL_NAMES[level],
      project: this.project,
      class: meta?.class,
      method: meta?.method,
      message: resolveMessage(message),
      data: meta?.data,
      timestamp: Date.now(),
    };

    dispatchLogEntry(ctx, this.writers, entry);
  }
}
