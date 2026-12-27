import {
  ExperimentConfig, ExperimentResult, ExperimentSample, ExperimentMetric, ExperimentParam,
  ReportCompare, ReportFigure
} from '../../model/Models';
import { ExperimentTask, Stats } from './ExperimentTask';
import { Report } from './ReportFormat';
import {
  SimSettings, RunOutcome, ScheduleSimulator, SIM_SCENARIOS, SIM_STRATEGIES, SIM_LINKS,
  SIM_FIXED, SIM_ROUND_ROBIN, SIM_GREEDY, SIM_THRESHOLD, SIM_OURS
} from './ScheduleCore';

/**
 * 实验二（B）：多链路调度策略的离散事件仿真（论文 3.3.3 节，表 3-8 ~ 3-11、图 3-8、图 3-9）
 * 对比五种调度策略在三种链路场景下的表现，仿真核心见 ScheduleCore。
 * 全部仿真参数均来自论文实验设置，可在界面上修改。
 */
export class ScheduleSimulation extends ExperimentTask {
  static readonly SCENARIOS: string[] = SIM_SCENARIOS;
  static readonly STRATEGIES: string[] = SIM_STRATEGIES;
  static readonly TRACE_SEED: number = 22;
  static readonly P_STEP: number = 0;
  static readonly P_DURATION: number = 1;
  static readonly P_LAT: number = 2;      // 2,3,4
  static readonly P_BW: number = 5;       // 5,6,7
  static readonly P_POWER: number = 8;    // 8,9,10
  static readonly P_BASE_LOSS: number = 11;
  static readonly P_WINDOW: number = 12;
  static readonly P_ALPHA: number = 13;
  static readonly P_W_BW: number = 14;
  static readonly P_W_LAT: number = 15;
  static readonly P_W_LOSS: number = 16;
  static readonly P_W_POWER: number = 17;
  static readonly P_TTH: number = 18;
  static readonly P_LOSS_TH: number = 19;
  static readonly P_THETA: number = 20;
  static readonly P_COOLDOWN: number = 21;
  static readonly P_SWITCH_COST: number = 22;
  static readonly P_TIMEOUT: number = 23;
  static readonly P_INTF_PERIOD: number = 24;
  static readonly P_INTF_DUTY: number = 25;
  static readonly P_BLOCK_PERIOD: number = 26;
  static readonly P_BLOCK_DUTY: number = 27;
  static readonly P_NOISE_RTT: number = 28;
  static readonly P_NOISE_BW: number = 29;

  static readonly PARAMS: ExperimentParam[] = [
    new ExperimentParam('stepMs', '指令发送周期', 'ms', 50, 500, 50, 100, '每步发出一条控制指令（论文表 3-8）'),
    new ExperimentParam('durationS', '单次仿真时长', 's', 60, 600, 30, 180, '每组按随机种子重复多次，各方案使用相同的随机种子'),
    new ExperimentParam('lat5', '基准时延中位数 · 5 GHz Wi-Fi', 'ms', 1, 50, 0.5, 4.5, '取自表 3-7 的实测值'),
    new ExperimentParam('lat24', '基准时延中位数 · 2.4 GHz Wi-Fi', 'ms', 1, 80, 0.5, 6.5, '仿真假设'),
    new ExperimentParam('latBle', '基准时延中位数 · 蓝牙', 'ms', 5, 200, 1, 20, '仿真假设'),
    new ExperimentParam('bw5', '5 GHz 峰值带宽', 'Mbps', 10, 1000, 10, 100, '带宽评分按理论峰值归一化'),
    new ExperimentParam('bw24', '2.4 GHz 峰值带宽', 'Mbps', 5, 500, 5, 50, '带宽评分按理论峰值归一化'),
    new ExperimentParam('bwBle', '蓝牙峰值带宽', 'Mbps', 0.5, 10, 0.5, 2, '带宽评分按理论峰值归一化'),
    new ExperimentParam('pw5', '5 GHz 发射功耗', 'W', 0, 2, 0.05, 0.6, '功耗评分归一化'),
    new ExperimentParam('pw24', '2.4 GHz 发射功耗', 'W', 0, 2, 0.05, 0.45, '功耗评分归一化'),
    new ExperimentParam('pwBle', '蓝牙发射功耗', 'W', 0, 2, 0.05, 0.2, '功耗评分归一化'),
    new ExperimentParam('baseLoss', '基准丢包率', '', 0, 0.1, 0.002, 0.002, '论文表 3-8：0.2%'),
    new ExperimentParam('window', '平滑窗口长度', '', 2, 32, 1, 8, '原始测量值经滑动窗口取均值'),
    new ExperimentParam('alpha', '指数加权移动平均系数 α', '', 0.05, 1, 0.05, 0.5, '论文表 3-8：α = 0.5'),
    new ExperimentParam('wBw', '评分权重 · 带宽', '', 0, 1, 0.05, 0.4, '综合评分四维权重之一'),
    new ExperimentParam('wLat', '评分权重 · 时延', '', 0, 1, 0.05, 0.3, '综合评分四维权重之一'),
    new ExperimentParam('wLoss', '评分权重 · 丢包率', '', 0, 1, 0.05, 0.2, '综合评分四维权重之一'),
    new ExperimentParam('wPower', '评分权重 · 功耗', '', 0, 1, 0.05, 0.1, '综合评分四维权重之一'),
    new ExperimentParam('tth', '时延阈值 T_th', 'ms', 1, 100, 1, 10, '时延评分归一化阈值，取表 3-1 的目标值'),
    new ExperimentParam('lossTh', '丢包率阈值', '', 0.01, 1, 0.01, 0.1, '丢包率评分归一化阈值'),
    new ExperimentParam('theta', '切换阈值 θ', '', 0, 0.5, 0.01, 0.05, '最优链路评分超出当前链路超过 θ 才切换'),
    new ExperimentParam('cooldownS', '切换冷却期', 's', 0, 30, 1, 5, '冷却期内不再选回旧链路'),
    new ExperimentParam('switchCostMs', '切换附加时延', 'ms', 0, 1000, 10, 150, '链路切换期间会话同步引入的附加时延'),
    new ExperimentParam('timeoutMs', '指令超时阈值', 'ms', 100, 2000, 50, 500, '超时记为丢失，不计入时延统计'),
    new ExperimentParam('intfPeriodS', '周期干扰 · 往返周期', 's', 20, 120, 10, 60, '5 GHz 时延 ×12、附加丢包率 4%，持续 30 s、间隔 30 s'),
    new ExperimentParam('intfDuty', '周期干扰 · 干扰占空比', '', 0.1, 0.9, 0.05, 0.5, '干扰期占周期的比例'),
    new ExperimentParam('blockPeriodS', '设备移动 · 遮挡往返周期', 's', 30, 180, 30, 60, '遮挡时 5 GHz 时延最高 ×10、附加丢包率最高 3%，2.4 GHz 时延最高 ×2.5'),
    new ExperimentParam('blockDuty', '设备移动 · 遮挡占空比', '', 0.1, 0.9, 0.05, 0.33, '遮挡期占周期的比例'),
    new ExperimentParam('noiseRtt', '探测噪声标准差 · 往返时延', 'ms', 0, 3, 0.05, 0.2, '论文表 3-8 / 表 3-12：默认 0.2，叠加在探测值上'),
    new ExperimentParam('noiseBw', '探测噪声标准差 · 带宽', 'Mbps', 0, 3, 0.05, 0.15, '论文表 3-8 / 表 3-12：默认 0.15，叠加在探测值上')
  ];

