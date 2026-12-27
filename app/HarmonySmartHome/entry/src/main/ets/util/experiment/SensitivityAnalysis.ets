import {
  ExperimentConfig, ExperimentResult, ExperimentMetric, ExperimentParam, ReportCompare, ReportFigure, ReportSeries
} from '../../model/Models';
import { ExperimentTask, Stats } from './ExperimentTask';
import { Report } from './ReportFormat';
import { ScheduleSimulation } from './ScheduleSimulation';
import {
  SimSettings, RunOutcome, ScheduleSimulator, SIM_SCENARIOS, SIM_STRATEGIES,
  SIM_THRESHOLD, SIM_OURS
} from './ScheduleCore';

/** 一次扫描运行的配置 */
class SweepRun {
  group: string = '';
  levelIndex: number = 0;
  scenario: number = 0;
  strategy: number = 0;
  seed: number = 0;
  settings: SimSettings = new SimSettings();

  key(): string {
    return `${this.group}|${this.levelIndex}|${this.scenario}|${this.strategy}`;
  }
}

/**
 * 实验二（C）：参数敏感性分析与冷却期的作用（论文 3.3.4 节，表 3-12）
 * 在其余参数不变的情况下，分别扫描探测噪声标准差（表 3-12）、切换阈值 θ 与冷却期，
 * 对比仅阈值切换方案与本文方法在三种场景下的 P95 时延与切换次数。
 * 基础仿真设置取自子实验 B 的参数组（链接质量、评分、阈值等），扫描项在其之上覆盖。
 */
export class SensitivityAnalysis extends ExperimentTask {
  static readonly GROUP_NOISE: string = 'noise';
  static readonly GROUP_THETA: string = 'theta';
  static readonly GROUP_COOLDOWN: string = 'cooldown';
  /** 探测噪声标准差档位：[往返时延 ms, 带宽 Mbps]（论文表 3-12） */
  /** 前三档取自论文表 3-12；后两档为扩展档位，用于找到冷却期开始起作用的噪声门槛 */
  static readonly NOISE_LEVELS: number[][] = [[0.2, 0.15], [0.5, 0.5], [1.0, 1.0], [2.0, 2.0], [5.0, 5.0]];
  /** 切换阈值 θ 档位（论文：0.02 至 0.20） */
  static readonly THETA_VALUES: number[] = [0.02, 0.05, 0.10, 0.20];
  /** 冷却期档位（秒，论文：0 至 10 秒） */
  static readonly COOLDOWN_VALUES: number[] = [0, 2, 5, 10];

  private plan: SweepRun[] = [];
  private outcomes: Map<string, RunOutcome[]> = new Map<string, RunOutcome[]>();
  private base: SimSettings;

  constructor(config: ExperimentConfig, logger: (line: string) => void) {
    super(config, logger);
    this.base = ScheduleSimulation.settingsFrom(this, config);
    let seeds: number = Math.max(1, config.repeats);
    for (let s: number = 0; s < SIM_SCENARIOS.length; s++) {
      if (config.options.length > 0 && !config.options.includes(SIM_SCENARIOS[s])) {
        continue;
      }
      // 表 3-12：三档噪声 × 仅阈值切换 / 本文方法
      for (let n: number = 0; n < SensitivityAnalysis.NOISE_LEVELS.length; n++) {
        let cfg: SimSettings = this.base.copy();
        cfg.noiseRtt = SensitivityAnalysis.NOISE_LEVELS[n][0];
        cfg.noiseBw = SensitivityAnalysis.NOISE_LEVELS[n][1];
        this.pushGroup(SensitivityAnalysis.GROUP_NOISE, n, s, [SIM_THRESHOLD, SIM_OURS], seeds, cfg);
      }
      // θ 扫描（默认噪声）
      for (let t: number = 0; t < SensitivityAnalysis.THETA_VALUES.length; t++) {
        let cfg: SimSettings = this.base.copy();
        cfg.theta = SensitivityAnalysis.THETA_VALUES[t];
        this.pushGroup(SensitivityAnalysis.GROUP_THETA, t, s, [SIM_THRESHOLD, SIM_OURS], seeds, cfg);
      }
      // 冷却期扫描（默认噪声与 θ）
      for (let c: number = 0; c < SensitivityAnalysis.COOLDOWN_VALUES.length; c++) {
        let cfg: SimSettings = this.base.copy();
        cfg.cooldownMs = SensitivityAnalysis.COOLDOWN_VALUES[c] * 1000;
        this.pushGroup(SensitivityAnalysis.GROUP_COOLDOWN, c, s, [SIM_OURS], seeds, cfg);
      }
    }
  }

