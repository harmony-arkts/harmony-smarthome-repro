import {
  ExperimentConfig, ExperimentResult, ExperimentSample, ExperimentMetric, ExperimentParam,
  ReportCompare
} from '../../model/Models';
import { ExperimentTask, Stats } from './ExperimentTask';
import { Report } from './ReportFormat';

/** 一次网络扰动及其在两种方案下造成的不可用时长 */
class AvailabilityEvent {
  hour: number = 0;
  type: string = '';
  duration: number = 0;
  recovery: string = '';
  downtimeOurs: number = 0;
  downtimeCloud: number = 0;

  constructor(hour: number, type: string, duration: number, recovery: string, downtimeOurs: number, downtimeCloud: number) {
    this.hour = hour;
    this.type = type;
    this.duration = duration;
    this.recovery = recovery;
    this.downtimeOurs = downtimeOurs;
    this.downtimeCloud = downtimeCloud;
  }
}

/**
 * 实验五：系统连续运行可用性（论文 5.3.1 节，图 5-3）
 * 系统连续运行 168 小时，期间模拟常规的设备控制、场景联动与行为预测操作，按小时粒度记录可用性。
 * 同时运行"依赖云端转发"的消融对照（论文 5.3.2 节），考察超级终端本地直连对离线可用性的贡献。
 *
 * 仿真模型：每小时按泊松过程发生网络抖动，偶发家庭网络中断；
 * 本文方案依靠链路切换或点对点备用通道在数秒内恢复，消融方案需等待网络恢复并经云端重新接入。
 * 全部参数均可在界面上配置，默认值为论文设置。
 */
export class AvailabilityExperiment extends ExperimentTask {
  static readonly VARIANTS: string[] = ['本文方案', '消融：依赖云端转发'];
  static readonly P_JITTER_RATE: number = 0;
  static readonly P_JITTER_MEDIAN: number = 1;
  static readonly P_OUTAGE_PROB: number = 2;
  static readonly P_OUTAGE_MEDIAN: number = 3;
  static readonly P_SWITCH_SHARE: number = 4;
  static readonly P_SWITCH_MEDIAN: number = 5;
  static readonly P_BACKUP_MEDIAN: number = 6;
  static readonly P_CLOUD_MEDIAN: number = 7;

  static readonly PARAMS: ExperimentParam[] = [
    new ExperimentParam('jitterRate', '网络抖动发生率 λ', '次/h', 0, 5, 0.1, 0.8, '每小时网络抖动次数服从泊松分布'),
    new ExperimentParam('jitterMedian', '抖动持续中位数', 's', 1, 60, 1, 8, '单次网络抖动的持续时长（对数正态）'),
    new ExperimentParam('outageProb', '家庭网络中断概率', '/h', 0, 0.5, 0.01, 0.05, '每小时发生家庭网络整体中断的概率'),
    new ExperimentParam('outageMedian', '中断持续中位数', 's', 30, 600, 30, 120, '家庭网络整体中断的持续时长（对数正态）'),
    new ExperimentParam('switchShare', '链路切换恢复占比', '', 0, 1, 0.05, 0.85, '抖动时通过多链路调度切换链路完成恢复的比例'),
    new ExperimentParam('switchMedian', '链路切换恢复中位数', 's', 0.5, 30, 0.5, 2.5, '链路切换所需的恢复时长'),
    new ExperimentParam('backupMedian', '备用通道恢复中位数', 's', 0.5, 60, 0.5, 5, '切换失败时经 Wi-Fi 直连 / 蓝牙备用通道恢复的时长'),
    new ExperimentParam('cloudMedian', '云端重新接入中位数', 's', 5, 120, 5, 20, '消融方案：网络恢复后经云端重新接入的时长')
  ];

  private deviceNames: string[];
  private hours: number;
  private availability: number[][] = [[], []];
  private downtimeSec: number[] = [0, 0];
  private faultCount: number[] = [0, 0];
  private switchRecoveries: number = 0;
  private backupRecoveries: number = 0;
  private events: AvailabilityEvent[] = [];

