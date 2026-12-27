import { hilog } from '@kit.PerformanceAnalysisKit';

/**
 * 数据类型：决定传输协议的自适应选择
 */
export enum DataType {
  COMMAND = 0,
  MEDIA = 1,
  TELEMETRY = 2
}

export enum ProtocolType {
  MESSAGE = 0,
  BYTE_STREAM = 1,
  MQTT = 2
}

interface RawMetrics {
  bandwidth: number;
  latency: number;
  lossRate: number;
  power: number;
}

/**
 * 单条链路的运行时状态：含滑动窗口、EWMA 平滑值与冷却期
 */
export class LinkState {
  name: string = '';
  bandwidth: number = 0;
  latency: number = 0;
  lossRate: number = 0;
  power: number = 0;
  window: number[] = [];
  score: number = 0;
  smoothedScore: number = 0;
  cooldownUntil: number = 0;

  constructor(name: string) {
    this.name = name;
  }
}

export interface ScheduleDecision {
  linkName: string;
  protocol: string;
  switched: boolean;
  reason: string;
}

const WEIGHT_BANDWIDTH: number = 0.4;
const WEIGHT_LATENCY: number = 0.3;
const WEIGHT_LOSS: number = 0.2;
const WEIGHT_POWER: number = 0.1;
const WINDOW_SIZE: number = 8;
const EWMA_ALPHA: number = 0.3;
const SWITCH_THRESHOLD: number = 0.08;
const COOLDOWN_MS: number = 3000;
const LATENCY_MAX: number = 100;
const LOSS_MAX: number = 0.1;
const BANDWIDTH_MAX: number = 100;

/**
 * 多链路智能调度器
 * 依据论文方法：四维加权评分 + 滑动窗口 + EWMA 平滑 + 阈值切换 + 冷却期 + 协议自适应
 */
export class LinkScheduler {
  private links: LinkState[] = [];
  private activeName: string = '';
  private timerId: number = -1;
  private switchCount: number = 0;
  private tick: number = 0;

  constructor() {
    this.links.push(new LinkState('5GHz Wi-Fi'));
    this.links.push(new LinkState('2.4GHz Wi-Fi'));
    this.links.push(new LinkState('蓝牙备用'));
    this.activeName = this.links[0].name;
  }

  getActiveLink(): string {
    return this.activeName;
  }

  getSwitchCount(): number {
    return this.switchCount;
  }

  /**
   * 模拟链路探测：真实系统中由网络管理层提供测量值
   */
  private probe(link: LinkState): RawMetrics {
    let noise: number = (Math.random() - 0.5) * 0.2;
    if (link.name === '5GHz Wi-Fi') {
      let interference: number = (this.tick % 36 >= 12 && this.tick % 36 < 20) ? 4 : 1;
      return {
        bandwidth: 90 + noise * 20,
        latency: 3.5 * interference + Math.random() * 2,
        lossRate: 0.001 * interference + Math.random() * 0.005,
        power: 0.6
      };
    } else if (link.name === '2.4GHz Wi-Fi') {
      return {
        bandwidth: 45 + noise * 15,
        latency: 8 + Math.random() * 4,
        lossRate: 0.005 + Math.random() * 0.01,
        power: 0.45
      };
    } else {
      return {
        bandwidth: 2,
        latency: 18 + Math.random() * 4,
        lossRate: 0.02,
        power: 0.2
      };
    }
  }

  /**
   * 链路质量综合评分：带宽 0.4 / 时延 0.3 / 丢包率 0.2 / 功耗 0.1
   */
  private evaluate(raw: RawMetrics): number {
    let bwScore: number = Math.min(raw.bandwidth / BANDWIDTH_MAX, 1);
    let latScore: number = Math.max(0, 1 - raw.latency / LATENCY_MAX);
    let lossScore: number = Math.max(0, 1 - raw.lossRate / LOSS_MAX);
    let powerScore: number = 1 - raw.power;
    return WEIGHT_BANDWIDTH * bwScore + WEIGHT_LATENCY * latScore +
      WEIGHT_LOSS * lossScore + WEIGHT_POWER * powerScore;
  }