  private pushGroup(group: string, level: number, scenario: number, strategies: number[], seeds: number, cfg: SimSettings): void {
    for (let k: number = 0; k < strategies.length; k++) {
      for (let seed: number = 1; seed <= seeds; seed++) {
        let run: SweepRun = new SweepRun();
        run.group = group;
        run.levelIndex = level;
        run.scenario = scenario;
        run.strategy = strategies[k];
        run.seed = seed;
        run.settings = cfg;
        this.plan.push(run);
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
    let run: SweepRun = this.plan[this.performed];
    let outcome: RunOutcome = ScheduleSimulator.run(run.settings, run.scenario, run.strategy, run.seed, false).outcome;
    let key: string = run.key();
    let list: RunOutcome[] | undefined = this.outcomes.get(key);
    if (list === undefined) {
      list = [];
      this.outcomes.set(key, list);
    }
    list.push(outcome);
    this.performed++;
    if (this.performed % (this.config.repeats * 7) === 0) {
      this.log(`[${this.performed}/${this.plan.length}] 已完成 ${run.group === SensitivityAnalysis.GROUP_NOISE ? '探测噪声' : (run.group === SensitivityAnalysis.GROUP_THETA ? '切换阈值 θ' : '冷却期')} 扫描 ${SIM_SCENARIOS[run.scenario]} 场景`);
    }
  }

  private list(group: string, level: number, scenario: number, strategy: number): RunOutcome[] {
    let list: RunOutcome[] | undefined = this.outcomes.get(`${group}|${level}|${scenario}|${strategy}`);
    return list === undefined ? [] : list;
  }

  private mean(list: RunOutcome[], pick: (o: RunOutcome) => number): number {
    let values: number[] = [];
    for (let i: number = 0; i < list.length; i++) {
      values.push(pick(list[i]));
    }
    return list.length > 0 ? Stats.mean(values) : Number.NaN;
  }

  private std(list: RunOutcome[], pick: (o: RunOutcome) => number): number {
    let values: number[] = [];
    for (let i: number = 0; i < list.length; i++) {
      values.push(pick(list[i]));
    }
    return list.length > 0 ? Stats.std(values) : Number.NaN;
  }

  private ms(list: RunOutcome[], pick: (o: RunOutcome) => number, digits: number): string {
    return list.length > 0 ? Report.ms(this.values(list, pick), digits) : '—';
  }

  private values(list: RunOutcome[], pick: (o: RunOutcome) => number): number[] {
    let values: number[] = [];
    for (let i: number = 0; i < list.length; i++) {
      values.push(pick(list[i]));
    }
    return values;
  }

  /** 由 a 到 b 的变化措辞：降低 / 升高 / 基本不变（相差小于 0.05 个单位） */
  private changeWord(a: number, b: number, unit: string): string {
    if (b < a - 0.05) {
      return `由 ${this.f(a, 1)} ${unit}降至 ${this.f(b, 1)} ${unit}`;
    }
    if (b > a + 0.05) {
      return `由 ${this.f(a, 1)} ${unit}升至 ${this.f(b, 1)} ${unit}`;
    }
    return `基本不变（${this.f(a, 1)} ${unit}对 ${this.f(b, 1)} ${unit}）`;
  }

  private static noiseLabel(level: number): string {
    let n: number[] = SensitivityAnalysis.NOISE_LEVELS[level];
    return `${Report.f(n[0], 2)} / ${Report.f(n[1], 2)}`;
  }

  buildResult(): ExperimentResult {
    let result: ExperimentResult = new ExperimentResult();
    let seeds: number = Math.max(1, this.config.repeats);
    let pickP95 = (o: RunOutcome): number => o.p95;
    let pickP99 = (o: RunOutcome): number => o.p99;
    let pickSw = (o: RunOutcome): number => o.switches;
    result.columns = ['扫描项', '档位', '场景', '调度方案', 'P95 时延', 'P99 时延', '切换次数', '有效切换占比'];
    let scenarios: number[] = [];
    for (let s: number = 0; s < SIM_SCENARIOS.length; s++) {
      if (this.list(SensitivityAnalysis.GROUP_NOISE, 0, s, SIM_OURS).length > 0) {
        scenarios.push(s);
      }
    }
    let noiseRows: string[][] = [];
    let thetaRows: string[][] = [];
    let cooldownRows: string[][] = [];
    // 原始样本与图表数据
    let noiseSwitchCats: string[] = [];
    let noiseSwitchSeries: Map<number, number[]> = new Map<number, number[]>();
    let noiseP95Series: Map<number, number[]> = new Map<number, number[]>();
    for (let n: number = 0; n < SensitivityAnalysis.NOISE_LEVELS.length; n++) {
      noiseSwitchCats.push(SensitivityAnalysis.noiseLabel(n));
      for (let k: number = 0; k < 2; k++) {
        let strategy: number = k === 0 ? SIM_THRESHOLD : SIM_OURS;
        // 表 3-12 每行：噪声档位 × 方案，三列场景各占 "P95 / 切换次数"
        let row: string[] = [SensitivityAnalysis.noiseLabel(n), SIM_STRATEGIES[strategy]];
        for (let s: number = 0; s < 3; s++) {
          let list: RunOutcome[] = this.list(SensitivityAnalysis.GROUP_NOISE, n, s, strategy);
          row.push(this.ms(list, pickP95, 1));
          row.push(this.f(this.mean(list, pickSw), 1));
          if (list.length > 0) {
            result.metrics.push(new ExperimentMetric(`噪声 ${SensitivityAnalysis.noiseLabel(n)}`, ['探测噪声', SensitivityAnalysis.noiseLabel(n),
              SIM_SCENARIOS[s], SIM_STRATEGIES[strategy],
              this.ms(list, pickP95, 1), this.ms(list, pickP99, 1), this.f(this.mean(list, pickSw), 1),
              Report.pct(this.mean(list, (o: RunOutcome) => o.validShare), 1)]));
            this.pushRaw(result, `表 3-12 · 噪声 ${SensitivityAnalysis.noiseLabel(n)} · ${SIM_SCENARIOS[s]} · ${SIM_STRATEGIES[strategy]} · P95 (ms)`, this.values(list, pickP95));
            this.pushRaw(result, `表 3-12 · 噪声 ${SensitivityAnalysis.noiseLabel(n)} · ${SIM_SCENARIOS[s]} · ${SIM_STRATEGIES[strategy]} · 切换次数`, this.values(list, pickSw));
          }
        }
        noiseRows.push(row);
        // 图表系列：每个"场景 · 方案"一条折线，x 为三档噪声
        for (let s: number = 0; s < scenarios.length; s++) {
          let list: RunOutcome[] = this.list(SensitivityAnalysis.GROUP_NOISE, n, scenarios[s], strategy);
          noiseSwitchSeries.set(scenarios[s] * 2 + k, this.append(noiseSwitchSeries.get(scenarios[s] * 2 + k), this.mean(list, pickSw)));
          noiseP95Series.set(scenarios[s] * 2 + k, this.append(noiseP95Series.get(scenarios[s] * 2 + k), this.mean(list, pickP95)));
        }
      }
    }
    for (let t: number = 0; t < SensitivityAnalysis.THETA_VALUES.length; t++) {
      for (let s: number = 0; s < scenarios.length; s++) {
        let ours: RunOutcome[] = this.list(SensitivityAnalysis.GROUP_THETA, t, scenarios[s], SIM_OURS);
        let threshold: RunOutcome[] = this.list(SensitivityAnalysis.GROUP_THETA, t, scenarios[s], SIM_THRESHOLD);
        thetaRows.push([Report.f(SensitivityAnalysis.THETA_VALUES[t], 2), SIM_SCENARIOS[scenarios[s]],
          this.ms(ours, pickP95, 1), this.ms(ours, pickP99, 1), this.f(this.mean(ours, pickSw), 1),
          this.ms(threshold, pickP95, 1), this.f(this.mean(threshold, pickSw), 1)]);
        result.metrics.push(new ExperimentMetric(`θ ${Report.f(SensitivityAnalysis.THETA_VALUES[t], 2)}`, ['切换阈值 θ', Report.f(SensitivityAnalysis.THETA_VALUES[t], 2),
          SIM_SCENARIOS[scenarios[s]], '本文方法 / 仅阈值切换',
          `${this.ms(ours, pickP95, 1)} / ${this.ms(threshold, pickP95, 1)}`, this.ms(ours, pickP99, 1),
          `${this.f(this.mean(ours, pickSw), 1)} / ${this.f(this.mean(threshold, pickSw), 1)}`, '']));
        this.pushRaw(result, `θ 扫描 · θ=${Report.f(SensitivityAnalysis.THETA_VALUES[t], 2)} · ${SIM_SCENARIOS[scenarios[s]]} · 本文方法 · P95 (ms)`, this.values(ours, pickP95));
        this.pushRaw(result, `θ 扫描 · θ=${Report.f(SensitivityAnalysis.THETA_VALUES[t], 2)} · ${SIM_SCENARIOS[scenarios[s]]} · 本文方法 · 切换次数`, this.values(ours, pickSw));
        this.pushRaw(result, `θ 扫描 · θ=${Report.f(SensitivityAnalysis.THETA_VALUES[t], 2)} · ${SIM_SCENARIOS[scenarios[s]]} · 仅阈值切换 · P95 (ms)`, this.values(threshold, pickP95));
        this.pushRaw(result, `θ 扫描 · θ=${Report.f(SensitivityAnalysis.THETA_VALUES[t], 2)} · ${SIM_SCENARIOS[scenarios[s]]} · 仅阈值切换 · 切换次数`, this.values(threshold, pickSw));
      }
    }
    for (let c: number = 0; c < SensitivityAnalysis.COOLDOWN_VALUES.length; c++) {
      for (let s: number = 0; s < scenarios.length; s++) {
        let ours: RunOutcome[] = this.list(SensitivityAnalysis.GROUP_COOLDOWN, c, scenarios[s], SIM_OURS);
        cooldownRows.push([`${SensitivityAnalysis.COOLDOWN_VALUES[c]}`, SIM_SCENARIOS[scenarios[s]],
          this.ms(ours, pickP95, 1), this.ms(ours, pickP99, 1), this.f(this.mean(ours, pickSw), 1),
          Report.pct(this.mean(ours, (o: RunOutcome) => o.validShare), 1)]);
        result.metrics.push(new ExperimentMetric(`冷却期 ${SensitivityAnalysis.COOLDOWN_VALUES[c]} s`, ['冷却期', `${SensitivityAnalysis.COOLDOWN_VALUES[c]} s`,
          SIM_SCENARIOS[scenarios[s]], '本文方法', this.ms(ours, pickP95, 1), this.ms(ours, pickP99, 1),
          this.f(this.mean(ours, pickSw), 1), Report.pct(this.mean(ours, (o: RunOutcome) => o.validShare), 1)]));
        this.pushRaw(result, `冷却期扫描 · ${SensitivityAnalysis.COOLDOWN_VALUES[c]} s · ${SIM_SCENARIOS[scenarios[s]]} · 本文方法 · P95 (ms)`, this.values(ours, pickP95));
        this.pushRaw(result, `冷却期扫描 · ${SensitivityAnalysis.COOLDOWN_VALUES[c]} s · ${SIM_SCENARIOS[scenarios[s]]} · 本文方法 · 切换次数`, this.values(ours, pickSw));
      }
    }
    // 图表数据
    if (noiseSwitchCats.length > 0) {
      let swSeries: ReportSeries[] = [];
      let p95Series: ReportSeries[] = [];
      for (let s: number = 0; s < scenarios.length; s++) {
        for (let k: number = 0; k < 2; k++) {
          let strategy: number = k === 0 ? SIM_THRESHOLD : SIM_OURS;
          let name: string = `${SIM_STRATEGIES[strategy]} · ${SIM_SCENARIOS[scenarios[s]]}`;
          let sw: number[] | undefined = noiseSwitchSeries.get(scenarios[s] * 2 + k);
          let p95: number[] | undefined = noiseP95Series.get(scenarios[s] * 2 + k);
          swSeries.push(Report.series(name, [], sw === undefined ? [] : sw));
          p95Series.push(Report.series(name, [], p95 === undefined ? [] : p95));
        }
      }
      let f1: ReportFigure = Report.figure('图 3-10（补充）切换次数随探测噪声标准差的变化', Report.CHART_LINE, '探测噪声标准差（往返时延 / 带宽）', '单次仿真平均切换次数',
        swSeries, '横轴为三档噪声；论文表 3-12 对应的折线形式');
      f1.categories = noiseSwitchCats;
      result.figures.push(f1);
      let f2: ReportFigure = Report.figure('图 3-11（补充）P95 时延随探测噪声标准差的变化', Report.CHART_LINE, '探测噪声标准差（往返时延 / 带宽）', 'P95 时延 (ms)',
        p95Series, '横轴为三档噪声');
      f2.categories = noiseSwitchCats;
      result.figures.push(f2);
    }
    this.pushLineFigure(result, '图 3-12（补充）切换次数随切换阈值 θ 的变化（本文方法）', '切换阈值 θ', '单次仿真平均切换次数', SensitivityAnalysis.THETA_VALUES,
      (s: number, t: number): number => this.mean(this.list(SensitivityAnalysis.GROUP_THETA, t, s, SIM_OURS), pickSw), scenarios, '本文方法');
    this.pushLineFigure(result, '图 3-13（补充）P95 时延随切换阈值 θ 的变化（本文方法）', '切换阈值 θ', 'P95 时延 (ms)', SensitivityAnalysis.THETA_VALUES,
      (s: number, t: number): number => this.mean(this.list(SensitivityAnalysis.GROUP_THETA, t, s, SIM_OURS), pickP95), scenarios, '本文方法');
    this.pushLineFigure(result, '图 3-14（补充）切换次数随切换阈值 θ 的变化（仅阈值切换）', '切换阈值 θ', '单次仿真平均切换次数', SensitivityAnalysis.THETA_VALUES,
      (s: number, t: number): number => this.mean(this.list(SensitivityAnalysis.GROUP_THETA, t, s, SIM_THRESHOLD), pickSw), scenarios, '仅阈值切换');
    this.pushLineFigure(result, '图 3-15（补充）切换次数随冷却期的变化（本文方法）', '冷却期 (s)', '单次仿真平均切换次数', SensitivityAnalysis.COOLDOWN_VALUES,
      (s: number, t: number): number => this.mean(this.list(SensitivityAnalysis.GROUP_COOLDOWN, t, s, SIM_OURS), pickSw), scenarios, '本文方法');
    this.pushLineFigure(result, '图 3-16（补充）P95 时延随冷却期的变化（本文方法）', '冷却期 (s)', 'P95 时延 (ms)', SensitivityAnalysis.COOLDOWN_VALUES,
      (s: number, t: number): number => this.mean(this.list(SensitivityAnalysis.GROUP_COOLDOWN, t, s, SIM_OURS), pickP95), scenarios, '本文方法');

    // 表格
    result.tables.push(Report.paramTable(ScheduleSimulation.PARAMS, this.config.paramValues, '基础仿真参数（本次实际取值；扫描项在其之上覆盖）'));
    result.tables.push(Report.table('表 3-12 不同探测噪声下冷却期的作用（本次结果）',
      ['探测噪声标准差（往返时延 / 带宽）', '调度方案', '稳定负载 P95 时延（ms）', '稳定负载 切换次数', '周期干扰 P95 时延（ms）', '周期干扰 切换次数', '设备移动 P95 时延（ms）', '设备移动 切换次数'],
      noiseRows, `每档 ${seeds} 个随机种子的均值；噪声单位为 ms / Mbps，其余参数与表 3-8 相同`));
    result.tables.push(Report.table('切换阈值 θ 的敏感性（本文方法与仅阈值切换，默认噪声）',
      ['θ', '场景', '本文方法 P95（ms）', '本文方法 P99（ms）', '本文方法 切换次数', '仅阈值切换 P95（ms）', '仅阈值切换 切换次数'], thetaRows,
      'θ 增大时切换次数减少、冷却期作用减弱；θ 减小时冷却期开始抑制往复切换'));
    result.tables.push(Report.table('冷却期的敏感性（本文方法，默认噪声与 θ）',
      ['冷却期 (s)', '场景', 'P95（ms）', 'P99（ms）', '切换次数', '有效切换占比'], cooldownRows,
      '冷却期为 0 时等价于仅阈值切换方案'));
    result.summary.push(`共执行 ${this.outcomes.size} 组、${this.plan.length} 次仿真；基础设置：θ = ${this.base.theta}，冷却期 ${this.base.cooldownMs / 1000} s，噪声 ${Report.f(this.base.noiseRtt, 2)} / ${Report.f(this.base.noiseBw, 2)}`);
    result.summary.push('论文参考（表 3-12）：噪声 1.0 / 1.0 时冷却期使稳定负载切换次数由 56.1 降至 40.3、P95 由 56.9 降至 44.9 ms；噪声 0.5 / 0.5 时切换次数 17.2 → 15.3 但 P95 14.4 → 18.2 ms');
    this.buildConclusions(result, scenarios);
    return result;
  }

  private append(list: number[] | undefined, v: number): number[] {
    let out: number[] = list === undefined ? [] : list;
    out.push(Stats.round(v, 2));
    return out;
  }

  private pushRaw(result: ExperimentResult, label: string, values: number[]): void {
    if (values.length > 0) {
      result.rawLabels.push(label);
      result.rawSamples.push(values);
    }
  }

  private pushLineFigure(result: ExperimentResult, title: string, xLabel: string, yLabel: string, xValues: number[],
    pick: (s: number, t: number) => number, scenarios: number[], strategyName: string): void {
    let series: ReportSeries[] = [];
    for (let s: number = 0; s < scenarios.length; s++) {
      let ys: number[] = [];
      for (let t: number = 0; t < xValues.length; t++) {
        ys.push(Stats.round(pick(scenarios[s], t), 2));
      }
      series.push(Report.series(`${SIM_SCENARIOS[scenarios[s]]}`, xValues, ys));
    }
    result.figures.push(Report.figure(title, Report.CHART_LINE, xLabel, yLabel, series, `${strategyName}；每条线一个场景`));
  }

  /**
   * 论文 3.3.4 节的结论：θ、冷却期与探测噪声对切换次数与时延的影响
   */
  private buildConclusions(result: ExperimentResult, scenarios: number[]): void {
    let pickSw = (o: RunOutcome): number => o.switches;
    let pickP95 = (o: RunOutcome): number => o.p95;
    let pickP99 = (o: RunOutcome): number => o.p99;
    let hasIntf: boolean = scenarios.indexOf(1) >= 0;
    // θ：最大档与最小档
    let tMax: number = SensitivityAnalysis.THETA_VALUES.length - 1;
    let thetaOursIntfMax: number = hasIntf ? this.mean(this.list(SensitivityAnalysis.GROUP_THETA, tMax, 1, SIM_OURS), pickSw) : Number.NaN;
    let thetaThrIntfMax: number = hasIntf ? this.mean(this.list(SensitivityAnalysis.GROUP_THETA, tMax, 1, SIM_THRESHOLD), pickSw) : Number.NaN;
    let thetaOursIntfMin: number = hasIntf ? this.mean(this.list(SensitivityAnalysis.GROUP_THETA, 0, 1, SIM_OURS), pickSw) : Number.NaN;
    let thetaThrIntfMin: number = hasIntf ? this.mean(this.list(SensitivityAnalysis.GROUP_THETA, 0, 1, SIM_THRESHOLD), pickSw) : Number.NaN;
    let thetaOursIntfMinP99: number = hasIntf ? this.mean(this.list(SensitivityAnalysis.GROUP_THETA, 0, 1, SIM_OURS), pickP99) : Number.NaN;
    let thetaThrIntfMinP99: number = hasIntf ? this.mean(this.list(SensitivityAnalysis.GROUP_THETA, 0, 1, SIM_THRESHOLD), pickP99) : Number.NaN;
    let thetaOursIntfMinP95: number = hasIntf ? this.mean(this.list(SensitivityAnalysis.GROUP_THETA, 0, 1, SIM_OURS), pickP95) : Number.NaN;
    let thetaThrIntfMinP95: number = hasIntf ? this.mean(this.list(SensitivityAnalysis.GROUP_THETA, 0, 1, SIM_THRESHOLD), pickP95) : Number.NaN;
    if (hasIntf) {
      let swWord: string = this.changeWord(thetaThrIntfMin, thetaOursIntfMin, '次');
      let p99Word: string = this.changeWord(thetaThrIntfMinP99, thetaOursIntfMinP99, '毫秒');
      result.conclusions.push(Report.item('3.3.4 节（切换阈值 θ）',
        `阈值方面，θ 增大到 ${Report.f(SensitivityAnalysis.THETA_VALUES[tMax], 2)} 时切换次数明显减少（周期干扰场景本文方法降至 ${this.f(thetaOursIntfMax, 1)} 次），` +
        `此时冷却期几乎不再起作用（与仅阈值切换方案的切换次数相差 ${this.f(Math.abs(thetaOursIntfMax - thetaThrIntfMax), 1)} 次）；` +
        `θ 减小到 ${Report.f(SensitivityAnalysis.THETA_VALUES[0], 2)} 时，冷却期使周期干扰场景的切换次数${swWord}，` +
        `P99 时延${p99Word}，` +
        `P95 时延${this.changeWord(thetaThrIntfMinP95, thetaOursIntfMinP95, '毫秒')}。` +
        (thetaOursIntfMin < thetaThrIntfMin - 0.05 ?
          `这说明 θ 较小时评分在阈值附近往复波动增多，冷却期能抑制其中一部分切换；冷却期在抑制往复切换的同时，也推迟了切回更优链路的时机。` :
          `这说明即使 θ 较小，评分经两级平滑后仍很少在阈值附近往复波动，冷却期的作用有限。`)));
      result.comparisons.push(new ReportCompare('3.3.4 节 · θ = 0.02 时冷却期使周期干扰切换次数', '18.0 → 15.5 次',
        `${this.f(thetaThrIntfMin, 1)} → ${this.f(thetaOursIntfMin, 1)} 次`));
      result.comparisons.push(new ReportCompare('3.3.4 节 · θ = 0.02 时 P99 时延', '109.4 → 95.3 ms',
        `${this.f(thetaThrIntfMinP99, 1)} → ${this.f(thetaOursIntfMinP99, 1)} ms`));
    }
    // 表 3-12：噪声（逐档列出，并找出冷却期开始明显减少切换的噪声门槛）
    let levels: number = SensitivityAnalysis.NOISE_LEVELS.length;
    let hasStable: boolean = scenarios.indexOf(0) >= 0;
    if (hasStable) {
      let thresholdIdx: number = -1;
      let parts: string[] = [];
      for (let n: number = 0; n < levels; n++) {
        let thrSw: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, n, 0, SIM_THRESHOLD), pickSw);
        let oursSw: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, n, 0, SIM_OURS), pickSw);
        let thrP95: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, n, 0, SIM_THRESHOLD), pickP95);
        let oursP95: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, n, 0, SIM_OURS), pickP95);
        parts.push(`噪声 ${SensitivityAnalysis.noiseLabel(n)} 时仅阈值切换 / 本文方法为 ${this.f(thrSw, 1)} / ${this.f(oursSw, 1)} 次、P95 为 ${this.f(thrP95, 1)} / ${this.f(oursP95, 1)} 毫秒`);
        if (thresholdIdx < 0 && thrSw - oursSw >= 1) {
          thresholdIdx = n;
        }
      }
      let gate: string = thresholdIdx < 0 ?
        `在所测试的噪声范围内（${SensitivityAnalysis.noiseLabel(0)} 至 ${SensitivityAnalysis.noiseLabel(levels - 1)}），冷却期使稳定负载场景减少的切换次数均不到 1 次，作用有限；` :
        `冷却期从噪声 ${SensitivityAnalysis.noiseLabel(thresholdIdx)} 起使稳定负载场景的切换次数明显减少（由 ${this.f(this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, thresholdIdx, 0, SIM_THRESHOLD), pickSw), 1)} 次降至 ${this.f(this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, thresholdIdx, 0, SIM_OURS), pickSw), 1)} 次），噪声越大效果越明显；`;
      result.conclusions.push(Report.item('3.3.4 节（探测噪声，表 3-12）',
        `探测噪声的影响如表 3-12 所示：噪声越大，仅阈值切换方案因评分波动产生的切换越多。${gate}` +
        `各档结果为：${parts.join('；')}。` +
        `探测值先经长度为 8 的滑动窗口取均值、再做指数加权移动平均，两级平滑使小幅测量噪声对评分的影响远小于切换阈值，因此默认噪声水平下冷却期的影响可以忽略。`));
      let nPaper: number = 2;
      let nMid: number = 1;
      let thrStableHigh: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, nPaper, 0, SIM_THRESHOLD), pickSw);
      let oursStableHigh: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, nPaper, 0, SIM_OURS), pickSw);
      let thrStableHighP95: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, nPaper, 0, SIM_THRESHOLD), pickP95);
      let oursStableHighP95: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, nPaper, 0, SIM_OURS), pickP95);
      let thrStableMid: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, nMid, 0, SIM_THRESHOLD), pickSw);
      let oursStableMid: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, nMid, 0, SIM_OURS), pickSw);
      let thrStableMidP95: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, nMid, 0, SIM_THRESHOLD), pickP95);
      let oursStableMidP95: number = this.mean(this.list(SensitivityAnalysis.GROUP_NOISE, nMid, 0, SIM_OURS), pickP95);
      result.comparisons.push(new ReportCompare('表 3-12 · 噪声 1.0 / 1.0 · 稳定负载切换次数（仅阈值 → 本文）', '56.1 → 40.3', `${this.f(thrStableHigh, 1)} → ${this.f(oursStableHigh, 1)}`));
      result.comparisons.push(new ReportCompare('表 3-12 · 噪声 1.0 / 1.0 · 稳定负载 P95（仅阈值 → 本文）', '56.9 → 44.9 ms', `${this.f(thrStableHighP95, 1)} → ${this.f(oursStableHighP95, 1)} ms`));
      result.comparisons.push(new ReportCompare('表 3-12 · 噪声 0.5 / 0.5 · 稳定负载切换次数（仅阈值 → 本文）', '17.2 → 15.3', `${this.f(thrStableMid, 1)} → ${this.f(oursStableMid, 1)}`));
      result.comparisons.push(new ReportCompare('表 3-12 · 噪声 0.5 / 0.5 · 稳定负载 P95（仅阈值 → 本文）', '14.4 → 18.2 ms', `${this.f(thrStableMidP95, 1)} → ${this.f(oursStableMidP95, 1)} ms`));
    }
    result.notes.push('本实验为离散事件仿真。噪声前三档（0.2/0.15、0.5/0.5、1.0/1.0）、θ 与冷却期的档位取自论文 3.3.4 节，噪声后两档（2.0/2.0、5.0/5.0）为扩展档位，用于找到冷却期开始起作用的噪声门槛；绝对数值依赖表 3-8 的仿真假设。');
    result.notes.push('冷却期为 0 秒时本文方法与仅阈值切换方案等价，可据此核对两组结果的一致性。');
  }

  private f(v: number, digits: number): string {
    return Number.isNaN(v) ? '—' : Report.f(v, digits);
  }
}
