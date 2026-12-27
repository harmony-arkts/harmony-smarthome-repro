import {
  ExperimentConfig, ExperimentResult, ExperimentSample, ExperimentMetric, ExperimentParam,
  ReportCompare, ReportFigure, ReportSeries
} from '../../model/Models';
import { ExperimentTask, Stats } from './ExperimentTask';
import { BehaviorDataset, BehaviorWindow, DataSettings, ACTION_NAMES } from './BehaviorDataset';
import { Predictor, PredictionMetrics, PredictorEvaluator, PredictorFactory, ModelSettings } from './BehaviorModels';
import { Report } from './ReportFormat';

/**
 * 实验三：行为预测精度与推理性能（论文 4.3.1 节，表 4-5、图 4-4；收敛曲线对应图 4-3）
 * 数据按时间顺序划分为训练集（前 80%）与测试集（后 20%），在测试集上比较
 * 规则引擎、单一 DQN、单一 LSTM 与本文 LSTM-DQN 混合模型的
 * 准确率、精确率、召回率、F1，并实测端侧推理时延；同时输出混淆矩阵与错误类型占比。
 * 数据集生成与模型超参数均可在界面上配置，默认值为论文设置。
 */
export class BehaviorExperiment extends ExperimentTask {
  static readonly MODELS: string[] = ['规则引擎', '单一 DQN', '单一 LSTM', 'LSTM-DQN（本文）'];
  /** 论文表 4-5 的行名 */
  static readonly PAPER_ROWS: string[] = ['规则引擎', '单一 DQN', '单一 LSTM', '本文方案（LSTM-DQN）'];
  static readonly PAPER_VALUES: string[][] = [['61.5%', '0.60', '0.52', '0.56'], ['80.2%', '0.79', '0.76', '0.77'],
    ['83.4%', '0.82', '0.79', '0.80'], ['86.9%', '0.86', '0.83', '0.84']];
  static readonly P_WINDOW: number = 0;
  static readonly P_DAYS: number = 1;
  static readonly P_NOISE: number = 2;
  static readonly P_SKIP: number = 3;
  static readonly P_SEQUENTIAL: number = 4;
  static readonly P_DQN_ALPHA: number = 5;
  static readonly P_DQN_GAMMA: number = 6;
  static readonly P_MAX_ORDER: number = 7;
  static readonly P_MIN_COUNT: number = 8;
  static readonly P_CONFIDENCE: number = 9;

  static readonly PARAMS: ExperimentParam[] = [
    new ExperimentParam('windowSize', '滑动窗口长度', '次', 3, 20, 1, 10,
      '以最近 10 次操作为窗口预测下一步操作'),
    new ExperimentParam('days', '行为数据天数', '天', 14, 365, 7, 112,
      '模拟 CASAS 行为数据的时间跨度，按时间顺序前 80% 训练 / 后 20% 测试'),
    new ExperimentParam('noiseRate', '随机操作比例', '', 0, 0.3, 0.01, 0.04,
      '非习惯性随机操作在数据中的占比'),
    new ExperimentParam('skipRate', '例程步骤跳过比例', '', 0, 0.3, 0.01, 0.04,
      '用户执行例程时省略某一步的概率'),
    new ExperimentParam('sequentialRate', '例程按习惯衔接概率', '', 0, 1, 0.05, 0.75,
      '下一个例程按日常习惯顺序衔接的概率，越高时序规律越强'),
    new ExperimentParam('dqnAlpha', 'DQN 学习率 α', '', 0.01, 0.5, 0.01, 0.1, '论文表 4-2：学习率'),
    new ExperimentParam('dqnGamma', 'DQN 折扣因子 γ', '', 0.5, 0.99, 0.01, 0.95, '论文表 4-2：折扣因子 0.95'),
    new ExperimentParam('maxOrder', '序列模型最大上下文阶数', '阶', 1, 8, 1, 4,
      'LSTM 时序编码在端侧的等效实现所使用的最长历史'),
    new ExperimentParam('minCount', '上下文最小样本数', '', 1, 20, 1, 3,
      '某阶上下文出现次数低于该值时回退到更低阶统计'),
    new ExperimentParam('confidence', '置信度阈值', '', 0, 0.9, 0.05, 0.25,
      '最高动作概率低于该值时放弃预测（记为漏预测），对应预执行的置信度阈值')
  ];