  /**
   * 由实验参数下标读取仿真设置（参数组与 PARAMS 一致时使用）
   */
  static settingsFrom(task: ExperimentTask, config: ExperimentConfig): SimSettings {
    let cfg: SimSettings = new SimSettings();
    cfg.stepMs = task.param(ScheduleSimulation.P_STEP);
    cfg.totalSteps = Math.round(task.param(ScheduleSimulation.P_DURATION) * 1000 / cfg.stepMs);
    cfg.medianMs = [task.param(ScheduleSimulation.P_LAT), task.param(ScheduleSimulation.P_LAT + 1),
      task.param(ScheduleSimulation.P_LAT + 2)];
    cfg.peakBw = [task.param(ScheduleSimulation.P_BW), task.param(ScheduleSimulation.P_BW + 1),
      task.param(ScheduleSimulation.P_BW + 2)];
    cfg.power = [task.param(ScheduleSimulation.P_POWER), task.param(ScheduleSimulation.P_POWER + 1),
      task.param(ScheduleSimulation.P_POWER + 2)];
    cfg.baseLoss = task.param(ScheduleSimulation.P_BASE_LOSS);
    cfg.window = Math.max(1, Math.round(task.param(ScheduleSimulation.P_WINDOW)));
    cfg.alpha = task.param(ScheduleSimulation.P_ALPHA);
    cfg.wBw = task.param(ScheduleSimulation.P_W_BW);
    cfg.wLat = task.param(ScheduleSimulation.P_W_LAT);
    cfg.wLoss = task.param(ScheduleSimulation.P_W_LOSS);
    cfg.wPower = task.param(ScheduleSimulation.P_W_POWER);
    cfg.tth = task.param(ScheduleSimulation.P_TTH);
    cfg.lossTh = task.param(ScheduleSimulation.P_LOSS_TH);
    cfg.theta = task.param(ScheduleSimulation.P_THETA);
    cfg.cooldownMs = task.param(ScheduleSimulation.P_COOLDOWN) * 1000;
    cfg.switchCostMs = task.param(ScheduleSimulation.P_SWITCH_COST);
    cfg.timeoutMs = task.param(ScheduleSimulation.P_TIMEOUT);
    cfg.interferencePeriodMs = task.param(ScheduleSimulation.P_INTF_PERIOD) * 1000;
    cfg.interferenceDuty = task.param(ScheduleSimulation.P_INTF_DUTY);
    cfg.blockPeriodMs = task.param(ScheduleSimulation.P_BLOCK_PERIOD) * 1000;
    cfg.blockDuty = task.param(ScheduleSimulation.P_BLOCK_DUTY);
    cfg.noiseRtt = task.param(ScheduleSimulation.P_NOISE_RTT);
    cfg.noiseBw = task.param(ScheduleSimulation.P_NOISE_BW);
    return cfg;
  }

  private plan: number[][] = [];
  private outcomes: RunOutcome[] = [];
  private settings: SimSettings;
  // 图 3-9：随机种子 22、周期干扰场景下一次典型仿真的逐步记录
  private traceOursLatency: number[] = [];
  private traceGreedyLatency: number[] = [];
  private traceOursSwitches: number[][] = [];
  private traceGreedySwitches: number[][] = [];

