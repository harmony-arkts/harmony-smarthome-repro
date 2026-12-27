import { DatabaseManager } from '../../database/DatabaseManager';
import { LogEntry } from '../../model/Models';

/**
 * 日志仓库：日志的增删查（独立管理所有操作日志，并持久化到数据库）
 */
@ObservedV2
export class LogStore {
  @Trace logs: LogEntry[] = [];
  private nextId: number = 1;

  private allocateId(): number {
    let id: number = this.nextId++;
    return id;
  }

  add(level: string, message: string, category: string): void {
    let entry: LogEntry = new LogEntry(this.allocateId(), level, message, category);
    let list: LogEntry[] = this.logs;
    list.push(entry);
    if (list.length > 200) {
      list.shift();
    }
    this.logs = list.slice();
    DatabaseManager.insertLog(entry);
  }

  removeLog(logId: number): void {
    this.logs = this.logs.filter((l: LogEntry) => l.logId !== logId);
    DatabaseManager.deleteLog(logId);
  }

  clear(): void {
    this.logs = [];
    DatabaseManager.clearLogs();
  }

  filter(category: string): LogEntry[] {
    if (category === '全部') {
      return this.logs;
    }
    let result: LogEntry[] = [];
    for (let i: number = 0; i < this.logs.length; i++) {
      if (this.logs[i].category === category) {
        result.push(this.logs[i]);
      }
    }
    return result;
  }

  find(logId: number): LogEntry | null {
    for (let i: number = 0; i < this.logs.length; i++) {
      if (this.logs[i].logId === logId) {
        return this.logs[i];
      }
    }
    return null;
  }

  /**
   * 用数据库中的日志替换当前日志；加载前已在内存中的日志重新编号后保留在末尾
   */
  applySnapshot(logs: LogEntry[]): void {
    let max: number = 0;
    for (let i: number = 0; i < logs.length; i++) {
      if (logs[i].logId > max) {
        max = logs[i].logId;
      }
    }
    let pending: LogEntry[] = this.logs;
    for (let i: number = 0; i < pending.length; i++) {
      max++;
      pending[i].logId = max;
      DatabaseManager.insertLog(pending[i]);
    }
    this.logs = logs.concat(pending);
    this.nextId = max + 1;
  }
}
