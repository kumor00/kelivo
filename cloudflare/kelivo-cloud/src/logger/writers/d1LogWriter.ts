import type { D1Database } from "@cloudflare/workers-types";
import type { LogEntry, LogWriter } from "../types";

// 只允许字母/数字/下划线且不以数字开头，即合法的 SQL 标识符
const TABLE_NAME_PATTERN = /^[A-Za-z_][A-Za-z0-9_]*$/;

/**
 * D1 输出器：每条日志一次 INSERT，返回的 Promise 由 Logger 挂到 ctx.waitUntil 上，不阻塞响应。
 * 表结构见 migrations/0001_create_logs_table.sql。
 */
export class D1LogWriter implements LogWriter {
  private readonly db: D1Database;
  private readonly tableName: string;

  /**
   * tableName 预期只由开发者在代码里写死传入（不接受请求输入）——D1 的 prepare/bind 只能对值做
   * 参数化，表名本身必须拼进 SQL 字符串。这里仍然按白名单校验一遍作为纵深防御，防止日后有人图省事
   * 把它接到某个配置项/环境变量上时，意外引入 SQL 注入。
   */
  constructor(db: D1Database, tableName = "logs") {
    if (!TABLE_NAME_PATTERN.test(tableName)) {
      throw new Error(`D1LogWriter: 非法的表名 "${tableName}"，只允许字母、数字、下划线，且不能以数字开头`);
    }
    this.db = db;
    this.tableName = tableName;
  }

  async write(entry: LogEntry): Promise<void> {
    await this.db
      .prepare(
        `INSERT INTO ${this.tableName}
         (log_id, trace_id, level, level_name, project, class, method, message, data, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      )
      .bind(
        entry.logId,
        entry.traceId,
        entry.level,
        entry.levelName,
        entry.project,
        entry.class ?? null,
        entry.method ?? null,
        entry.message,
        entry.data === undefined ? null : JSON.stringify(entry.data),
        entry.timestamp,
      )
      .run();
  }
}