  constructor(config: ExperimentConfig, logger: (line: string) => void) {
    super(config, logger);
    this.settings = ScheduleSimulation.settingsFrom(this, config);
    for (let s: number = 0; s < SIM_SCENARIOS.length; s++) {
      if (config.options.length > 0 && !config.options.includes(SIM_SCENARIOS[s])) {
        continue;
      }
      for (let k: number = 0; k < SIM_STRATEGIES.length; k++) {
        for (let seed: number = 1; seed <= config.repeats; seed++) {
          this.plan.push([s, k, seed]);
        }
      }
    }
  }

  params(): ExperimentParam[] {
    return ScheduleSimulation.PARAMS;
  }

  totalUnits(): number {
    return this.plan.length;
  }

  unitLabel(): string {
    return '次仿真';
  }

  step(): void {
    let item: number[] = this.plan[this.performed];
    let isTrace: boolean = item[0] === 1 && item[2] === ScheduleSimulation.TRACE_SEED &&
      (item[1] === SIM_GREEDY || item[1] === SIM_OURS);
    let run = ScheduleSimulator.run(this.settings, item[0], item[1], item[2], isTrace);
    this.outcomes.push(run.outcome);
    if (isTrace) {
      if (item[1] === SIM_OURS) {
        this.traceOursLatency = run.trace.latency;
        this.traceOursSwitches = run.trace.switches;
      } else {
        this.traceGreedyLatency = run.trace.latency;
        this.traceGreedySwitches = run.trace.switches;
      }
    }
    this.performed++;
    if (this.performed % (this.config.repeats * SIM_STRATEGIES.length) === 0) {
      this.log(`[${this.performed}/${this.plan.length}] ${SIM_SCENARIOS[run.outcome.scenario]} 场景仿真完成`);
    }
  }

  private outcomesOf(scenario: number, strategy: number): RunOutcome[] {
    let result: RunOutcome[] = [];
    for (let i: number = 0; i < this.outcomes.length; i++) {
      if (this.outcomes[i].scenario === scenario && this.outcomes[i].strategy === strategy) {
        result.push(this.outcomes[i]);
      }
    }
    return result;
  }

  private valuesOf(list: RunOutcome[], pick: (o: RunOutcome) => number): number[] {
    let result: number[] = [];
    for (let i: number = 0; i < list.length; i++) {
      result.push(pick(list[i]));
    }
    return result;
  }

  /**
   * 每秒聚合的时延均值（用于图 3-9 的折线），丢失的指令不计入
   */
  private perSecond(latency: number[], stepMs: number): number[] {
    let result: number[] = [];
    let perSec: number = Math.max(1, Math.round(1000 / stepMs));
    let t: number = 0;
    while (t < latency.length) {
      let sum: number = 0;
      let n: number = 0;
      for (let i: number = t; i < Math.min(latency.length, t + perSec); i++) {
        if (latency[i] >= 0) {
          sum += latency[i];
          n++;
        }
      }
      result.push(n > 0 ? Stats.round(sum / n, 2) : 0);
      t += perSec;
    }
    return result;
  }

  private switchText(events: number[][]): string {
    let parts: string[] = [];
    for (let i: number = 0; i < events.length; i++) {
      parts.push(`${Report.f(events[i][0] / 1000, 1)} s：${SIM_LINKS[events[i][1]]} → ${SIM_LINKS[events[i][2]]}`);
    }
    return parts.length > 0 ? parts.join('；') : '（无切换）';
  }

  private eventsAt(events: number[][]): number[] {
    let result: number[] = [];
    for (let i: number = 0; i < events.length; i++) {
      result.push(Math.round(events[i][0] / 100) / 10);
    }
    return result;
  }

  private switchesDuringIntf(events: number[][]): number {
    let count: number = 0;
    for (let i: number = 0; i < events.length; i++) {
      if (ScheduleSimulator.inInterferenceWindow(events[i][0], this.settings)) {
        count++;
      }
    }
    return count;
  }

