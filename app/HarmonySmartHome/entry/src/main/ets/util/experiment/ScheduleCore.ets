import { Stats } from './ExperimentTask';

/**
 * 多链路调度离散事件仿真核心（论文 3.3.3 节）
 * 被"实验二 B：调度策略对比"与"实验二 C：参数敏感性分析"共用。
 * 以固定步长每步发出一条控制指令；每 2 步对三条链路各探测一次，
 * 原始测量值叠加噪声后经滑动窗口取均值，再计算四维加权评分并经 EWMA 平滑。
 */
export const SIM_SCENARIOS: string[] = ['稳定负载', '周期干扰', '设备移动'];
export const SIM_STRATEGIES: string[] = ['固定单链路', '轮询切换', '贪心择优', '仅阈值切换', '本文方法'];
export const SIM_LINKS: string[] = ['5 GHz Wi-Fi', '2.4 GHz Wi-Fi', '蓝牙'];
/** 固定单链路 / 轮询 / 贪心 / 仅阈值 / 本文 在策略表中的下标 */
export const SIM_FIXED: number = 0;
export const SIM_ROUND_ROBIN: number = 1;
export const SIM_GREEDY: number = 2;
export const SIM_THRESHOLD: number = 3;
export const SIM_OURS: number = 4;

/** 一次仿真的全部数值设置 */
export class SimSettings {
  stepMs: number = 100;
  totalSteps: number = 1800;
  medianMs: number[] = [4.5, 6.5, 20];
  peakBw: number[] = [100, 50, 2];
  power: number[] = [0.6, 0.45, 0.2];
  baseLoss: number = 0.002;
  window: number = 8;
  alpha: number = 0.5;
  wBw: number = 0.4;
  wLat: number = 0.3;
  wLoss: number = 0.2;
  wPower: number = 0.1;
  tth: number = 10;
  lossTh: number = 0.1;
  theta: number = 0.05;
  cooldownMs: number = 5000;
  switchCostMs: number = 150;
  timeoutMs: number = 500;
  interferencePeriodMs: number = 60000;
  interferenceDuty: number = 0.5;
  blockPeriodMs: number = 60000;
  blockDuty: number = 0.33;
  /** 探测噪声：往返时延（加性，ms）与带宽（加性，Mbps）的标准差（论文表 3-8：0.2 / 0.15） */
  noiseRtt: number = 0.2;
  noiseBw: number = 0.15;

  copy(): SimSettings {
    let c: SimSettings = new SimSettings();
    c.stepMs = this.stepMs;
    c.totalSteps = this.totalSteps;
    c.medianMs = this.medianMs.slice();
    c.peakBw = this.peakBw.slice();
    c.power = this.power.slice();
    c.baseLoss = this.baseLoss;
    c.window = this.window;
    c.alpha = this.alpha;
    c.wBw = this.wBw;
    c.wLat = this.wLat;
    c.wLoss = this.wLoss;
    c.wPower = this.wPower;
    c.tth = this.tth;
    c.lossTh = this.lossTh;
    c.theta = this.theta;
    c.cooldownMs = this.cooldownMs;
    c.switchCostMs = this.switchCostMs;
    c.timeoutMs = this.timeoutMs;
    c.interferencePeriodMs = this.interferencePeriodMs;
    c.interferenceDuty = this.interferenceDuty;
    c.blockPeriodMs = this.blockPeriodMs;
    c.blockDuty = this.blockDuty;
    c.noiseRtt = this.noiseRtt;
    c.noiseBw = this.noiseBw;
    return c;
  }
}

/** 单次仿真的结果统计 */
export class RunOutcome {
  scenario: number = 0;
  strategy: number = 0;
  p50: number = 0;
  p95: number = 0;
  p99: number = 0;
  lossRate: number = 0;
  switches: number = 0;
  validShare: number = 0;
  flipBacks: number = 0;
  diffMedian: number = Number.NaN;
  leaveTime: number = Number.NaN;
  returnMedian: number = Number.NaN;
  degradedDuringIntf: number = 0;
  bleShare: number = 0;
  overTth: number = 0;
  score24Median: number = 0;
  scoreBleMedian: number = 0;

