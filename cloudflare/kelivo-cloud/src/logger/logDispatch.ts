import type { ExecutionContext } from "@cloudflare/workers-types";
import type { LogEntry, LogWriter, MessageInput } from "./types";

/**
 * 懒求值消息函数是调用方写的，可能抛异常（比如对循环引用对象 JSON.stringify）；
 * 日志调用本身绝不能因此打断业务代码，异常就地降级成一条说明性文本。
 */
export function resolveMessage(message: MessageInput): string {
  try {
    return typeof message === "function" ? message() : message;
  } catch (err) {
    return `[Logger] 消息构造函数抛出异常: ${err instanceof Error ? err.message : String(err)}`;
  }
}

/** 把一条日志分发给全部 writer；异步写入（如 D1）挂到 ctx.waitUntil 上，不阻塞当前请求 */
export function dispatchLogEntry(ctx: ExecutionContext, writers: LogWriter[], entry: LogEntry): void {
  for (const writer of writers) {
    let result: void | Promise<void>;
    try {
      result = writer.write(entry);
    } catch (err) {
      reportWriterFailure(writer, entry, err, "同步");
      continue;
    }
    if (result instanceof Promise) {
      ctx.waitUntil(result.catch((err) => reportWriterFailure(writer, entry, err, "异步")));
    }
  }
}

function reportWriterFailure(writer: LogWriter, entry: LogEntry, err: unknown, phase: "同步" | "异步"): void {
  console.error({
    message: `[${entry.traceId}] [Logger] 写入器 ${writer.constructor.name} ${phase}写入失败`,
    data: { error: err instanceof Error ? err.message : String(err), logId: entry.logId },
  });
}
