/**
 * 第三章调度对比实验：控制端记录器（参考实现）
 *
 * 注意：本文件未在设备上编译验证，需按你的工程（API 版本、模块路径、缓存目录权限）调整后使用。
 * 它不依赖分布式软总线的具体接口，只需要你在“发出指令 / 收到确认 / 链路切换”三处各调用一个方法。
 *
 * 记录原则：
 *   1. 发送与确认的时间戳都取控制端本地时钟，不做跨设备时钟同步。
 *   2. 发出后 500 ms 仍未收到确认，记为丢失（latency_ms 留空）。
 *   3. 每次测试（一个 run_id）一组文件，导出后放进同一个目录即可，analyze.py 会自动拼接。
 */
import fs from '@ohos.file.fs';
import util from '@ohos.util';
import common from '@ohos.app.ability.common';

interface Pending { t: number; link: string }

export class ExpRecorder {
  private static readonly TIMEOUT_MS = 500;
  private fds: number[] = [];
  private encoder = new util.TextEncoder();
  private pending: Map<number, Pending> = new Map();
  private timers: Map<number, number> = new Map();
  private seq = 0;
  private runId = '';
  private scenario = '';
  private strategy = '';
  private rep = '';
  private windowStart = 0;

  /** run_id 形如 interf_proposed_07（场景_策略_轮次），与 run_plan.csv 一致 */
  start(ctx: common.Context, runId: string): void {
    const parts = runId.split('_');
    this.runId = runId;
    this.scenario = parts[0] ?? '';
    this.strategy = parts[1] ?? '';
    this.rep = parts[2] ?? '';
    const dir = ctx.cacheDir + '/ch3exp';
    if (!fs.accessSync(dir)) {
      fs.mkdirSync(dir);
    }
    const header = (s: string) => s + '\n';
    this.fds = [
      this.open(dir, runId + '_commands.csv', header('run_id,scenario,strategy,rep,seq,send_ms,latency_ms,link')),
      this.open(dir, runId + '_switches.csv', header('run_id,ts_ms,from_link,to_link')),
      this.open(dir, runId + '_windows.csv', header('run_id,start_ms,end_ms')),
      this.open(dir, runId + '_rssi.csv', header('run_id,ts_ms,rssi_5g,rssi_2g,rssi_bt')),
    ];
  }

  /** 每发出一条控制指令时调用。link 取 '5g' | '2.4g' | 'bt' */
  onCommandSend(link: string): number {
    const seq = ++this.seq;
    this.pending.set(seq, { t: Date.now(), link: link });
    const id = setTimeout(() => this.onCommandTimeout(seq), ExpRecorder.TIMEOUT_MS);
    this.timers.set(seq, id);
    return seq;
  }

  /** 收到执行设备回送的确认时调用 */
  onAck(seq: number): void {
    const rec = this.pending.get(seq);
    if (rec === undefined) {
      return;
    }
    clearTimeout(this.timers.get(seq));
    this.pending.delete(seq);
    this.timers.delete(seq);
    this.line(this.fds[0], `${this.runId},${this.scenario},${this.strategy},${this.rep},${seq},${rec.t},${Date.now() - rec.t},${rec.link}`);
  }

  /** 多链路管理组件完成一次活跃链路切换时调用（见 3.2.4 节的指针切换步骤） */
  onSwitch(fromLink: string, toLink: string): void {
    this.line(this.fds[1], `${this.runId},${Date.now()},${fromLink},${toLink}`);
  }

  /** 周期干扰场景：干扰开始时记起点，结束时记终点 */
  onWindowStart(): void { this.windowStart = Date.now(); }
  onWindowEnd(): void {
    if (this.windowStart > 0) {
      this.line(this.fds[2], `${this.runId},${this.windowStart},${Date.now()}`);
    }
  }

  /** 设备移动场景：每 1 s 采样一次三条链路的接收信号强度（单位 dBm，取不到的留空） */
  onRssi(rssi5g: number, rssi24g: number, rssiBt: number): void {
    this.line(this.fds[3], `${this.runId},${Date.now()},${rssi5g},${rssi24g},${rssiBt}`);
  }

  /** 本次测试结束时调用；未确认的指令按丢失写出 */
  stop(): void {
    for (const seq of Array.from(this.pending.keys())) {
      this.onCommandTimeout(seq);
    }
    for (const fd of this.fds) {
      fs.closeSync(fd);
    }
    this.fds = [];
  }

  private onCommandTimeout(seq: number): void {
    const rec = this.pending.get(seq);
    if (rec === undefined) {
      return;
    }
    this.pending.delete(seq);
    this.timers.delete(seq);
    this.line(this.fds[0], `${this.runId},${this.scenario},${this.strategy},${this.rep},${seq},${rec.t},,${rec.link}`);
  }

  private open(dir: string, name: string, header: string): number {
    try {
      const file = fs.openSync(dir + '/' + name, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, this.encoder.encodeInto(header).buffer as ArrayBuffer);
      return file.fd;
    } catch (e) {
      throw new Error(`无法创建日志文件 ${name}: ${JSON.stringify(e)}`);
    }
  }

  /** 写失败不应中断控制流程，但要留痕：失败次数 > 0 时本次测试的数据不可用 */
  private writeFailures = 0;

  private line(fd: number, s: string): void {
    try {
      fs.writeSync(fd, this.encoder.encodeInto(s + '\n').buffer as ArrayBuffer);
    } catch (e) {
      this.writeFailures++;
      console.error(`[ExpRecorder] 写日志失败 ${this.writeFailures} 次: ${JSON.stringify(e)}`);
    }
  }
}