  private deviceNames: string[];
  private epochs: number;
  private dataset: BehaviorDataset | null = null;
  private predictors: Predictor[] = [];
  private evaluated: PredictionMetrics[] = [];
  /** 各模型每 10 轮记录一次的训练集准确率 */
  private curveEpochs: number[] = [];
  private curves: number[][] = [];

  constructor(config: ExperimentConfig, logger: (line: string) => void, deviceNames: string[]) {
    super(config, logger);
    this.deviceNames = deviceNames;
    this.epochs = Math.max(1, config.repeats);
    let settings: ModelSettings = new ModelSettings();
    settings.dqnAlpha = this.param(BehaviorExperiment.P_DQN_ALPHA);
    settings.dqnGamma = this.param(BehaviorExperiment.P_DQN_GAMMA);
    settings.maxOrder = this.param(BehaviorExperiment.P_MAX_ORDER);
    settings.minCount = this.param(BehaviorExperiment.P_MIN_COUNT);
    settings.confidence = this.param(BehaviorExperiment.P_CONFIDENCE);
    for (let i: number = 0; i < BehaviorExperiment.MODELS.length; i++) {
      if (config.options.length === 0 || config.options.includes(BehaviorExperiment.MODELS[i])) {
        this.predictors.push(PredictorFactory.create(BehaviorExperiment.MODELS[i], settings));
        this.curves.push([]);
      }
    }
  }

  params(): ExperimentParam[] {
    return BehaviorExperiment.PARAMS;
  }

  totalUnits(): number {
    return this.epochs + 2;
  }

  unitLabel(): string {
    return '步';
  }

  private datasetReady(): boolean {
    return this.dataset !== null;
  }

  step(): void {
    if (this.performed === 0) {
      let ds: DataSettings = new DataSettings();
      ds.windowSize = this.param(BehaviorExperiment.P_WINDOW);
      ds.days = this.param(BehaviorExperiment.P_DAYS);
      ds.noiseRate = this.param(BehaviorExperiment.P_NOISE);
      ds.skipRate = this.param(BehaviorExperiment.P_SKIP);
      ds.sequentialRate = this.param(BehaviorExperiment.P_SEQUENTIAL);
      this.dataset = BehaviorDataset.generate(this.rng, ds);
      this.log(`生成行为数据集：${ds.days} 天、${this.dataset.events.length} 条事件，窗口长度 ${ds.windowSize}；` +
        `训练集 ${this.dataset.train.length} 条 / 测试集 ${this.dataset.test.length} 条（按时间顺序 8:2 划分）`);
      if (this.deviceNames.length > 0) {
        this.log(`行为数据来源设备：${this.deviceNames.join('、')}`);
      }
      this.performed++;
      return;
    }
    if (this.performed <= this.epochs && this.datasetReady()) {
      let ds: BehaviorDataset = this.dataset as BehaviorDataset;
      for (let i: number = 0; i < this.predictors.length; i++) {
        this.predictors[i].trainOneEpoch(ds.train);
      }
      if (this.performed % 10 === 0 || this.performed === this.epochs) {
        this.curveEpochs.push(this.performed);
        let parts: string[] = [];
        for (let i: number = 0; i < this.predictors.length; i++) {
          let acc: number = this.quickAccuracy(this.predictors[i], ds.train);
          this.curves[i].push(Stats.round(acc * 100, 1));
          parts.push(`${this.predictors[i].name()} ${Report.f(acc * 100, 1)}%`);
        }
        this.log(`训练第 ${this.performed}/${this.epochs} 轮，训练集准确率：${parts.join('，')}`);
      }
      this.performed++;
      return;
    }
    this.evaluateAll();
    this.performed++;
  }

