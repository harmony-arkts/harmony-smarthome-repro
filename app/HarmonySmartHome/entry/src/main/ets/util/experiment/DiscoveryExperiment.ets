import { ExperimentConfig, ExperimentResult, ExperimentSample, ExperimentMetric, ExperimentParam, ReportCompare, ReportFigure } from '../../model/Models';
import { ExperimentTask, Stats } from './ExperimentTask';
import { Report } from './ReportFormat';

/**
 * 实验一：设备发现性能（论文 3.3.1 节，表 3-6）
 * 在相同网络环境下对比 mDNS 传统方案、蓝牙广播方案与本文 DSoftBus 方案：
 * 部署若干物联网终端，记录控制端从启动发现到发现全部设备所耗费的时间，重复 N 次取平均。
 *
 * 协议级仿真模型（每次重复独立模拟一台控制端发现全部终端的过程）：
 * - mDNS：控制端周期性发送多播查询，终端收到查询后按 RFC 6762 以 20~120 ms 随机退避响应；
 *   查询或响应丢失的终端需等待下一轮查询，因此总时延随终端数量与丢包率显著增长
 * - 蓝牙广播：终端按广播间隔发送广播包，控制端扫描占空比决定单个广播包被接收的概率
 * - 本文 DSoftBus：控制端按同步周期发现终端并完成认证握手，握手在单轮内即可完成
 * 总发现时延 = 启动开销 + max(各终端发现时刻)。所有参数均可在界面上配置。
 */
export class DiscoveryExperiment extends ExperimentTask {
  static readonly SCHEMES: string[] = ['mDNS 传统方案', '蓝牙广播方案', '本文方案（DSoftBus）'];
  // 参数下标
  static readonly P_TERMINALS: number = 0;
  static readonly P_LOAD: number = 1;
  static readonly P_MDNS_INTERVAL: number = 2;
  static readonly P_MDNS_LOSS: number = 3;
  static readonly P_BLE_INTERVAL: number = 4;
  static readonly P_BLE_DUTY: number = 5;
  static readonly P_SOFTBUS_INTERVAL: number = 6;
  static readonly P_SOFTBUS_MISS: number = 7;
  static readonly P_SOFTBUS_HANDSHAKE: number = 8;

  static readonly LOAD_NAMES: string[] = ['轻度', '中度', '重度'];

  static readonly PARAMS: ExperimentParam[] = [
    new ExperimentParam('terminalCount', '终端数量', '台', 2, 50, 1, 10,
      '论文 3.3.1：部署 10 台物联网终端，记录发现全部设备的总时延'),
    new ExperimentParam('networkLoad', '网络负载', '', 0, 2, 1, 1,
      '影响报文丢失率与单次交互时延（轻度 ×0.6 / 中度 ×1.0 / 重度 ×1.6）', DiscoveryExperiment.LOAD_NAMES),
    new ExperimentParam('mdnsQueryInterval', 'mDNS 查询间隔', 'ms', 200, 3000, 100, 1000,
      '控制端周期性发送多播查询的间隔，丢失响应的终端需等待下一轮'),
    new ExperimentParam('mdnsLossRate', 'mDNS 报文丢失率', '', 0, 0.9, 0.01, 0.16,
      '多播查询与响应各自在 Wi-Fi 网络中的丢失概率（单轮命中率为 (1 − 丢失率)²）'),
    new ExperimentParam('bleAdvInterval', '蓝牙广播间隔', 'ms', 100, 2000, 20, 150,
      'BLE 终端发送广播包的间隔'),
    new ExperimentParam('bleScanDuty', '蓝牙扫描占空比', '', 0.05, 1, 0.05, 0.45,
      '控制端扫描窗口内接收到单个广播包的概率'),
    new ExperimentParam('softbusSyncInterval', '软总线同步周期', 'ms', 20, 500, 10, 100,
      '分布式软总线同频发现 / 发布的周期，远短于 mDNS 查询与 BLE 广播'),
    new ExperimentParam('softbusMissRate', '软总线单轮未命中率', '', 0, 0.9, 0.05, 0.3,
      '单个同步周期内未发现终端的概率'),
    new ExperimentParam('softbusHandshakeMs', '软总线握手时延', 'ms', 10, 300, 10, 100,
      '设备认证与会话建立的单次交互时延')
  ];
  // 各方案的控制端启动开销（协议栈初始化）
  private static readonly STARTUP_MS: number[] = [200, 100, 50];