  /**
   * 两级平滑：长度为 8 的滑动窗口取均值，再经 EWMA 抑制短期波动
   */
  private smooth(link: LinkState, score: number): number {
    link.window.push(score);
    if (link.window.length > WINDOW_SIZE) {
      link.window.shift();
    }
    let sum: number = 0;
    for (let i: number = 0; i < link.window.length; i++) {
      sum += link.window[i];
    }
    let mean: number = sum / link.window.length;
    if (link.smoothedScore === 0) {
      link.smoothedScore = mean;
    } else {
      link.smoothedScore = EWMA_ALPHA * mean + (1 - EWMA_ALPHA) * link.smoothedScore;
    }
    link.score = link.smoothedScore;
    return link.smoothedScore;
  }

  /**
   * 调度决策：仅当最优链路评分差值超过阈值且不在冷却期时切换
   */
  schedule(): ScheduleDecision {
    this.tick++;
    let best: LinkState | null = null;
    let bestScore: number = -1;
    for (let i: number = 0; i < this.links.length; i++) {
      let link: LinkState = this.links[i];
      let raw: RawMetrics = this.probe(link);
      link.bandwidth = raw.bandwidth;
      link.latency = raw.latency;
      link.lossRate = raw.lossRate;
      link.power = raw.power;
      let value: number = this.evaluate(raw);
      this.smooth(link, value);
      let inCooldown: boolean = link.cooldownUntil > Date.now();
      if (!inCooldown && link.score > bestScore) {
        bestScore = link.score;
        best = link;
      }
    }
    let switched: boolean = false;
    let reason: string = '维持当前链路';
    if (best !== null) {
      let current: LinkState | null = this.findLink(this.activeName);
      let currentScore: number = current !== null ? current.score : 0;
      if (best.name !== this.activeName && bestScore - currentScore > SWITCH_THRESHOLD) {
        if (current !== null) {
          current.cooldownUntil = Date.now() + COOLDOWN_MS;
        }
        this.activeName = best.name;
        this.switchCount++;
        switched = true;
        reason = '评分差值超过阈值，切换至 ' + best.name;
        hilog.info(0x0000, 'LinkScheduler', reason);
      }
    }
    return {
      linkName: this.activeName,
      protocol: this.protocolName(this.selectProtocol(DataType.COMMAND)),
      switched: switched,
      reason: reason
    };
  }

  private findLink(name: string): LinkState | null {
    for (let i: number = 0; i < this.links.length; i++) {
      if (this.links[i].name === name) {
        return this.links[i];
      }
    }
    return null;
  }

  /**
   * 协议自适应：控制指令走轻量消息通道，媒体流走字节流，状态上报走遥测协议
   */
  selectProtocol(type: DataType): ProtocolType {
    if (type === DataType.MEDIA) {
      return ProtocolType.BYTE_STREAM;
    }
    if (type === DataType.TELEMETRY) {
      return ProtocolType.MQTT;
    }
    return ProtocolType.MESSAGE;
  }

  protocolName(p: ProtocolType): string {
    if (p === ProtocolType.BYTE_STREAM) {
      return '字节流通道';
    }
    if (p === ProtocolType.MQTT) {
      return '遥测传输协议';
    }
    return '轻量消息通道';
  }

  getLinkStates(): LinkState[] {
    return this.links;
  }

  start(intervalMs: number, callback: () => void): void {
    if (this.timerId !== -1) {
      return;
    }
    this.timerId = setInterval(() => {
      this.schedule();
      callback();
    }, intervalMs);
  }

  stop(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }
}

export const LINK_SCHEDULER: LinkScheduler = new LinkScheduler();