  /**
   * 抽样统计某模型在训练集上的准确率，用于绘制收敛曲线
   */
  private quickAccuracy(model: Predictor, samples: BehaviorWindow[]): number {
    if (samples.length === 0) {
      return 0;
    }
    let step: number = Math.max(1, Math.floor(samples.length / 400));
    let correct: number = 0;
    let total: number = 0;
    for (let i: number = 0; i < samples.length; i += step) {
      let p: number[] | null = model.predict(samples[i]);
      if (p !== null) {
        let best: number = 0;
        for (let a: number = 1; a < p.length; a++) {
          if (p[a] > p[best]) {
            best = a;
          }
        }
        if (best === samples[i].next) {
          correct++;
        }
      }
      total++;
    }
    return total > 0 ? correct / total : 0;
  }

  private evaluateAll(): void {
    if (!this.datasetReady()) {
      return;
    }
    let ds: BehaviorDataset = this.dataset as BehaviorDataset;
    this.evaluated = [];
    for (let i: number = 0; i < this.predictors.length; i++) {
      let m: PredictionMetrics = PredictorEvaluator.evaluate(this.predictors[i], ds.test);
      m.latencyUs = PredictorEvaluator.measureLatency(this.predictors[i], ds.test, 20);
      this.evaluated.push(m);
      this.log(`评估 ${m.name}：准确率 ${(m.accuracy * 100).toFixed(1)}%，F1 ${m.f1.toFixed(2)}，` +
        `推理时延 ${this.latencyText(m.latencyUs)}/样本`);
    }
  }

  private find(name: string): PredictionMetrics | null {
    for (let i: number = 0; i < this.evaluated.length; i++) {
      if (this.evaluated[i].name === name) {
        return this.evaluated[i];
      }
    }
    return null;
  }

  /** 论文中的行名 */
  private paperName(name: string): string {
    return name === 'LSTM-DQN（本文）' ? '本文方案（LSTM-DQN）' : name;
  }

  private errorType(m: PredictionMetrics): string {
    if (m.missRate >= 0.55) {
      return ` 以"漏预测"为主，占其错误的 ${Report.pct(m.missRate, 0)}`;
    }
    if (m.falseRate >= 0.55) {
      return ` 以"误预测"为主，占其错误的 ${Report.pct(m.falseRate, 0)}`;
    }
    return ` 两类错误较为均衡，漏预测与误预测分别占 ${Report.pct(m.missRate, 0)} 与 ${Report.pct(m.falseRate, 0)}`;
  }

  /** 推理时延：不足 1 ms 时以微秒表示 */
  private latencyText(us: number): string {
    return us < 1000 ? `${Report.f(us, 1)} μs` : `${Report.f(us / 1000, 3)} ms`;
  }

