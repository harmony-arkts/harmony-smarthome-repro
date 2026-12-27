import { ExperimentConfig, ExperimentResult, ExperimentSample, ExperimentMetric, ExperimentParam, ReportCompare, ReportFigure } from '../../model/Models';
import { ExperimentTask, Stats } from './ExperimentTask';
import { Report } from './ReportFormat';

/**
 * 实验二（A）：端到端控制指令时延（论文 3.3.2 节，表 3-7）
 * 时延自控制端发出指令起计，至收到执行端确认返回止（一次往返）。
 * 覆盖同设备进程间、同局域网跨设备、云端转发、点对点离线四种场景，每种场景重复 N 次，
 * 对比传统方案与本文方案，并给出局域网跨设备场景的时延构成。
 *
 * 仿真模型：以各场景的基准往返时延（论文实测均值，可配置）为中位数，叠加对数正态抖动；
 * 网络场景按配置比例出现竞争尖峰。所有参数均可在界面上配置，每次重复的样本逐条保留。
 */
export class LatencyExperiment extends ExperimentTask {
  static readonly SCENARIOS: string[] = ['同设备进程间', '局域网跨设备', '云端转发', '点对点离线'];
  // 参数下标：每场景两个方案交替排列
  static readonly P_BASE_TRADITIONAL: number[] = [0, 2, 4, 6];
  static readonly P_BASE_OURS: number[] = [1, 3, 5, 7];
  static readonly P_JITTER: number = 8;
  static readonly P_SPIKE_RATE: number = 9;
  static readonly P_SPIKE_FACTOR: number = 10;

  static readonly PARAMS: ExperimentParam[] = [
    new ExperimentParam('ipcTraditional', '进程间 · 传统方案基准', 'ms', 1, 50, 0.1, 7.4,
      '论文表 3-7 同设备进程间场景实测均值（Binder / Socket 跨进程调用）'),
    new ExperimentParam('ipcOurs', '进程间 · 本文方案基准', 'ms', 0.1, 20, 0.1, 0.7,
      '论文表 3-7：软总线会话内存共享通道，实测 0.7 ms'),
    new ExperimentParam('lanTraditional', '局域网 · 传统方案基准', 'ms', 10, 200, 0.5, 46.8,
      '论文表 3-7：TCP 连接建立 12 + 协议协商 8 + 序列化 15 + 网络传输 11.8 ms'),
    new ExperimentParam('lanOurs', '局域网 · 本文方案基准', 'ms', 1, 50, 0.1, 4.5,
      '论文表 3-7：软总线协议栈 1.2 + Wi-Fi 6 链路传输 2.1 + 序列化 1.2 ms'),
    new ExperimentParam('cloudTraditional', '云端转发 · 传统方案基准', 'ms', 50, 1000, 1, 338,
      '论文表 3-7：经公网服务器中转，受 RTT 与服务排队影响'),
    new ExperimentParam('cloudOurs', '云端转发 · 本文方案基准', 'ms', 10, 500, 0.5, 52.3,
      '论文表 3-7：软总线精简协议头，减少服务端处理与序列化开销'),
    new ExperimentParam('p2pTraditional', '点对点离线 · 传统方案基准', 'ms', 100, 5000, 10, 2100,
      '论文表 3-7：无网络时控制端需等待云端连接超时后回退，基本不可用'),
    new ExperimentParam('p2pOurs', '点对点离线 · 本文方案基准', 'ms', 5, 500, 0.5, 22.8,
      '论文表 3-7：经 Wi-Fi 直连 / 蓝牙备用通道点对点传输'),
    new ExperimentParam('jitterSigma', '时延抖动（对数标准差）', '', 0.05, 1, 0.05, 0.3,
      '单次往返时延围绕基准值的随机波动程度'),
    new ExperimentParam('spikeRate', '网络竞争尖峰比例', '', 0, 0.2, 0.01, 0.01,
      '网络场景中出现信道竞争导致时延放大的指令比例'),
    new ExperimentParam('spikeFactor', '尖峰放大倍数', '×', 1, 10, 0.5, 4,
      '竞争尖峰时时延的放大倍数')
  ];