  private deviceNames: string[];
  private terminals: string[] = [];
  private schemeIndexes: number[] = [];
  private samples: number[][] = [];

  constructor(config: ExperimentConfig, logger: (line: string) => void, deviceNames: string[]) {
    super(config, logger);
    this.deviceNames = deviceNames;
    for (let i: number = 0; i < DiscoveryExperiment.SCHEMES.length; i++) {
      if (this.config.options.length === 0 || this.config.options.includes(DiscoveryExperiment.SCHEMES[i])) {
        this.schemeIndexes.push(i);
      }
      this.samples.push([]);
    }
    let count: number = Math.round(this.param(DiscoveryExperiment.P_TERMINALS));
    for (let i: number = 0; i < count; i++) {
      this.terminals.push(i < deviceNames.length ? deviceNames[i] : `虚拟终端 ${i + 1}`);
    }
  }

  params(): ExperimentParam[] {
    return DiscoveryExperiment.PARAMS;
  }

  /** 本次实验的终端名称（含从所选设备映射的名称与补齐的虚拟终端） */
  terminalNames(): string[] {
    return this.terminals;
  }

  totalUnits(): number {
    return this.config.repeats;
  }

  unitLabel(): string {
    return '次';
  }

  /** 负载对丢包率的放大系数 */
  private lossFactor(): number {
    let load: number = Math.round(this.param(DiscoveryExperiment.P_LOAD));
    return load === 0 ? 0.6 : (load === 2 ? 1.6 : 1.0);
  }

  /** 负载对单次交互时延的放大系数 */
  private delayFactor(): number {
    let load: number = Math.round(this.param(DiscoveryExperiment.P_LOAD));
    return load === 0 ? 0.85 : (load === 2 ? 1.3 : 1.0);
  }

  /**
   * 几何分布的等待轮数：每轮成功概率 p，返回首次成功所在的轮次（从 1 开始）
   */
  private roundsUntilSuccess(p: number): number {
    let k: number = 1;
    while (this.rng.next() > p) {
      k++;
    }
    return k;
  }

  step(): void {
    let lossFactor: number = this.lossFactor();
    let delayFactor: number = this.delayFactor();
    for (let k: number = 0; k < this.schemeIndexes.length; k++) {
      let s: number = this.schemeIndexes[k];
      let slowest: number = 0;
      for (let t: number = 0; t < this.terminals.length; t++) {
        let found: number = 0;
        if (s === 0) {
          // mDNS：第 k 轮查询被听到并成功响应，响应带随机退避
          let hit: number = Math.min(0.98, Math.pow(1 - Math.min(0.95, this.param(DiscoveryExperiment.P_MDNS_LOSS) * lossFactor), 2));
          let round: number = this.roundsUntilSuccess(hit);
          found = round * this.param(DiscoveryExperiment.P_MDNS_INTERVAL) * delayFactor +
            this.rng.uniform(20, 120) * delayFactor;
        } else if (s === 1) {
          // 蓝牙广播：第 k 个广播包被扫描窗口接收到
          let duty: number = Math.min(1, this.param(DiscoveryExperiment.P_BLE_DUTY) / lossFactor);
          let round: number = this.roundsUntilSuccess(duty);
          found = round * this.param(DiscoveryExperiment.P_BLE_INTERVAL) * delayFactor + this.rng.uniform(0, 10);
        } else {
          // 本文方案：第 k 个同步周期发现终端并完成握手
          let hit: number = Math.max(0.02, 1 - this.param(DiscoveryExperiment.P_SOFTBUS_MISS) * lossFactor);
          let round: number = this.roundsUntilSuccess(hit);
          found = round * this.param(DiscoveryExperiment.P_SOFTBUS_INTERVAL) * delayFactor +
            this.rng.lognormal(this.param(DiscoveryExperiment.P_SOFTBUS_HANDSHAKE), 0.3) * delayFactor;
        }
        slowest = Math.max(slowest, found);
      }
      this.samples[s].push(Math.round(slowest + DiscoveryExperiment.STARTUP_MS[s]));
    }
    this.performed++;
    if (this.performed % 50 === 0 || this.performed === this.config.repeats) {
      this.log(`已完成 ${this.performed}/${this.config.repeats} 次重复，` +
        `当前均值：${this.progressLine()}`);
    }
  }