  constructor(scenario: number, strategy: number) {
    this.scenario = scenario;
    this.strategy = strategy;
  }
}

/** 典型仿真的逐步记录（用于图 3-9） */
export class RunTrace {
  /** 每步指令的往返时延，-1 表示丢失 */
  latency: number[] = [];
  /** 切换事件 [时刻 ms, 原链路, 新链路] */
  switches: number[][] = [];
}

export class RunResult {
  outcome: RunOutcome = new RunOutcome(0, 0);
  trace: RunTrace = new RunTrace();
}

/** 单条链路的运行时状态 */
class LinkRuntime {
  rttWindow: number[] = [];
  bwWindow: number[] = [];
  lossWindow: number[] = [];
  windowRtt: number = 0;
  score: number = 0;
  hasScore: boolean = false;
  cooldownUntil: number = 0;

  private pushMean(window: number[], v: number, size: number): number {
    window.push(v);
    while (window.length > size) {
      window.shift();
    }
    return Stats.mean(window);
  }

  /**
   * 原始测量值先取滑动窗口均值，再代入四维加权评分，最后经 EWMA 平滑
   */
  observe(link: number, rtt: number, bandwidth: number, loss: number, cfg: SimSettings): void {
    let mRtt: number = this.pushMean(this.rttWindow, rtt, cfg.window);
    let mBw: number = this.pushMean(this.bwWindow, bandwidth, cfg.window);
    let mLoss: number = this.pushMean(this.lossWindow, loss, cfg.window);
    this.windowRtt = mRtt;
    let bNorm: number = Math.min(1, Math.max(0, mBw / cfg.peakBw[link]));
    let lNorm: number = Math.min(1, Math.max(0, mRtt / cfg.tth));
    let rNorm: number = Math.min(1, Math.max(0, mLoss / cfg.lossTh));
    let pNorm: number = Math.min(1, cfg.power[link]);
    let raw: number = cfg.wBw * bNorm + cfg.wLat * (1 - lNorm) + cfg.wLoss * (1 - rNorm) + cfg.wPower * (1 - pNorm);
    this.score = this.hasScore ? cfg.alpha * raw + (1 - cfg.alpha) * this.score : raw;
    this.hasScore = true;
  }
}

/**
 * 仿真器：执行单次仿真
 */
export class ScheduleSimulator {
  private static readonly BW_FRACTION: number[][] = [[0.9, 1.0], [0.8, 0.9], [0.9, 1.0]];

  /**
   * 周期干扰发生在每个周期的后段（如周期 60 s、干扰 30 s 时为 30–60 s、90–120 s…），前段留作评分预热
   */
  static inInterferenceWindow(tMs: number, cfg: SimSettings): boolean {
    let period: number = cfg.interferencePeriodMs;
    let onMs: number = period * cfg.interferenceDuty;
    return tMs % period >= period - onMs;
  }

  /**
   * 干扰区间列表（毫秒），用于图表标注
   */
  static interferenceIntervals(cfg: SimSettings): number[][] {
    let result: number[][] = [];
    let totalMs: number = cfg.totalSteps * cfg.stepMs;
    let period: number = cfg.interferencePeriodMs;
    for (let t: number = 0; t < totalMs; t += period) {
      let start: number = t + period * (1 - cfg.interferenceDuty);
      if (start < totalMs) {
        result.push([start, Math.min(totalMs, t + period)]);
      }
    }
    return result;
  }