  buildResult(): ExperimentResult {
    let result: ExperimentResult = new ExperimentResult();
    let cfg: SimSettings = this.settings;
    let seeds: number = Math.max(1, this.config.repeats);
    result.columns = ['场景', '调度方案', 'P50 时延', 'P95 时延', 'P99 时延', '丢包率', '切换次数'];
    let tableRows: string[][] = [];
    let p95Cats: string[] = [];
    let p95Y: number[] = [];
    let p95E: number[] = [];
    let lossY: number[] = [];
    let lossE: number[] = [];
    let p95Rows: string[][] = [];
    let pValueGrid: number[][] = [];
    let supplementary: string[][] = [];
    let pairedNote: string[] = [];
    for (let s: number = 0; s < SIM_SCENARIOS.length; s++) {
      let oursP95: number[] = this.valuesOf(this.outcomesOf(s, SIM_OURS), (o: RunOutcome) => o.p95);
      if (oursP95.length === 0) {
        continue;
      }
      let perStrategy: RunOutcome[][] = [];
      for (let k: number = 0; k < SIM_STRATEGIES.length; k++) {
        let list: RunOutcome[] = this.outcomesOf(s, k);
        perStrategy.push(list);
        if (list.length === 0) {
          continue;
        }
        let p95: number[] = this.valuesOf(list, (o: RunOutcome) => o.p95);
        let p99: number[] = this.valuesOf(list, (o: RunOutcome) => o.p99);
        let loss: number[] = this.valuesOf(list, (o: RunOutcome) => o.lossRate);
        let sw: number[] = this.valuesOf(list, (o: RunOutcome) => o.switches);
        result.metrics.push(new ExperimentMetric(SIM_SCENARIOS[s], [
          SIM_SCENARIOS[s], SIM_STRATEGIES[k],
          `${Stats.round(Stats.mean(this.valuesOf(list, (o: RunOutcome) => o.p50)), 1)} ms`,
          `${Stats.round(Stats.mean(p95), 1)} ± ${Stats.round(Stats.std(p95), 1)} ms`,
          `${Stats.round(Stats.mean(p99), 1)} ms`,
          `${Stats.round(Stats.mean(loss), 2)}%`,
          `${Stats.round(Stats.mean(sw), 1)}`
        ]));
        result.samples.push(new ExperimentSample(SIM_SCENARIOS[s], k,
          Stats.round(Stats.mean(p95), 1), SIM_STRATEGIES[k]));
        p95Cats.push(`${SIM_SCENARIOS[s]} · ${SIM_STRATEGIES[k]}`);
        p95Y.push(Stats.round(Stats.mean(p95), 2));
        p95E.push(Stats.round(Stats.std(p95), 2));
        lossY.push(Stats.round(Stats.mean(loss), 3));
        lossE.push(Stats.round(Stats.std(loss), 3));
        // 表 3-10 行
        tableRows.push([k === 0 ? SIM_SCENARIOS[s] : '',
          SIM_STRATEGIES[k], Report.ms(p95, 1), Report.ms(p99, 1), Report.ms(loss, 2),
          Report.f(Stats.mean(sw), 1)]);
        // 表 3-10 补充统计行
        let validShares: number[] = this.valuesOf(list, (o: RunOutcome) => o.validShare);
        let diffs: number[] = [];
        let leaves: number[] = [];
        let returns: number[] = [];
        for (let i: number = 0; i < list.length; i++) {
          if (!Number.isNaN(list[i].diffMedian)) {
            diffs.push(list[i].diffMedian);
          }
          if (!Number.isNaN(list[i].leaveTime)) {
            leaves.push(list[i].leaveTime);
          }
          if (!Number.isNaN(list[i].returnMedian)) {
            returns.push(list[i].returnMedian);
          }
        }
        let showProcess: boolean = k >= SIM_GREEDY;
        supplementary.push([SIM_SCENARIOS[s], SIM_STRATEGIES[k],
          Report.f(Stats.mean(this.valuesOf(list, (o: RunOutcome) => o.flipBacks)), 1),
          showProcess ? Report.pct(Stats.mean(validShares), 1) : '—',
          showProcess ? (diffs.length > 0 ? Report.f(Stats.percentile(diffs, 50), 3) : '—') : '—',
          s === 1 && showProcess ? Report.pct(Stats.mean(this.valuesOf(list, (o: RunOutcome) => o.degradedDuringIntf)), 1) : '—',
          s === 1 && showProcess ? (leaves.length > 0 ? Report.f(Stats.mean(leaves), 2) : '—') : '—',
          s === 1 && showProcess ? (returns.length > 0 ? Report.f(Stats.percentile(returns, 50), 1) : '—') : '—',
          showProcess ? Report.pct(Stats.mean(this.valuesOf(list, (o: RunOutcome) => o.bleShare)), 1) : '—',
          showProcess ? Report.pct(Stats.mean(this.valuesOf(list, (o: RunOutcome) => o.overTth)), 1) : '—',
          showProcess ? Report.f(Stats.median(this.valuesOf(list, (o: RunOutcome) => o.score24Median)), 3) : '—',
          showProcess ? Report.f(Stats.median(this.valuesOf(list, (o: RunOutcome) => o.scoreBleMedian)), 3) : '—']);
      }
      // 原始样本：各方案每个种子的 P95 / P99 / 丢包率 / 切换次数
      for (let k: number = 0; k < SIM_STRATEGIES.length; k++) {
        let list: RunOutcome[] = perStrategy[k];
        if (list.length === 0) {
          continue;
        }
        let tag: string = `${SIM_SCENARIOS[s]} · ${SIM_STRATEGIES[k]}`;
        result.rawLabels.push(`${tag} · P95 时延 (ms)`);
        result.rawSamples.push(this.valuesOf(list, (o: RunOutcome) => o.p95));
        result.rawLabels.push(`${tag} · P99 时延 (ms)`);
        result.rawSamples.push(this.valuesOf(list, (o: RunOutcome) => o.p99));
        result.rawLabels.push(`${tag} · 丢包率 (%)`);
        result.rawSamples.push(this.valuesOf(list, (o: RunOutcome) => o.lossRate));
        result.rawLabels.push(`${tag} · 切换次数`);
        result.rawSamples.push(this.valuesOf(list, (o: RunOutcome) => o.switches));
      }
      // 关键对比
      let fixed: RunOutcome[] = perStrategy[SIM_FIXED];
      let round: RunOutcome[] = perStrategy[SIM_ROUND_ROBIN];
      let greedy: RunOutcome[] = perStrategy[SIM_GREEDY];
      let threshold: RunOutcome[] = perStrategy[SIM_THRESHOLD];
      let ours: RunOutcome[] = perStrategy[SIM_OURS];
      let fixedP95: number = Stats.mean(this.valuesOf(fixed, (o: RunOutcome) => o.p95));
      let roundP95: number = Stats.mean(this.valuesOf(round, (o: RunOutcome) => o.p95));
      let greedyP95: number = Stats.mean(this.valuesOf(greedy, (o: RunOutcome) => o.p95));
      let thresholdP95: number = Stats.mean(this.valuesOf(threshold, (o: RunOutcome) => o.p95));
      let oursP95Mean: number = Stats.mean(oursP95);
      let oursP99: number = Stats.mean(this.valuesOf(ours, (o: RunOutcome) => o.p99));
      let greedyP99: number = Stats.mean(this.valuesOf(greedy, (o: RunOutcome) => o.p99));
      let fixedLoss: number = Stats.mean(this.valuesOf(fixed, (o: RunOutcome) => o.lossRate));
      let oursLoss: number = Stats.mean(this.valuesOf(ours, (o: RunOutcome) => o.lossRate));
      let greedySw: number = Stats.mean(this.valuesOf(greedy, (o: RunOutcome) => o.switches));
      let greedyValid: number = Stats.mean(this.valuesOf(greedy, (o: RunOutcome) => o.validShare));
      let greedyFlip: number = Stats.mean(this.valuesOf(greedy, (o: RunOutcome) => o.flipBacks));
      let thresholdSw: number = Stats.mean(this.valuesOf(threshold, (o: RunOutcome) => o.switches));
      let thresholdValid: number = Stats.mean(this.valuesOf(threshold, (o: RunOutcome) => o.validShare));
      let oursSw: number = Stats.mean(this.valuesOf(ours, (o: RunOutcome) => o.switches));
      let scene: string = SIM_SCENARIOS[s];
      // Wilcoxon：按场景记录对四种对照方案的 p 值
      let pValues: number[] = [];
      for (let k: number = 0; k < 4; k++) {
        let other: number[] = this.valuesOf(perStrategy[k], (o: RunOutcome) => o.p95);
        pValues.push(Stats.wilcoxonSignedRank(oursP95, other));
      }
      pValueGrid.push(pValues);
      // 配对差值（本文方法 − 仅阈值切换）
      let thresholdP95List: number[] = this.valuesOf(threshold, (o: RunOutcome) => o.p95);
      let diffs: number[] = [];
      let nonzero: number = 0;
      for (let i: number = 0; i < Math.min(oursP95.length, thresholdP95List.length); i++) {
        let d: number = oursP95[i] - thresholdP95List[i];
        diffs.push(d);
        if (Math.abs(d) > 1e-9) {
          nonzero++;
        }
      }
      pairedNote.push(`${scene}：差值中位数 ${Report.f(Stats.percentile(diffs, 50), 2)} 毫秒，均值 ${Report.f(Stats.mean(diffs), 2)} 毫秒，` +
        `差值非零的配对 ${nonzero} 组；切换次数 ${Report.f(oursSw, 1)} 对 ${Report.f(thresholdSw, 1)} 次；p = ${Report.p(pValues[3])}` +
        (pValues[3] < 0.0125 ? '（差异显著）' : '（差异不显著）'));
      result.summary.push(`${scene}：本文方法 P95 ${Stats.round(oursP95Mean, 1)} ms，` +
        `固定单链路 ${Stats.round(fixedP95, 1)} ms（下降 ${fixedP95 > 0 ? Stats.round((1 - oursP95Mean / fixedP95) * 100, 1) : 0}%），` +
        `贪心择优 ${Stats.round(greedyP95, 1)} ms`);
      result.summary.push(`Wilcoxon 符号秩检验 p 值（本文方法 vs 固定 / 轮询 / 贪心 / 仅阈值）：` +
        `${Report.p(pValues[0])} / ${Report.p(pValues[1])} / ${Report.p(pValues[2])} / ${Report.p(pValues[3])}`);
      result.comparisons.push(new ReportCompare(`表 3-10 · ${scene} · 本文方法 P95 时延`, PAPER_P95[s][SIM_OURS], `${Report.f(oursP95Mean, 1)} ± ${Report.f(Stats.std(oursP95), 1)}`));
      result.comparisons.push(new ReportCompare(`表 3-10 · ${scene} · 固定单链路 P95 时延`, PAPER_P95[s][SIM_FIXED], `${Report.f(fixedP95, 1)} ± ${Report.f(Stats.std(this.valuesOf(fixed, (o: RunOutcome) => o.p95)), 1)}`));
      result.comparisons.push(new ReportCompare(`表 3-10 · ${scene} · 贪心择优 P95 时延`, PAPER_P95[s][SIM_GREEDY], `${Report.f(greedyP95, 1)} ± ${Report.f(Stats.std(this.valuesOf(greedy, (o: RunOutcome) => o.p95)), 1)}`));
      result.comparisons.push(new ReportCompare(`表 3-10 · ${scene} · 贪心择优 / 仅阈值 / 本文 切换次数`,
        `${PAPER_SW[s][SIM_GREEDY]} / ${PAPER_SW[s][SIM_THRESHOLD]} / ${PAPER_SW[s][SIM_OURS]}`, `${Report.f(greedySw, 1)} / ${Report.f(thresholdSw, 1)} / ${Report.f(oursSw, 1)}`));
      result.comparisons.push(new ReportCompare(`表 3-11 · ${scene} · p 值（固定 / 轮询 / 贪心 / 仅阈值）`,
        PAPER_P[s], `${Report.p(pValues[0])} / ${Report.p(pValues[1])} / ${Report.p(pValues[2])} / ${Report.p(pValues[3])}`));

      // 结论（3.3.3 节）
      if (s === 0) {
        result.conclusions.push(Report.item('3.3.3 节（稳定负载）',
          `稳定负载场景下固定单链路方案的 P95 时延为 ${Report.f(fixedP95, 1)} 毫秒，本文方法为 ${Report.f(oursP95Mean, 1)} 毫秒，` +
          (oursP95Mean >= fixedP95 ? '略高' : '略低') + `；轮询切换为 ${Report.f(roundP95, 1)} 毫秒。` +
          `贪心择优方案没有阈值约束，评分的随机波动即可触发切换：触发切换时的评分差中位数见补充统计表，单次仿真平均切换 ${Report.f(greedySw, 1)} 次，` +
          `其中有效切换仅占 ${Report.pct(greedyValid, 1)}，切走后又在 10 秒内切回原链路的往复切换平均达 ${Report.f(greedyFlip, 1)} 次，频繁的切换开销使其 P99 时延升至 ${Report.f(greedyP99, 1)} 毫秒。` +
          `加入阈值判断后，仅阈值切换方案的切换次数降至 ${Report.f(thresholdSw, 1)} 次，有效切换占比升至 ${Report.pct(thresholdValid, 1)}，` +
          `P95 与 P99 时延分别为 ${Report.f(thresholdP95, 1)} 与 ${Report.f(Stats.mean(this.valuesOf(threshold, (o: RunOutcome) => o.p99)), 1)} 毫秒，与本文方法基本一致。`));
      } else {
        result.conclusions.push(Report.item(`3.3.3 节（${scene}）`,
          `${scene}场景下，固定单链路方案的 P95 时延为 ${Report.f(fixedP95, 1)} 毫秒，丢包率为 ${Report.f(fixedLoss, 2)}%；` +
          `本文方法将 P95 时延与丢包率降至 ${Report.f(oursP95Mean, 1)} 毫秒与 ${Report.f(oursLoss, 2)}%，分别下降约 ${Report.drop(oursP95Mean, fixedP95, 1)} 与 ${Report.drop(oursLoss, fixedLoss, 1)}。` +
          (oursP95Mean < greedyP95 ? `本文方法相对贪心择优方案的 P95 时延下降 ${Report.drop(oursP95Mean, greedyP95, 1)}，` :
            `本文方法与贪心择优方案的 P95 时延基本相当（${Report.f(oursP95Mean, 1)} 对 ${Report.f(greedyP95, 1)} 毫秒），`) +
          `P99 时延为 ${Report.f(oursP99, 1)} 对 ${Report.f(greedyP99, 1)} 毫秒` +
          (greedyP99 > oursP99 ? '，贪心择优因频繁切换产生更多时延尖峰，阈值判断抑制的主要是这部分开销' : '') + '。' +
          `轮询切换方案的切换时机与链路状态无关，其 P95 时延为 ${Report.f(roundP95, 1)} 毫秒。`));
        let bleShare: number = Stats.mean(this.valuesOf(ours, (o: RunOutcome) => o.bleShare));
        let overTth: number = Stats.mean(this.valuesOf(ours, (o: RunOutcome) => o.overTth));
        result.conclusions.push(Report.item(`3.3.3 节（${scene} · 链路使用）`,
          `${scene}场景下本文方法有 ${Report.pct(bleShare, 1)} 的指令经蓝牙链路传输（蓝牙链路时延约 ${Report.f(cfg.medianMs[2], 0)} 毫秒），` +
          `2.4 GHz Wi-Fi 窗口时延超过 ${Report.f(cfg.tth, 0)} 毫秒阈值的探测周期占 ${Report.pct(overTth, 1)}；` +
          `蓝牙评分中位数与 2.4 GHz Wi-Fi 评分中位数见补充统计表，评分模型的截断处理是调度器转而选择蓝牙的原因。`));
      }
      if (s === 1) {
        let leaves: number[] = [];
        let returns: number[] = [];
        let degraded: number[] = [];
        for (let i: number = 0; i < ours.length; i++) {
          if (!Number.isNaN(ours[i].leaveTime)) {
            leaves.push(ours[i].leaveTime);
          }
          if (!Number.isNaN(ours[i].returnMedian)) {
            returns.push(ours[i].returnMedian);
          }
          degraded.push(ours[i].degradedDuringIntf);
        }
        let roundDegraded: number = Stats.mean(this.valuesOf(round, (o: RunOutcome) => o.degradedDuringIntf));
        result.conclusions.push(Report.item('3.3.3 节（切换过程）',
          `从切换过程看，本文方法在周期干扰开始后平均 ${leaves.length > 0 ? Report.f(Stats.mean(leaves), 2) : '—'} 秒即离开已劣化的 5 GHz Wi-Fi 链路，` +
          `干扰区间内经该链路发出的指令占 ${Report.pct(Stats.mean(degraded), 1)}；干扰结束后切回 5 GHz 链路的时间中位数为 ${returns.length > 0 ? Report.f(Stats.median(returns), 1) : '—'} 秒。` +
          `轮询切换方案在干扰区间内约 ${Report.pct(roundDegraded, 1)} 的指令仍经已劣化的 5 GHz 链路发出，其 P95 时延为 ${Report.f(roundP95, 1)} 毫秒。`));
      }
    }
    result.summary.push(`仿真设置：步长 ${cfg.stepMs} ms、单次 ${cfg.totalSteps * cfg.stepMs / 1000} s、${seeds} 个随机种子；` +
      `窗口 ${cfg.window}，α = ${cfg.alpha}，θ = ${cfg.theta}，冷却期 ${cfg.cooldownMs / 1000} s，切换附加时延 ${cfg.switchCostMs} ms`);
    result.summary.push(`共执行 ${this.outcomes.length} 次离散事件仿真，每次 ${cfg.totalSteps} 条指令`);
    result.summary.push('论文参考（表 3-10）：周期干扰下本文方法 P95 22.0 ms 对固定单链路 117.7 ms；设备移动下 31.7 ms 对 51.1 ms');

    // ---------- 论文数据报告 ----------
    // 表 3-11：每行一个对照方案，每列一个场景
    for (let k: number = 0; k < 4; k++) {
      let row: string[] = [SIM_STRATEGIES[k]];
      for (let s: number = 0; s < SIM_SCENARIOS.length; s++) {
        row.push(s < pValueGrid.length && k < pValueGrid[s].length ? Report.p(pValueGrid[s][k]) : '—');
      }
      p95Rows.push(row);
    }
    result.tables.push(Report.paramTable(ScheduleSimulation.PARAMS, this.config.paramValues,
      '表 3-8 仿真参数设置（本次实际取值）'));
    result.tables.push(Report.table('表 3-9 对比方案的配置说明', ['调度方案', '链路选择规则', '切换触发条件', '滞回机制'],
      [['固定单链路', '始终使用 5 GHz Wi-Fi', '不切换', '无'],
        ['轮询切换', '按 5 GHz Wi-Fi、2.4 GHz Wi-Fi、蓝牙的顺序轮换', '每满 30 秒定时切换', '无'],
        ['贪心择优', '每周期选取评分最高的链路', '最高分链路变化即切换', '无'],
        ['仅阈值切换', '同贪心择优方案', '评分差值超过阈值 θ', '无冷却期'],
        ['本文方法', '同贪心择优方案', '同仅阈值切换方案', '冷却期内不再选旧链路']],
      '仿真实现与论文表 3-9 一致'));
    result.tables.push(Report.table('表 3-10 三种场景下各方案的仿真结果（本次结果）',
      ['场景', '调度方案', 'P95 时延（ms）', 'P99 时延（ms）', '丢包率（%）', '切换次数'], tableRows,
      `各场景 ${seeds} 个随机种子的均值 ± 标准差；切换次数为单次仿真的平均切换次数`));
    result.tables.push(Report.table('表 3-11 本文方法与其他方案的 Wilcoxon 符号秩检验结果（本次结果，检验对象为 P95 时延）',
      ['对照方案', '稳定负载场景 p 值', '周期干扰场景 p 值', '设备移动场景 p 值'], p95Rows,
      `双侧检验，差值为零的配对不参与秩计算；Bonferroni 校正后显著性水平为 0.0125。配对差值（本文方法 − 仅阈值切换）：${pairedNote.join('；')}`));
    result.tables.push(Report.table('表 3-10 补充统计：切换过程与链路使用',
      ['场景', '调度方案', '往复切换次数', '有效切换占比', '触发切换评分差中位数', '干扰区间内经 5 GHz 比例', '离开劣化链路时间 (s)',
        '切回 5 GHz 时间中位数 (s)', '经蓝牙传输比例', '2.4 GHz 窗口时延超阈值占比', '2.4 GHz 评分中位数', '蓝牙评分中位数'],
      supplementary,
      '有效切换：切换后 10 秒内未再切回原链路；往复切换：10 秒内切回原链路的切换。仅对依赖评分的方案统计评分相关项'));

    let p95Fig: ReportFigure = Report.figure('图 3-8(a) 三种场景下各方案的 P95 时延', Report.CHART_BAR_ERROR, '场景 · 调度方案', 'P95 时延 (ms)',
      [Report.series('P95 时延', [], p95Y, p95E)], '每个"场景 · 方案"一根柱，误差线为 30 个种子的标准差；建议按场景分组');
    p95Fig.categories = p95Cats;
    result.figures.push(p95Fig);
    let lossFig: ReportFigure = Report.figure('图 3-8(b) 三种场景下各方案的丢包率', Report.CHART_BAR_ERROR, '场景 · 调度方案', '丢包率 (%)',
      [Report.series('丢包率', [], lossY, lossE)], '每个"场景 · 方案"一根柱，误差线为标准差');
    lossFig.categories = p95Cats;
    result.figures.push(lossFig);

    if (this.traceOursLatency.length > 0) {
      let seconds: number[] = [];
      for (let i: number = 0; i < this.perSecond(this.traceOursLatency, cfg.stepMs).length; i++) {
        seconds.push(i);
      }
      let intf: string[] = [];
      for (let i: number = 0; i < ScheduleSimulator.interferenceIntervals(cfg).length; i++) {
        let iv: number[] = ScheduleSimulator.interferenceIntervals(cfg)[i];
        intf.push(`${Report.f(iv[0] / 1000, 0)}–${Report.f(iv[1] / 1000, 0)} s`);
      }
      result.figures.push(Report.figure(`图 3-9 周期干扰场景下端到端时延随时间的变化（随机种子 ${ScheduleSimulation.TRACE_SEED}）`,
        Report.CHART_LINE, '时间 (s)', '端到端时延 (ms)',
        [Report.series('本文方法（每秒均值）', seconds, this.perSecond(this.traceOursLatency, cfg.stepMs)),
          Report.series('贪心择优（每秒均值）', seconds, this.perSecond(this.traceGreedyLatency, cfg.stepMs))],
        `干扰区间：${intf.join('、')}（图中以底纹标出）；折线为每秒内未丢失指令的时延均值。` +
        `本文方法切换事件（${this.traceOursSwitches.length} 次）：${this.switchText(this.traceOursSwitches)}。` +
        `贪心择优切换事件（${this.traceGreedySwitches.length} 次）：${this.switchText(this.traceGreedySwitches)}。` +
        '逐步（100 ms）原始时延见原始数据，-1 表示指令丢失'));
      result.rawLabels.push(`图 3-9 · 本文方法 · 逐步时延 (ms，-1 为丢失)，种子 ${ScheduleSimulation.TRACE_SEED}`);
      result.rawSamples.push(this.traceOursLatency);
      result.rawLabels.push(`图 3-9 · 贪心择优 · 逐步时延 (ms，-1 为丢失)，种子 ${ScheduleSimulation.TRACE_SEED}`);
      result.rawSamples.push(this.traceGreedyLatency);
      result.rawLabels.push('图 3-9 · 本文方法 · 切换时刻 (s)');
      result.rawSamples.push(this.eventsAt(this.traceOursSwitches));
      result.rawLabels.push('图 3-9 · 贪心择优 · 切换时刻 (s)');
      result.rawSamples.push(this.eventsAt(this.traceGreedySwitches));
      let greedyInIntf: number = this.switchesDuringIntf(this.traceGreedySwitches);
      let oursInIntf: number = this.switchesDuringIntf(this.traceOursSwitches);
      result.conclusions.push(Report.item('3.3.3 节（图 3-9 典型仿真）',
        `图 3-9 给出周期干扰场景下随机种子为 ${ScheduleSimulation.TRACE_SEED} 的一次典型仿真：本文方法全程共切换 ${this.traceOursSwitches.length} 次` +
        `（干扰区间内 ${oursInIntf} 次），干扰开始后离开 5 GHz Wi-Fi、干扰结束后切回；` +
        `贪心择优方案在同一次仿真中共切换 ${this.traceGreedySwitches.length} 次，其中 ${greedyInIntf} 次发生在干扰区间内，多次在 2.4 GHz Wi-Fi 与蓝牙之间往复，每次切换都伴随一次时延抬升。`));
    }
    result.notes.push('本实验为离散事件仿真，结果反映调度策略之间的相对优劣，绝对数值依赖表 3-8 的仿真假设。');
    result.notes.push('探测值噪声：指令时延分布为对数正态（对数标准差 0.3）叠加 1% 的 4 倍竞争尖峰，与论文一致；探测值另叠加论文表 3-8 的加性高斯噪声（往返时延 0.2 ms / 带宽 0.15 Mbps），丢包率测量噪声为 0.005。');
    result.notes.push('Wilcoxon 检验的 p 值由正态近似计算（论文为精确分布），样本少于 6 组时返回 1。');
    result.notes.push('表 3-12（不同探测噪声下冷却期的作用）与 θ / 冷却期的敏感性分析见实验二子实验 C 的报告。');
    return result;
  }
}