  private progressLine(): string {
    let parts: string[] = [];
    for (let k: number = 0; k < this.schemeIndexes.length; k++) {
      let s: number = this.schemeIndexes[k];
      parts.push(`${DiscoveryExperiment.SCHEMES[s]} ${Stats.round(Stats.mean(this.samples[s]), 0)} ms`);
    }
    return parts.join('，');
  }

  buildResult(): ExperimentResult {
    let result: ExperimentResult = new ExperimentResult();
    result.columns = ['发现方案', '平均发现时延', '标准差', '最小值', '最大值', 'P95'];
    for (let k: number = 0; k < this.schemeIndexes.length; k++) {
      let s: number = this.schemeIndexes[k];
      let values: number[] = this.samples[s];
      let mean: number = Stats.mean(values);
      result.metrics.push(new ExperimentMetric(DiscoveryExperiment.SCHEMES[s],
        [DiscoveryExperiment.SCHEMES[s], `${Stats.round(mean, 1)} ms`, `± ${Stats.round(Stats.std(values), 1)} ms`,
          `${Stats.round(Stats.percentile(values, 0), 1)} ms`, `${Stats.round(Stats.percentile(values, 100), 1)} ms`,
          `${Stats.round(Stats.percentile(values, 95), 1)} ms`]));
      result.samples.push(new ExperimentSample(DiscoveryExperiment.SCHEMES[s], 0, Stats.round(mean, 1),
        `${values.length} 次`));
      result.rawLabels.push(DiscoveryExperiment.SCHEMES[s]);
      result.rawSamples.push(values);
    }
    let ours: number = this.meanOf('本文方案（DSoftBus）');
    let mdns: number = this.meanOf('mDNS 传统方案');
    let ble: number = this.meanOf('蓝牙广播方案');
    result.summary.push(`部署 ${this.terminals.length} 台终端（${DiscoveryExperiment.LOAD_NAMES[Math.round(this.param(DiscoveryExperiment.P_LOAD))]}负载），` +
      `每种方案重复测试 ${this.config.repeats} 次，共模拟 ${this.config.repeats * this.schemeIndexes.length * this.terminals.length} 台次终端发现`);
    if (ours > 0 && mdns > 0) {
      result.summary.push(`本文方案平均发现时延 ${Stats.round(ours, 1)} ms，较 mDNS 方案（${Stats.round(mdns, 1)} ms）下降 ${Stats.round((1 - ours / mdns) * 100, 1)}%`);
    }
    if (ours > 0 && ble > 0) {
      result.summary.push(`较蓝牙广播方案（${Stats.round(ble, 1)} ms）下降 ${Stats.round((1 - ours / ble) * 100, 1)}%`);
    }
    if (ours > 0) {
      result.summary.push(ours < 500 ? '设备发现时延 < 500 ms，满足表 3-1 的性能目标' :
        '设备发现时延未达到表 3-1 中 < 500 ms 的目标');
    }
    result.summary.push('论文参考（表 3-6）：mDNS 3140 ± 460 ms，蓝牙广播 870 ± 110 ms，本文方案 455 ± 62 ms（10 台终端，20 次重复）');

    // ---------- 论文数据报告 ----------
    let tableRows: string[][] = [];
    let ys: number[] = [];
    let errs: number[] = [];
    let names: string[] = [];
    for (let k: number = 0; k < this.schemeIndexes.length; k++) {
      let s: number = this.schemeIndexes[k];
      let values: number[] = this.samples[s];
      let mean: number = Stats.mean(values);
      let std: number = Stats.std(values);
      tableRows.push([DiscoveryExperiment.SCHEMES[s], `${Report.f(mean, 1)} ms`, `±${Report.f(std, 1)} ms`]);
      ys.push(Stats.round(mean, 1));
      errs.push(Stats.round(std, 1));
      names.push(DiscoveryExperiment.SCHEMES[s]);
    }
    result.tables.push(Report.table('表 3-6 设备发现时延对比（本次结果）', ['发现方案', '平均发现时延', '标准差'], tableRows,
      `部署 ${this.terminals.length} 台终端，每种方案重复测试 ${this.config.repeats} 次`));
    let bar: ReportFigure = Report.figure('图 3-6 设备发现时延对比', Report.CHART_BAR_ERROR, '发现方案', '平均发现时延 (ms)',
      [Report.series('平均发现时延', [], ys, errs)], '纵轴为均值，误差线为标准差');
    bar.categories = names;
    result.figures.push(bar);
    result.conclusions.push(Report.item('3.3.1 节',
      `部署 ${this.terminals.length} 台终端、重复测试 ${this.config.repeats} 次的条件下，本文方案的平均设备发现时延为 ${Report.f(ours, 1)} 毫秒` +
      (mdns > 0 ? `，较 mDNS 方案的 ${Report.f(mdns, 1)} 毫秒下降约 ${Report.drop(ours, mdns, 1)}` : '') +
      (ble > 0 ? `，较蓝牙广播方案的 ${Report.f(ble, 1)} 毫秒下降约 ${Report.drop(ours, ble, 0)}` : '') +
      `；标准差为 ±${Report.f(this.stdOf('本文方案（DSoftBus）'), 1)} 毫秒，明显小于前两者。`));
    result.conclusions.push(Report.item('3.3.1 节 / 表 3-1',
      ours > 0 ? (ours < 500 ? `设备发现时延 ${Report.f(ours, 1)} 毫秒，满足表 3-1 中设备发现时延低于 500 毫秒的性能目标。` :
        `设备发现时延 ${Report.f(ours, 1)} 毫秒，未达到表 3-1 中低于 500 毫秒的目标。`) : ''));
    result.comparisons.push(new ReportCompare('本文方案平均发现时延', '455 ± 62 ms', `${Report.f(ours, 1)} ± ${Report.f(this.stdOf('本文方案（DSoftBus）'), 1)} ms`));
    result.comparisons.push(new ReportCompare('mDNS 方案平均发现时延', '3140 ± 460 ms', `${Report.f(mdns, 1)} ± ${Report.f(this.stdOf('mDNS 传统方案'), 1)} ms`));
    result.comparisons.push(new ReportCompare('蓝牙广播方案平均发现时延', '870 ± 110 ms', `${Report.f(ble, 1)} ± ${Report.f(this.stdOf('蓝牙广播方案'), 1)} ms`));
    result.comparisons.push(new ReportCompare('较 mDNS 方案下降', '约 85.5%', Report.drop(ours, mdns, 1)));
    result.comparisons.push(new ReportCompare('较蓝牙广播方案下降', '约 48%', Report.drop(ours, ble, 0)));
    result.notes.push('本实验为协议级仿真：按 mDNS 查询—响应（RFC 6762 随机退避）、BLE 广播—扫描占空比、软总线同步—握手的流程逐步模拟，参数见表；论文为真实硬件实测。');
    result.notes.push(`本次标准差为 ${this.config.repeats} 次重复的样本标准差；论文为 20 次重复。`);
    return result;
  }

  private stdOf(scheme: string): number {
    let idx: number = DiscoveryExperiment.SCHEMES.indexOf(scheme);
    return idx >= 0 ? Stats.std(this.samples[idx]) : 0;
  }

  private meanOf(scheme: string): number {
    let idx: number = DiscoveryExperiment.SCHEMES.indexOf(scheme);
    return idx >= 0 && this.samples[idx].length > 0 ? Stats.mean(this.samples[idx]) : 0;
  }
}