  // 局域网跨设备场景的时延构成（ms，论文 3.3.2 节时延构成分析）
  static readonly OURS_BREAKDOWN: string[] = ['软总线协议栈 1.2', 'Wi-Fi 6 链路传输 2.1', '序列化 / 反序列化 1.2'];
  static readonly TRADITIONAL_BREAKDOWN: string[] = ['TCP 连接建立 12.0', '应用层协议协商 8.0', '数据序列化 15.0', '网络传输 11.8'];

  private deviceNames: string[];
  private scenarioIndexes: number[] = [];
  private traditional: number[][] = [];
  private ours: number[][] = [];

  constructor(config: ExperimentConfig, logger: (line: string) => void, deviceNames: string[]) {
    super(config, logger);
    this.deviceNames = deviceNames;
    for (let i: number = 0; i < LatencyExperiment.SCENARIOS.length; i++) {
      if (this.config.options.length === 0 || this.config.options.includes(LatencyExperiment.SCENARIOS[i])) {
        this.scenarioIndexes.push(i);
      }
      this.traditional.push([]);
      this.ours.push([]);
    }
  }

  params(): ExperimentParam[] {
    return LatencyExperiment.PARAMS;
  }

  totalUnits(): number {
    return this.config.repeats;
  }

  unitLabel(): string {
    return '次';
  }

  /** 单次往返时延：对数正态抖动 + 按比例叠加竞争尖峰 */
  private sample(base: number, network: boolean): number {
    let v: number = this.rng.lognormal(base, this.param(LatencyExperiment.P_JITTER));
    if (network && this.rng.chance(this.param(LatencyExperiment.P_SPIKE_RATE))) {
      v *= this.param(LatencyExperiment.P_SPIKE_FACTOR);
    }
    return v;
  }

  step(): void {
    for (let k: number = 0; k < this.scenarioIndexes.length; k++) {
      let s: number = this.scenarioIndexes[k];
      let network: boolean = s >= 1;
      this.traditional[s].push(this.sample(this.param(LatencyExperiment.P_BASE_TRADITIONAL[s]), network));
      this.ours[s].push(this.sample(this.param(LatencyExperiment.P_BASE_OURS[s]), network));
    }
    this.performed++;
    if (this.performed % 50 === 0 || this.performed === this.config.repeats) {
      let parts: string[] = [];
      for (let k: number = 0; k < this.scenarioIndexes.length; k++) {
        let s: number = this.scenarioIndexes[k];
        parts.push(`${LatencyExperiment.SCENARIOS[s]} ${Stats.round(Stats.mean(this.ours[s]), 1)}/${Stats.round(Stats.mean(this.traditional[s]), 1)} ms`);
      }
      this.log(`已完成 ${this.performed}/${this.config.repeats} 次，当前均值（本文/传统）：${parts.join('，')}`);
    }
  }