  /**
   * 执行一次仿真；recordTrace 为 true 时记录每步时延与切换事件
   */
  static run(cfg: SimSettings, scenario: number, strategy: number, seed: number, recordTrace: boolean): RunResult {
    let result: RunResult = new RunResult();
    // 各策略使用相同的随机数种子以便配对比较
    let rngState: number = (seed * 7919 + 17) >>> 0;
    let next = (): number => {
      rngState = (rngState * 1664525 + 1013904223) >>> 0;
      return rngState / 4294967296;
    };
    let gaussian = (std: number): number => {
      let u1: number = Math.max(next(), 1e-12);
      return std * Math.sqrt(-2 * Math.log(u1)) * Math.cos(2 * Math.PI * next());
    };
    let lognormal = (median: number, sigma: number): number => median * Math.exp(sigma * gaussian(1));
    let chance = (p: number): boolean => next() < p;

    let links: LinkRuntime[] = [new LinkRuntime(), new LinkRuntime(), new LinkRuntime()];
    let active: number = 0;
    let validSwitches: number = 0;
    let flipBacks: number = 0;
    let latencies: number[] = [];
    let lost: number = 0;
    let walk: number[] = [1, 1, 1];
    let factor: number[] = [1, 1, 1];
    let extraLoss: number[] = [0, 0, 0];
    let walkEvery: number = Math.max(1, Math.round(1000 / cfg.stepMs));
    let roundRobinEvery: number = Math.max(1, Math.round(30000 / cfg.stepMs));
    let blockOnMs: number = cfg.blockPeriodMs * cfg.blockDuty;
    let switchDiffs: number[] = [];
    let pendingSince: number[][] = [];
    let onsetMs: number = -1;
    let wasOnDegradedAtOnset: boolean = false;
    let endMs: number = -1;
    let wasInterfered: boolean = false;
    let leaveTimes: number[] = [];
    let returnTimes: number[] = [];
    let cmdsDuringIntf: number = 0;
    let cmdsOnDegradedDuringIntf: number = 0;
    let cmdsOnBle: number = 0;
    let probes: number = 0;
    let probesOverTth: number = 0;
    let scores24: number[] = [];
    let scoresBle: number[] = [];
    let switches: number[][] = [];
    let switchedStep: number = -1;

    for (let step: number = 0; step < cfg.totalSteps; step++) {
      let t: number = step * cfg.stepMs;
      if (step % walkEvery === 0) {
        for (let l: number = 0; l < 3; l++) {
          walk[l] = Math.min(1.6, Math.max(0.6, walk[l] + gaussian(0.15)));
        }
      }
      for (let l: number = 0; l < 3; l++) {
        factor[l] = walk[l];
        extraLoss[l] = 0;
      }
      let interfered: boolean = false;
      if (scenario === 1 && ScheduleSimulator.inInterferenceWindow(t, cfg)) {
        factor[0] = walk[0] * 12;
        extraLoss[0] = 0.04;
        interfered = true;
      } else if (scenario === 2 && t % cfg.blockPeriodMs < blockOnMs) {
        factor[0] = walk[0] * 10;
        factor[1] = walk[1] * 2.5;
        extraLoss[0] = 0.03;
      }
      if (scenario === 1) {
        if (interfered && !wasInterfered) {
          onsetMs = t;
          wasOnDegradedAtOnset = active === 0;
        }
        if (!interfered && wasInterfered) {
          endMs = t;
        }
        wasInterfered = interfered;
      }

      // 探测与决策（每 2 步一次）；滑动窗口填满前评分尚未稳定，依赖评分的方案不做切换
      // 探测值 = 链路当前真实值 + 加性高斯噪声（论文表 3-8 的探测噪声标准差），不含指令本身的抖动
      if (step % 2 === 0) {
        for (let l: number = 0; l < 3; l++) {
          let rtt: number = cfg.medianMs[l] * factor[l] + gaussian(cfg.noiseRtt);
          rtt = Math.max(0.1, rtt);
          // 真实带宽随链路质量变化（时延劣化时带宽同步下降），三条链路保持固定的带宽梯度
          let fractionRange: number[] = ScheduleSimulator.BW_FRACTION[l];
          let trueBw: number = cfg.peakBw[l] * (fractionRange[0] + fractionRange[1]) / 2 / Math.sqrt(factor[l]);
          let bandwidth: number = Math.max(0, trueBw + gaussian(cfg.noiseBw));
          let loss: number = Math.min(1, Math.max(0, cfg.baseLoss + extraLoss[l] + gaussian(0.005)));
          links[l].observe(l, rtt, bandwidth, loss, cfg);
        }
        probes++;
        if (links[1].windowRtt > cfg.tth) {
          probesOverTth++;
        }
        scores24.push(links[1].score);
        scoresBle.push(links[2].score);
        let previous: number = active;
        let diff: number = 0;
        let warmedUp: boolean = step >= cfg.window * 2;
        if (strategy === SIM_ROUND_ROBIN) {
          if (step > 0 && step % roundRobinEvery === 0) {
            active = (active + 1) % 3;
          }
        } else if (strategy >= SIM_GREEDY && warmedUp) {
          let best: number = active;
          let bestScore: number = -1;
          for (let l: number = 0; l < 3; l++) {
            if (strategy === SIM_OURS && links[l].cooldownUntil > t) {
              continue;
            }
            if (links[l].score > bestScore) {
              bestScore = links[l].score;
              best = l;
            }
          }
          diff = bestScore - links[active].score;
          if (best !== active && (strategy === SIM_GREEDY || diff > cfg.theta)) {
            if (strategy === SIM_OURS) {
              links[active].cooldownUntil = t + cfg.cooldownMs;
            }
            active = best;
            switchDiffs.push(diff);
          }
        }
        if (active !== previous) {
          switches.push([t, previous, active]);
          switchedStep = step;
          if (scenario === 1) {
            if (interfered && previous === 0 && wasOnDegradedAtOnset) {
              leaveTimes.push((t - onsetMs) / 1000);
              wasOnDegradedAtOnset = false;
            }
            if (!interfered && active === 0 && endMs >= 0) {
              returnTimes.push((t - endMs) / 1000);
              endMs = -1;
            }
          }
          pendingSince.push([t, previous]);
        }
      }

      // 指令下发
      let latency: number = lognormal(cfg.medianMs[active] * factor[active], 0.3);
      if (chance(0.01)) {
        latency *= 4;
      }
      if (step > 0 && switchedStep === step - 1) {
        latency += cfg.switchCostMs;
      }
      let isLost: boolean = chance(cfg.baseLoss + extraLoss[active]) || latency > cfg.timeoutMs;
      if (isLost) {
        lost++;
      } else {
        latencies.push(latency);
      }
      if (recordTrace) {
        result.trace.latency.push(isLost ? -1 : Math.round(latency * 100) / 100);
      }
      if (scenario === 1 && interfered) {
        cmdsDuringIntf++;
        if (active === 0) {
          cmdsOnDegradedDuringIntf++;
        }
      }
      if (active === 2) {
        cmdsOnBle++;
      }
      // 判定切换是否在 10 秒内切回原链路
      let stillPending: number[][] = [];
      for (let i: number = 0; i < pendingSince.length; i++) {
        if (active === pendingSince[i][1]) {
          flipBacks++;
        } else if (t - pendingSince[i][0] >= 10000) {
          validSwitches++;
        } else {
          stillPending.push(pendingSince[i]);
        }
      }
      pendingSince = stillPending;
    }
    validSwitches += pendingSince.length;
    result.trace.switches = switches;

    let outcome: RunOutcome = new RunOutcome(scenario, strategy);
    outcome.p50 = Stats.percentile(latencies, 50);
    outcome.p95 = Stats.percentile(latencies, 95);
    outcome.p99 = Stats.percentile(latencies, 99);
    outcome.lossRate = cfg.totalSteps > 0 ? lost / cfg.totalSteps * 100 : 0;
    outcome.switches = switches.length;
    outcome.validShare = switches.length > 0 ? validSwitches / switches.length : 0;
    outcome.flipBacks = flipBacks;
    outcome.diffMedian = Stats.median(switchDiffs);
    outcome.leaveTime = Stats.median(leaveTimes);
    outcome.returnMedian = Stats.median(returnTimes);
    outcome.degradedDuringIntf = cmdsDuringIntf > 0 ? cmdsOnDegradedDuringIntf / cmdsDuringIntf : 0;
    outcome.bleShare = cfg.totalSteps > 0 ? cmdsOnBle / cfg.totalSteps : 0;
    outcome.overTth = probes > 0 ? probesOverTth / probes : 0;
    outcome.score24Median = Stats.percentile(scores24, 50);
    outcome.scoreBleMedian = Stats.percentile(scoresBle, 50);
    result.outcome = outcome;
    return result;
  }
}