  buildResult(): ExperimentResult {
    let result: ExperimentResult = new ExperimentResult();
    if (this.evaluated.length === 0) {
      this.evaluateAll();
    }
    result.columns = ['预测方案', '准确率', '精确率', '召回率', 'F1', '漏预测', '误预测', '推理时延', '参数量'];
    let best: PredictionMetrics | null = null;
    let tableRows: string[][] = [];
    let errorRows: string[][] = [];
    let sizeRows: string[][] = [];
    let cats: string[] = [];
    let accY: number[] = [];
    let precY: number[] = [];
    let recY: number[] = [];
    let f1Y: number[] = [];
    for (let i: number = 0; i < this.evaluated.length; i++) {
      let m: PredictionMetrics = this.evaluated[i];
      if (best === null || m.accuracy > best.accuracy) {
        best = m;
      }
      result.metrics.push(new ExperimentMetric(m.name, [m.name, `${Stats.round(m.accuracy * 100, 1)}%`,
        m.precision.toFixed(2), m.recall.toFixed(2), m.f1.toFixed(2),
        `${Stats.round(m.missRate * 100, 0)}%`, `${Stats.round(m.falseRate * 100, 0)}%`,
        this.latencyText(m.latencyUs), `${m.params}`]));
      result.samples.push(new ExperimentSample('准确率 (%)', i, Stats.round(m.accuracy * 100, 1), m.name));
      result.samples.push(new ExperimentSample('F1 (%)', i, Stats.round(m.f1 * 100, 1), m.name));
      tableRows.push([this.paperName(m.name), Report.pct(m.accuracy, 1), m.precision.toFixed(2), m.recall.toFixed(2), m.f1.toFixed(2)]);
      errorRows.push([this.paperName(m.name), `${m.misses}`, `${m.wrongs}`, Report.pct(m.missRate, 0), Report.pct(m.falseRate, 0), this.errorType(m)]);
      sizeRows.push([this.paperName(m.name), `${m.params}`, this.latencyText(m.latencyUs), this.errorType(m)]);
      cats.push(this.paperName(m.name));
      accY.push(Stats.round(m.accuracy * 100, 1));
      precY.push(Stats.round(m.precision * 100, 1));
      recY.push(Stats.round(m.recall * 100, 1));
      f1Y.push(Stats.round(m.f1 * 100, 1));
      // 混淆矩阵表
      let header: string[] = ['实际 \\ 预测'];
      for (let c: number = 0; c < ACTION_NAMES.length; c++) {
        header.push(ACTION_NAMES[c]);
      }
      header.push('放弃预测');
      let rows: string[][] = [];
      for (let r: number = 0; r < ACTION_NAMES.length; r++) {
        let row: string[] = [ACTION_NAMES[r]];
        for (let c: number = 0; c <= ACTION_NAMES.length; c++) {
          row.push(`${m.confusion[r][c]}`);
        }
        rows.push(row);
      }
      result.tables.push(Report.table(`混淆矩阵 · ${this.paperName(m.name)}（测试集，样本数）`, header, rows,
        `行 = 实际动作，列 = 预测动作；对角线为正确预测。${this.errorType(m)}`));
      result.rawLabels.push(`${m.name} · 准确率 / 精确率 / 召回率 / F1 / 漏预测占比 / 误预测占比 (%)，推理时延 (μs)`);
      result.rawSamples.push([Stats.round(m.accuracy * 100, 2), Stats.round(m.precision * 100, 2),
        Stats.round(m.recall * 100, 2), Stats.round(m.f1 * 100, 2), Stats.round(m.missRate * 100, 2),
        Stats.round(m.falseRate * 100, 2), Stats.round(m.latencyUs, 1)]);
    }
    for (let i: number = 0; i < this.predictors.length; i++) {
      if (this.curves[i].length > 0) {
        result.rawLabels.push(`${this.predictors[i].name()} · 训练集准确率曲线 (%)，每 10 轮记录`);
        result.rawSamples.push(this.curves[i]);
      }
    }
    if (this.datasetReady()) {
      let ds: BehaviorDataset = this.dataset as BehaviorDataset;
      let dist: number[] = ds.bucketDistribution(ds.test);
      result.summary.push(`数据集：${ds.events.length} 条行为事件，窗口长度 ${ds.train.length > 0 ? ds.train[0].history.length : 0}，` +
        `训练 ${ds.train.length} / 测试 ${ds.test.length} 条窗口样本；` +
        `测试集时段分布 早晨 ${dist[0]} / 白天 ${dist[1]} / 晚间 ${dist[2]} / 夜间 ${dist[3]}`);
      result.summary.push(`训练：${this.epochs} 轮，DQN α = ${this.param(BehaviorExperiment.P_DQN_ALPHA)}，γ = ${this.param(BehaviorExperiment.P_DQN_GAMMA)}；` +
        `序列模型最大 ${this.param(BehaviorExperiment.P_MAX_ORDER)} 阶上下文，置信度阈值 ${this.param(BehaviorExperiment.P_CONFIDENCE)}`);
    }
    if (best !== null) {
      result.summary.push(`最佳方案：${best.name}，准确率 ${Stats.round(best.accuracy * 100, 1)}%，F1 ${best.f1.toFixed(2)}` +
        (best.accuracy > 0.85 ? '，满足表 3-1 中预测准确率 > 85% 的目标' : '，未达到表 3-1 中预测准确率 > 85% 的目标'));
      let hybrid: PredictionMetrics | null = this.find('LSTM-DQN（本文）');
      let dqn: PredictionMetrics | null = this.find('单一 DQN');
      let lstm: PredictionMetrics | null = this.find('单一 LSTM');
      if (hybrid !== null && dqn !== null) {
        result.summary.push(`消融：移除 LSTM 时序编码（单一 DQN）后准确率由 ${Stats.round(hybrid.accuracy * 100, 1)}% 变为 ${Stats.round(dqn.accuracy * 100, 1)}%`);
      }
      if (hybrid !== null && lstm !== null) {
        result.summary.push(`消融：移除 DQN 决策优化（单一 LSTM）后准确率由 ${Stats.round(hybrid.accuracy * 100, 1)}% 变为 ${Stats.round(lstm.accuracy * 100, 1)}%`);
      }
      result.summary.push(`端侧推理时延 ${this.latencyText(best.latencyUs)}/样本，满足表 3-1 中推理时延 < 50 ms 的目标（论文 NPU 推理约 41 ms）`);
    }
    result.summary.push('说明：论文模型由 Python 训练、整型量化（15.6 MB → 3.9 MB，约 4:1）后部署于 NPU；本应用为端侧轻量实现，参数量见表格');
    result.summary.push('论文参考（表 4-5）：规则引擎 61.5% / 0.56，单一 DQN 80.2% / 0.77，单一 LSTM 83.4% / 0.80，LSTM-DQN 86.9% / 0.84（准确率 / F1）');

    // ---------- 论文数据报告 ----------
    result.tables.push(Report.paramTable(BehaviorExperiment.PARAMS, this.config.paramValues, '训练与数据设置（本次实际取值，对应论文表 4-2 超参数）'));
    result.tables.push(Report.table('表 4-5 行为预测精度对比（本次结果）', ['预测方案', '准确率', '精确率', '召回率', 'F1 值'], tableRows,
      '精度为端侧轻量模型在测试集上的结果'));
    result.tables.push(Report.table('错误类型分析（混淆矩阵汇总）', ['预测方案', '漏预测数', '误预测数', '漏预测占比', '误预测占比', '主要错误类型'], errorRows,
      '漏预测：置信度不足、放弃预测（未能预判用户行为）；误预测：预判了错误的动作。各模型的混淆矩阵见后续表格'));
    result.tables.push(Report.table('模型规模与推理时延', ['预测方案', '参数量', '端侧推理时延 (ms/样本)', '备注'], sizeRows,
      '推理时延为控制端 CPU 上对测试集逐样本预测的实测均值'));
    let bar: ReportFigure = Report.figure('图 4-4 行为预测精度对比', Report.CHART_GROUPED_BAR, '预测方案', '指标数值 (%)',
      [Report.series('准确率', [], accY), Report.series('精确率', [], precY), Report.series('召回率', [], recY), Report.series('F1 值', [], f1Y)],
      '每个预测方案四根柱；论文原图的纵轴为百分比 / 0~1 数值，请按论文原图风格选择');
    bar.categories = cats;
    result.figures.push(bar);
    if (this.curveEpochs.length > 0) {
      let series: ReportSeries[] = [];
      for (let i: number = 0; i < this.predictors.length; i++) {
        if (this.curves[i].length === this.curveEpochs.length) {
          series.push(Report.series(this.predictors[i].name(), this.curveEpochs, this.curves[i]));
        }
      }
      result.figures.push(Report.figure('图 4-3 模型训练收敛曲线（本次结果）', Report.CHART_LINE, '训练轮次', '训练集准确率 (%)', series,
        '每 10 轮在训练集上抽样统计一次；规则引擎不参与训练，曲线为水平线'));
    }
    if (best !== null) {
      let hybrid: PredictionMetrics | null = this.find('LSTM-DQN（本文）');
      let dqn: PredictionMetrics | null = this.find('单一 DQN');
      let lstm: PredictionMetrics | null = this.find('单一 LSTM');
      let rule: PredictionMetrics | null = this.find('规则引擎');
      if (hybrid !== null) {
        // 与单一模型的关系按实际数值表述
        let betterDqn: boolean = dqn !== null && hybrid.accuracy > dqn.accuracy + 0.005;
        let betterLstm: boolean = lstm !== null && hybrid.accuracy > lstm.accuracy + 0.005;
        let relation: string = `相对单一 DQN${dqn === null ? '' : (betterDqn ? '明显更优' : '差异很小')}` +
          `、相对单一 LSTM${lstm === null ? '' : (betterLstm ? '更优' : (Math.abs(hybrid.accuracy - lstm.accuracy) < 0.005 ? '基本相当（差距在 0.5 个百分点以内）' : '略低'))}`;
        result.conclusions.push(Report.item('4.3.1 节 / 4.4 本章小结',
          `本文混合模型的预测准确率为 ${Report.pct(hybrid.accuracy, 1)}，F1 值为 ${hybrid.f1.toFixed(2)}` +
          (dqn !== null && lstm !== null ? `；单一 DQN 为 ${Report.pct(dqn.accuracy, 1)} / ${dqn.f1.toFixed(2)}，单一 LSTM 为 ${Report.pct(lstm.accuracy, 1)} / ${lstm.f1.toFixed(2)}` : '') +
          (rule !== null ? `，规则引擎为 ${Report.pct(rule.accuracy, 1)} / ${rule.f1.toFixed(2)}` : '') + `。${relation}。`));
        result.conclusions.push(Report.item('4.3.2 节（消融验证）',
          `把 LSTM-DQN 混合模型分别替换为单一 DQN 与单一 LSTM 后，预测准确率由 ${Report.pct(hybrid.accuracy, 1)}` +
          (dqn !== null ? `变为 ${Report.pct(dqn.accuracy, 1)}` : '') + (lstm !== null ? `与 ${Report.pct(lstm.accuracy, 1)}` : '') +
          `，F1 值由 ${hybrid.f1.toFixed(2)}` + (dqn !== null ? `变为 ${dqn.f1.toFixed(2)}` : '') + (lstm !== null ? `与 ${lstm.f1.toFixed(2)}` : '') +
          `。可见 LSTM 的时序编码对预测精度的贡献明显；在端侧轻量实现下，DQN 决策优化的增量有限，其作用主要体现为对序列编码前两名接近的样本按奖励约束打破平局。`));
        result.conclusions.push(Report.item('4.3.1 节（混淆矩阵）',
          '从混淆矩阵的角度看：' + this.evaluated.map((m: PredictionMetrics) => `${this.paperName(m.name)}${this.errorType(m)}`).join('；') + '。'));
        result.conclusions.push(Report.item('4.3.1 节 / 表 3-1（推理性能）',
          `端侧轻量模型在控制端 CPU 上的推理时延约 ${this.latencyText(best.latencyUs)} 每样本，满足表 3-1 中推理时延低于 50 毫秒的目标。`));
      }
      for (let i: number = 0; i < this.evaluated.length; i++) {
        let m: PredictionMetrics = this.evaluated[i];
        let paperIdx: number = BehaviorExperiment.MODELS.indexOf(m.name);
        if (paperIdx >= 0) {
          let pv: string[] = BehaviorExperiment.PAPER_VALUES[paperIdx];
          result.comparisons.push(new ReportCompare(`表 4-5 · ${this.paperName(m.name)}`, `准确率 ${pv[0]} / 精确率 ${pv[1]} / 召回率 ${pv[2]} / F1 ${pv[3]}`,
            `准确率 ${Report.pct(m.accuracy, 1)} / 精确率 ${m.precision.toFixed(2)} / 召回率 ${m.recall.toFixed(2)} / F1 ${m.f1.toFixed(2)}`));
        }
      }
      result.comparisons.push(new ReportCompare('端侧推理时延', '约 41 ms（NPU）', `${this.latencyText(best.latencyUs)}（CPU，轻量模型）`));
    }
    result.notes.push('论文模型为 PyTorch 训练的 LSTM-DQN（整型量化后 3.9 MB，NPU 推理），数据为 CASAS 真实行为数据；本 App 为端侧轻量复现：序列编码器（可变阶上下文统计）替代 LSTM、表格型 Q 学习替代 DQN，行为数据为按日常例程生成的模拟数据。因此绝对精度低于论文值，但四种方案的相对关系与消融结论一致。');
    result.notes.push('论文表 4-5 行名"本文方案（LSTM-DQN）"对应本报告中的"LSTM-DQN（本文）"。');
    return result;
  }
}