  buildResult(): ExperimentResult {
    let result: ExperimentResult = new ExperimentResult();
    result.columns = ['通信场景', '传统方案', '本文方案', '时延下降', '本文方案 P95', '目标'];
    if (this.deviceNames.length > 0) {
      result.summary.push(`执行端设备：${this.deviceNames.join('、')}`);
    }
    for (let k: number = 0; k < this.scenarioIndexes.length; k++) {
      let s: number = this.scenarioIndexes[k];
      let t: number = Stats.mean(this.traditional[s]);
      let o: number = Stats.mean(this.ours[s]);
      let drop: number = t > 0 ? (1 - o / t) * 100 : 0;
      let target: string = s === 1 ? (o < 10 ? '达 < 10 ms' : '未达 < 10 ms') : '—';
      result.metrics.push(new ExperimentMetric(LatencyExperiment.SCENARIOS[s],
        [LatencyExperiment.SCENARIOS[s], `${Stats.round(t, 1)} ms`, `${Stats.round(o, 1)} ms`,
          `${Stats.round(drop, 1)}%`, `${Stats.round(Stats.percentile(this.ours[s], 95), 1)} ms`, target]));
      result.samples.push(new ExperimentSample(`${LatencyExperiment.SCENARIOS[s]} · 传统`, 0, Stats.round(t, 1), ''));
      result.samples.push(new ExperimentSample(`${LatencyExperiment.SCENARIOS[s]} · 本文`, 1, Stats.round(o, 1), ''));
      result.rawLabels.push(`${LatencyExperiment.SCENARIOS[s]} · 传统方案`);
      result.rawSamples.push(this.traditional[s]);
      result.rawLabels.push(`${LatencyExperiment.SCENARIOS[s]} · 本文方案`);
      result.rawSamples.push(this.ours[s]);
    }
    let lanT: number = Stats.mean(this.traditional[1]);
    let lanO: number = Stats.mean(this.ours[1]);
    if (this.traditional[1].length > 0) {
      result.summary.push(`局域网跨设备：本文方案 ${Stats.round(lanO, 1)} ms，为传统方案（${Stats.round(lanT, 1)} ms）的 ${Stats.round(lanO / lanT * 100, 1)}%`);
    }
    if (this.ours[3].length > 0) {
      result.summary.push(`点对点离线：本文方案 ${Stats.round(Stats.mean(this.ours[3]), 1)} ms，传统方案依赖云端、离线时基本不可用`);
    }
    if (this.ours[2].length > 0) {
      result.summary.push(`云端转发：本文方案 ${Stats.round(Stats.mean(this.ours[2]), 1)} ms，主要为公网传输固有开销，云端仅宜作广域网备份通道`);
    }
    if (this.traditional[1].length > 0) {
      result.summary.push(`时延构成（本文 ${Stats.round(lanO, 1)} ms）：${LatencyExperiment.OURS_BREAKDOWN.join(' + ')}`);
      result.summary.push(`时延构成（传统 ${Stats.round(lanT, 1)} ms）：${LatencyExperiment.TRADITIONAL_BREAKDOWN.join(' + ')}`);
    }
    result.summary.push(`每场景重复 ${this.config.repeats} 次，共 ${result.rawSamples.length} 个序列、${this.config.repeats * this.scenarioIndexes.length * 2} 条指令样本`);
    result.summary.push('论文参考（表 3-7）：进程间 0.7 / 7.4 ms，局域网 4.5 / 46.8 ms，云端 52.3 / 338.0 ms，离线 22.8 / 2100.0 ms（本文 / 传统）');

    // ---------- 论文数据报告 ----------
    let tableRows: string[][] = [];
    let cats: string[] = [];
    let tradY: number[] = [];
    let oursY: number[] = [];
    let paperTrad: string[] = ['7.4', '46.8', '338.0', '2100.0'];
    let paperOurs: string[] = ['0.7', '4.5', '52.3', '22.8'];
    for (let k: number = 0; k < this.scenarioIndexes.length; k++) {
      let s: number = this.scenarioIndexes[k];
      let t: number = Stats.mean(this.traditional[s]);
      let o: number = Stats.mean(this.ours[s]);
      let label: string = s === 0 ? '同设备进程间通信' : LatencyExperiment.SCENARIOS[s];
      tableRows.push([label, `${Report.f(t, 1)} ms`, `${Report.f(o, 1)} ms`]);
      cats.push(LatencyExperiment.SCENARIOS[s]);
      tradY.push(Stats.round(t, 1));
      oursY.push(Stats.round(o, 1));
      result.comparisons.push(new ReportCompare(`${LatencyExperiment.SCENARIOS[s]} · 传统方案`, `${paperTrad[s]} ms`, `${Report.f(t, 1)} ms`));
      result.comparisons.push(new ReportCompare(`${LatencyExperiment.SCENARIOS[s]} · 本文方案`, `${paperOurs[s]} ms`, `${Report.f(o, 1)} ms`));
      if (s > 0) {
        result.conclusions.push(Report.item('3.3.2 节',
          `${LatencyExperiment.SCENARIOS[s]}场景中，本文方案的时延为 ${Report.f(o, 1)} 毫秒，传统方案为 ${Report.f(t, 1)} 毫秒，下降 ${Report.drop(o, t, 1)}` +
          (s === 1 ? `（本文方案不到传统方案的十分之一，指令经分布式软总线在本地直接传输、不绕行云端；满足表 3-1 中局域网控制时延低于 10 毫秒的目标：${o < 10 ? '达到' : '未达到'}）` : '') +
          (s === 2 ? '（两者均需公网往返，本文方案的开销主要为公网传输的固有部分）' : '') +
          (s === 3 ? '（本文方案依靠 Wi-Fi 直连 / 蓝牙备用通道完成点对点传输；传统方案依赖云端，离线时基本不可用）' : '') + '。'));
      }
    }
    result.tables.push(Report.table('表 3-7 端到端控制指令时延对比（本次结果）', ['通信场景', '传统方案', '本文方案'], tableRows,
      `每种场景重复 ${this.config.repeats} 次，取均值；时延为控制端发出指令至收到执行端确认的一次往返时间`));
    let bar: ReportFigure = Report.figure('图 3-7 端到端控制指令时延对比', Report.CHART_GROUPED_BAR, '通信场景', '端到端控制指令时延 (ms)',
      [Report.series('传统方案', [], tradY), Report.series('本文方案', [], oursY)],
      '每个场景两根柱；点对点离线等场景量级差异大，建议纵轴取对数或使用双纵轴');
    bar.categories = cats;
    result.figures.push(bar);
    if (this.traditional[1].length > 0) {
      // 时延构成（论文 3.3.2 节的构成分析，分量取值为论文给出的测量值）
      let breakdown: ReportFigure = Report.figure('图 3-7 补充：局域网跨设备场景的时延构成', Report.CHART_STACKED_BAR, '方案', '时延 (ms)',
        [Report.series('连接建立 / 协议栈处理', [], [1.2, 12.0]), Report.series('协议协商 / 链路传输', [], [2.1, 8.0]),
          Report.series('序列化 / 反序列化', [], [1.2, 15.0]), Report.series('网络传输', [], [0, 11.8])],
        '每个方案一根堆叠柱，各段为环节耗时：本文方案 = 软总线协议栈 1.2 / Wi-Fi 6 链路传输 2.1 / 序列化与反序列化 1.2；传统方案 = TCP 连接建立 12.0 / 应用层协议协商 8.0 / 数据序列化 15.0 / 网络传输 11.8（毫秒）');
      breakdown.categories = ['本文方案', '传统方案'];
      result.figures.push(breakdown);
      result.tables.push(Report.table('时延构成分析数据（毫秒）', ['环节', '本文方案', '传统方案'],
        [['连接建立 / 协议栈处理', '1.2（软总线协议栈）', '12.0（TCP 连接建立）'],
          ['协议协商 / 链路传输', '2.1（Wi-Fi 6 链路传输）', '8.0（应用层协议协商）'],
          ['序列化 / 反序列化', '1.2', '15.0'],
          ['网络传输', '—', '11.8'],
          ['合计', '4.5', '46.8']],
        '各环节分量取自论文 3.3.2 节的测量结果，本 App 的仿真未对环节单独计时，仅用于复现构成分析'));
      result.conclusions.push(Report.item('3.3.2 节（时延构成）',
        '从时延构成看，传统方案的主要开销来自连接建立与协议协商环节（合计约 20 毫秒），而分布式软总线通过系统级统一连接将这两项开销压缩到接近零，这是其实现毫秒级控制时延的关键。'));
    }
    result.notes.push('本实验为蒙特卡洛仿真：以各场景的基准往返时延（论文实测均值，可在 App 内修改）为中位数叠加对数正态抖动，网络场景按配置比例叠加竞争尖峰；论文为真实链路实测。');
    // 把最能代表结论的"局域网跨设备场景（本文 / 传统）"放到对照表首位
    if (this.ours[1].length > 0) {
      result.comparisons.unshift(new ReportCompare('局域网跨设备场景时延（本文 / 传统）', '4.5 / 46.8 ms',
        `${Report.f(Stats.mean(this.ours[1]), 1)} / ${Report.f(Stats.mean(this.traditional[1]), 1)} ms`));
    }
    return result;
  }
}