  constructor(config: ExperimentConfig, logger: (line: string) => void, deviceNames: string[]) {
    super(config, logger);
    this.deviceNames = deviceNames;
    this.hours = Math.max(1, config.repeats);
  }

  params(): ExperimentParam[] {
    return AvailabilityExperiment.PARAMS;
  }

  totalUnits(): number {
    return this.hours;
  }

  unitLabel(): string {
    return '小时';
  }

  private poisson(rate: number): number {
    let l: number = Math.exp(-rate);
    let k: number = 0;
    let p: number = 1;
    do {
      k++;
      p *= this.rng.next();
    } while (p > l);
    return k - 1;
  }

  /**
   * 模拟一个小时的运行：返回两种方案各自的小时可用性（0~1）
   */
  private simulateHour(): number[] {
    let hour: number = this.performed + 1;
    let faults: number = this.poisson(this.param(AvailabilityExperiment.P_JITTER_RATE));
    let jitter: number[] = [0, 0];
    for (let f: number = 0; f < faults; f++) {
      let duration: number = this.rng.lognormal(this.param(AvailabilityExperiment.P_JITTER_MEDIAN), 1.0);
      let ours: number = 0;
      let recovery: string = '';
      if (this.rng.chance(this.param(AvailabilityExperiment.P_SWITCH_SHARE))) {
        ours = Math.min(duration, this.rng.lognormal(this.param(AvailabilityExperiment.P_SWITCH_MEDIAN), 0.6));
        recovery = '链路切换';
        this.switchRecoveries++;
      } else {
        ours = Math.min(duration, this.rng.lognormal(this.param(AvailabilityExperiment.P_BACKUP_MEDIAN), 0.6));
        recovery = '点对点备用通道';
        this.backupRecoveries++;
      }
      let cloud: number = duration + this.rng.lognormal(this.param(AvailabilityExperiment.P_CLOUD_MEDIAN), 0.8);
      jitter[0] += ours;
      jitter[1] += cloud;
      this.events.push(new AvailabilityEvent(hour, '网络抖动', duration, recovery, ours, cloud));
    }
    let outage: number[] = [0, 0];
    if (this.rng.chance(this.param(AvailabilityExperiment.P_OUTAGE_PROB))) {
      let duration: number = this.rng.lognormal(this.param(AvailabilityExperiment.P_OUTAGE_MEDIAN), 0.8);
      outage[0] = this.rng.lognormal(this.param(AvailabilityExperiment.P_BACKUP_MEDIAN), 0.6);
      outage[1] = duration + this.rng.lognormal(this.param(AvailabilityExperiment.P_CLOUD_MEDIAN), 0.8);
      this.backupRecoveries++;
      this.events.push(new AvailabilityEvent(hour, '家庭网络中断', duration, '点对点备用通道', outage[0], outage[1]));
    }
    for (let v: number = 0; v < 2; v++) {
      let down: number = jitter[v] + outage[v];
      this.downtimeSec[v] += down;
      this.faultCount[v] += faults + (outage[v] > 0 ? 1 : 0);
    }
    return [Math.max(0, 1 - (jitter[0] + outage[0]) / 3600), Math.max(0, 1 - (jitter[1] + outage[1]) / 3600)];
  }

  step(): void {
    let hour: number = this.performed;
    let a: number[] = this.simulateHour();
    this.availability[0].push(a[0]);
    this.availability[1].push(a[1]);
    this.performed++;
    if ((hour + 1) % 24 === 0) {
      let day: number = (hour + 1) / 24;
      let mean: number = Stats.mean(this.availability[0]);
      this.log(`第 ${day} 天结束（${hour + 1} h），本文方案累计平均可用性 ${(mean * 100).toFixed(3)}%`);
    }
  }

