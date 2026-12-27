import type { ExecutionContext } from "@cloudflare/workers-types";
import { LogLevel, LOG_LEVEL_NAMES, sanitizeTraceId } from "./types";
import type { LogEntry, LogMeta, LoggerOptions, LogWriter, MessageInput } from "./types";
import { ConsoleLogWriter } from "./writers/consoleLogWriter";
import { dispatchLogEntry, resolveMessage } from "./logDispatch";

/**
 * 每个请求 new 一个实例（构造时传入 ctx），避免 isolate 跨请求复用导致并发日志串号。
 * 调用方式接近静态类：const logger = new Logger(ctx, { project: "xxx" }); logger.info(...)。
 * 需要在多个请求间共享同一个实例（比如放全局变量）时用 GlobalLogger。
 */
export class Logger {
  private readonly ctx: ExecutionContext;
  private readonly project: string;
  private readonly level: LogLevel;
  private readonly traceId: string;
  private readonly writers: LogWriter[];
  private readonly boundClass?: string;

  constructor(ctx: ExecutionContext, options: LoggerOptions, boundClass?: string) {
    this.ctx = ctx;
    this.project = options.project;
    this.level = options.level ?? LogLevel.INFO;
    // traceId 可能来自跨 Worker 传递的外部输入（如上游请求头），清洗掉控制字符并限长
    this.traceId = sanitizeTraceId(options.traceId ?? crypto.randomUUID());
    this.writers = options.writers ?? [new ConsoleLogWriter()];
    this.boundClass = boundClass;
  }

  /** 派生一个绑定了类名的子 logger，沿用同一个 traceId/level/writers */
  child(className: string): Logger {
    return new Logger(
      this.ctx,
      { project: this.project, level: this.level, traceId: this.traceId, writers: this.writers },
      className,
    );
  }

  debug(message: MessageInput, meta?: LogMeta): void {
    this.log(LogLevel.DEBUG, message, meta);
  }

  trace(message: MessageInput, meta?: LogMeta): void {
    this.log(LogLevel.TRACE, message, meta);
  }

  info(message: MessageInput, meta?: LogMeta): void {
    this.log(LogLevel.INFO, message, meta);
  }

  warn(message: MessageInput, meta?: LogMeta): void {
    this.log(LogLevel.WARN, message, meta);
  }

  error(message: MessageInput, meta?: LogMeta): void {
    this.log(LogLevel.ERROR, message, meta);
  }

  private log(level: LogLevel, message: MessageInput, meta?: LogMeta): void {
    // 级别未达到阈值时直接返回，message 若是函数则完全不会被调用
    if (level < this.level) return;

    const entry: LogEntry = {
      logId: crypto.randomUUID(),
      traceId: this.traceId,
      level,
      levelName: LOG_LEVEL_NAMES[level],
      project: this.project,
      class: meta?.class ?? this.boundClass,
      method: meta?.method,
      message: resolveMessage(message),
      data: meta?.data,
      timestamp: Date.now(),
    };

    dispatchLogEntry(this.ctx, this.writers, entry);
  }
}