/** 论文表 3-10 中各场景 P95 时延（固定 / 轮询 / 贪心 / 仅阈值 / 本文） */
const PAPER_P95: string[][] = [
  ['7.9 ± 0.7', '29.6 ± 2.9', '15.5 ± 14.1', '8.8 ± 2.1', '8.9 ± 2.1'],
  ['117.7 ± 11.5', '76.2 ± 7.6', '33.9 ± 11.5', '21.9 ± 5.4', '22.0 ± 5.0'],
  ['51.1 ± 4.5', '40.4 ± 3.4', '36.2 ± 7.2', '31.7 ± 3.3', '31.7 ± 3.2']
];
/** 论文表 3-10 中各场景切换次数（固定 / 轮询 / 贪心 / 仅阈值 / 本文） */
const PAPER_SW: string[][] = [
  ['0.0', '5.0', '23.1', '3.9', '3.8'],
  ['0.0', '5.0', '34.5', '9.8', '9.7'],
  ['0.0', '5.0', '23.7', '10.0', '10.0']
];
/** 论文表 3-11 各场景 p 值（固定 / 轮询 / 贪心 / 仅阈值） */
const PAPER_P: string[] = ['<0.001 / <0.001 / <0.001 / 0.064', '<0.001 / <0.001 / <0.001 / 0.670', '<0.001 / <0.001 / <0.001 / 0.625'];