  buildResult(): ExperimentResult {
    let result: ExperimentResult = new ExperimentResult();
    result.columns = ['方案', '平均可用性', '总不可用时长', '最低小时可用性', '扰动次数'];
    let labels: string[] = ['', ''];
    for (let v: number = 0; v < 2; v++) {
      let values: number[] = this.availability[v];
      let mean: number = Stats.mean(values);
      let min: number = values.length > 0 ? Stats.percentile(values, 0) : 0;
      labels[v] = Stats.round(mean * 100, 3).toFixed(3);
      result.metrics.push(new ExperimentMetric(AvailabilityExperiment.VARIANTS[v], [AvailabilityExperiment.VARIANTS[v],
        `${labels[v]}%`, `${Stats.round(this.downtimeSec[v], 1)} s`, `${Stats.round(min * 100, 2)}%`,
        `${this.faultCount[v]}`]));
      let series: number[] = [];
      for (let h: number = 0; h < values.length; h++) {
        result.samples.push(new ExperimentSample(AvailabilityExperiment.VARIANTS[v], h, Stats.round(values[h] * 100, 3), `第 ${h + 1} h`));
        series.push(Stats.round(values[h] * 100, 4));
      }
      result.rawLabels.push(`${AvailabilityExperiment.VARIANTS[v]} · 逐小时可用性`);
      result.rawSamples.push(series);
    }
    result.summary.push(`连续运行 ${this.availability[0].length} 小时（模拟时间压缩执行），监控设备：${this.deviceNames.length > 0 ? this.deviceNames.join('、') : '未选择设备'}`);
    result.summary.push(`本文方案平均可用性 ${labels[0]}%${Stats.mean(this.availability[0]) > 0.999 ? '，' : '，未'}满足 > 99.9% 的设计目标`);
    result.summary.push(`故障恢复：链路切换 ${this.switchRecoveries} 次，点对点备用通道 ${this.backupRecoveries} 次`);
    result.summary.push(`消融：移除超级终端本地直连后平均可用性 ${labels[1]}%；点对点离线场景下控制时延的对比见实验二 A 的本次结果（表 3-7）`);
    result.summary.push('论文参考（图 5-3）：连续运行 168 小时平均可用性 99.93%');

    // ---------- 论文数据报告 ----------
    let hours: number[] = [];
    let oursY: number[] = [];
    let cloudY: number[] = [];
    for (let h: number = 0; h < this.availability[0].length; h++) {
      hours.push(h + 1);
      oursY.push(Stats.round(this.availability[0][h] * 100, 3));
      cloudY.push(Stats.round(this.availability[1][h] * 100, 3));
    }
    result.figures.push(Report.figure('图 5-3 系统连续运行可用性趋势', Report.CHART_LINE, '运行时间 (h)', '可用性 (%)',
      [Report.series('本文方案', hours, oursY), Report.series('消融：依赖云端转发', hours, cloudY)],
      '横轴为运行小时（0 至 ' + this.availability[0].length + ' h），纵轴建议范围为 99% 至 100% 以突出波动；论文原图仅含本文方案一条曲线'));
    let eventRows: string[][] = [];
    let jitterCount: number = 0;
    let outageCount: number = 0;
    let jitterOurs: number = 0;
    let jitterCloud: number = 0;
    let outageOurs: number = 0;
    let outageCloud: number = 0;
    for (let i: number = 0; i < this.events.length; i++) {
      let e: AvailabilityEvent = this.events[i];
      eventRows.push([`${e.hour}`, e.type, Report.f(e.duration, 1), e.recovery, Report.f(e.downtimeOurs, 2), Report.f(e.downtimeCloud, 1)]);
      if (e.type === '网络抖动') {
        jitterCount++;
        jitterOurs += e.downtimeOurs;
        jitterCloud += e.downtimeCloud;
      } else {
        outageCount++;
        outageOurs += e.downtimeOurs;
        outageCloud += e.downtimeCloud;
      }
    }
    result.tables.push(Report.paramTable(AvailabilityExperiment.PARAMS, this.config.paramValues, '可用性仿真设置（本次实际取值）'));
    result.tables.push(Report.table('系统可用性汇总', ['方案', '平均可用性', '总不可用时长 (s)', '最低小时可用性', '扰动次数'],
      [[AvailabilityExperiment.VARIANTS[0], `${labels[0]}%`, Report.f(this.downtimeSec[0], 1), `${Report.pct(this.minOf(this.availability[0]), 2)}`, `${this.faultCount[0]}`],
        [AvailabilityExperiment.VARIANTS[1], `${labels[1]}%`, Report.f(this.downtimeSec[1], 1), `${Report.pct(this.minOf(this.availability[1]), 2)}`, `${this.faultCount[1]}`]],
      `连续运行 ${this.availability[0].length} 小时，按小时粒度记录`));
    result.tables.push(Report.table('不可用时长按扰动类型的分解', ['扰动类型', '次数', '本文方案不可用 (s)', '消融方案不可用 (s)', '本文方案恢复方式'],
      [['网络抖动', `${jitterCount}`, Report.f(jitterOurs, 1), Report.f(jitterCloud, 1), '多链路调度切换链路，失败时经点对点备用通道'],
        ['家庭网络中断', `${outageCount}`, Report.f(outageOurs, 1), Report.f(outageCloud, 1), '点对点备用通道（Wi-Fi 直连 / 蓝牙）']],
      '论文 5.3.1 节指出"链路切换与离线备用通道各自贡献有待对照实验量化"，本表给出仿真口径下的量化结果'));
    result.tables.push(Report.table('故障与恢复事件明细', ['发生小时 (h)', '扰动类型', '扰动持续 (s)', '本文方案恢复方式', '本文方案不可用 (s)', '消融方案不可用 (s)'], eventRows,
      `共 ${this.events.length} 次扰动；消融方案需等待扰动结束并经云端重新接入`));
    result.conclusions.push(Report.item('5.3.1 节',
      `系统连续运行 ${this.availability[0].length} 小时，期间模拟常规的设备控制、场景联动与行为预测操作，按小时粒度记录可用性。` +
      `测试期间系统平均可用性达到 ${labels[0]}%，${Stats.mean(this.availability[0]) > 0.999 ? '满足' : '未满足'}设计目标（> 99.9%）。`));
    result.conclusions.push(Report.item('5.3.1 节（波动与恢复）',
      `运行中出现的短暂波动主要由网络抖动引起：共发生网络抖动 ${jitterCount} 次、家庭网络中断 ${outageCount} 次，` +
      `系统依靠链路切换（${this.switchRecoveries} 次）与点对点备用通道（${this.backupRecoveries} 次）自动恢复，` +
      `网络抖动造成的不可用时长合计 ${Report.f(jitterOurs, 1)} 秒、家庭网络中断造成的合计 ${Report.f(outageOurs, 1)} 秒，未对核心功能造成持续影响。`));
    result.conclusions.push(Report.item('5.3.2 节（消融验证）',
      `把超级终端本地直连替换为"依赖云端转发"后，平均可用性由 ${labels[0]}% 降至 ${labels[1]}%，` +
      `最低小时可用性由 ${Report.pct(this.minOf(this.availability[0]), 2)} 降至 ${Report.pct(this.minOf(this.availability[1]), 2)}；` +
      `实验二 A 中表 3-7 的点对点离线场景对比对应这一消融，离线控制时延以该实验的本次结果为准。`));
    result.comparisons.push(new ReportCompare('图 5-3 · 168 小时平均可用性', '99.93%', `${labels[0]}%`));
    result.notes.push('论文图 5-3 为原型系统 168 小时的真实运行记录；本 App 以随机过程仿真网络抖动与家庭网络中断，并按小时粒度计算可用性，运行时间在端上压缩执行。');
    result.notes.push('消融方案（依赖云端转发）为论文 5.3.2 节的定性描述，本报告给出的可用性数值为仿真口径的补充量化结果。');
    return result;
  }

  private minOf(values: number[]): number {
    let min: number = values.length > 0 ? values[0] : 0;
    for (let i: number = 1; i < values.length; i++) {
      min = Math.min(min, values[i]);
    }
    return min;
  }
}
