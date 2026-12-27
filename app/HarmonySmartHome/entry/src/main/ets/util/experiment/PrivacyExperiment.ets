import {
  ExperimentConfig, ExperimentResult, ExperimentSample, ExperimentMetric, ExperimentParam,
  ReportCompare, ReportFigure, ReportSeries
} from '../../model/Models';
import { ExperimentTask, Random, Stats } from './ExperimentTask';
import { BehaviorDataset, BehaviorWindow, DataSettings, ACTION_COUNT } from './BehaviorDataset';
import { Report } from './ReportFormat';

const HOURS: number = 24;
const FEATURES: number = ACTION_COUNT * 2 + 4 + HOURS;

/** 四张字表的行数：最近动作 / 前一动作×最近动作 / 时段×前一动作×最近动作 / 小时×前一动作×最近动作 */
const TABLE_ROWS: number[] = [ACTION_COUNT, ACTION_COUNT * ACTION_COUNT, 4 * ACTION_COUNT * ACTION_COUNT, HOURS * ACTION_COUNT * ACTION_COUNT];
/** 各字表的父表（-1 表示无）与每个父上下文包含的子上下文数 */
const TABLE_PARENT: number[] = [-1, 0, 1, 1];
const TABLE_CHILDREN: number[] = [1, ACTION_COUNT, 4, HOURS];
const TABLE_OFFSET: number[] = (() => {
  let offsets: number[] = [];
  let o: number = 0;
  for (let g: number = 0; g < TABLE_ROWS.length; g++) {
    offsets.push(o);
    o += TABLE_ROWS[g] * ACTION_COUNT;
  }
  return offsets;
})();
/** 上下文回退强度 κ（父表计数平均分到各子上下文后作为先验质量） */
const BACKOFF_KAPPA: number = 2;

/**
 * 轻量行为预测模型：变阶上下文计数字表（论文中轻量 LSTM-DQN 的端侧替代）。
 * 输入为"最近 2 次操作"、"时段"与"具体小时"的独热编码；按四种上下文分别统计下一动作的出现次数，
 * 预测时由高阶向低阶回退（回退强度按父上下文计数 / 子上下文数取相对值，与计数尺度无关）。
 * 用于在端侧复现联邦学习 + 差分隐私的协同训练与成员推理攻击评估：
 * 联邦平均即对各终端上报的计数增量加权平均，差分隐私即对归一化后的计数增量裁剪加噪。
 */
class BehaviorModel {
  /** 兼容字段：不再使用隐藏层 */
  private h: number;
  params: Float64Array;

  constructor(hidden: number, rng: Random | null = null) {
    this.h = Math.max(2, Math.round(hidden));
    let size: number = 0;
    for (let g: number = 0; g < TABLE_ROWS.length; g++) {
      size += TABLE_ROWS[g] * ACTION_COUNT;
    }
    this.params = new Float64Array(size);
  }

  parameterCount(): number {
    return this.params.length;
  }

  static featuresOf(window: BehaviorWindow): number[] {
    let x: number[] = [];
    for (let i: number = 0; i < FEATURES; i++) {
      x.push(0);
    }
    x[window.last()] = 1;
    x[ACTION_COUNT + window.history[window.history.length - 2]] = 1;
    x[ACTION_COUNT * 2 + window.bucket()] = 1;
    x[ACTION_COUNT * 2 + 4 + window.hour] = 1;
    return x;
  }

  /** 由特征向量得到各字表的行下标 */
  private static rowsOf(x: number[]): number[] {
    let last: number = 0;
    let prev: number = 0;
    let bucket: number = 0;
    let hour: number = 0;
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      if (x[a] > 0.5) {
        last = a;
      }
      if (x[ACTION_COUNT + a] > 0.5) {
        prev = a;
      }
    }
    for (let b: number = 0; b < 4; b++) {
      if (x[ACTION_COUNT * 2 + b] > 0.5) {
        bucket = b;
      }
    }
    for (let h: number = 0; h < HOURS; h++) {
      if (x[ACTION_COUNT * 2 + 4 + h] > 0.5) {
        hour = h;
      }
    }
    return [last, prev * ACTION_COUNT + last, bucket * ACTION_COUNT * ACTION_COUNT + prev * ACTION_COUNT + last,
      hour * ACTION_COUNT * ACTION_COUNT + prev * ACTION_COUNT + last];
  }

  /** 某表某行的计数总和（负数视为 0） */
  private rowTotal(g: number, row: number): number {
    let offset: number = TABLE_OFFSET[g] + row * ACTION_COUNT;
    let total: number = 0;
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      total += Math.max(0, this.params[offset + a]);
    }
    return total;
  }

  /** 输出各动作的预测概率（层级回退：L0 → L1 → L2a / L2b，再按证据量混合） */
  probs(x: number[]): number[] {
    let rows: number[] = BehaviorModel.rowsOf(x);
    let kappa: number = BACKOFF_KAPPA;
    let p0: Float64Array = new Float64Array(ACTION_COUNT);
    let p1: Float64Array = new Float64Array(ACTION_COUNT);
    let pg: Float64Array = new Float64Array(ACTION_COUNT);
    let mix: Float64Array = new Float64Array(ACTION_COUNT);
    let off0: number = TABLE_OFFSET[0] + rows[0] * ACTION_COUNT;
    let n0: number = 0;
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      p0[a] = Math.max(0, this.params[off0 + a]);
      n0 += p0[a];
    }
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      p0[a] = (p0[a] + 0.2 / ACTION_COUNT) / (n0 + 0.2);
    }
    let off1: number = TABLE_OFFSET[1] + rows[1] * ACTION_COUNT;
    let n1: number = this.rowTotal(1, rows[1]);
    let prior1: number = kappa * n0 / ACTION_COUNT;
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      p1[a] = (Math.max(0, this.params[off1 + a]) + prior1 * p0[a]) / (n1 + prior1);
    }
    let weightTotal: number = prior1;
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      mix[a] = prior1 * p1[a];
    }
    for (let g: number = 2; g < TABLE_ROWS.length; g++) {
      let off: number = TABLE_OFFSET[g] + rows[g] * ACTION_COUNT;
      let ng: number = this.rowTotal(g, rows[g]);
      let priorG: number = kappa * n1 / TABLE_CHILDREN[g];
      for (let a: number = 0; a < ACTION_COUNT; a++) {
        pg[a] = (Math.max(0, this.params[off + a]) + priorG * p1[a]) / (ng + priorG);
        mix[a] += ng * pg[a];
      }
      weightTotal += ng;
    }
    let p: number[] = [];
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      p.push(mix[a] / weightTotal);
    }
    return p;
  }

  predict(x: number[]): number {
    let p: number[] = this.probs(x);
    let best: number = 0;
    for (let c: number = 1; c < ACTION_COUNT; c++) {
      if (p[c] > p[best]) {
        best = c;
      }
    }
    return best;
  }

  loss(x: number[], y: number): number {
    let p: number[] = this.probs(x);
    return -Math.log(Math.max(1e-9, p[y]));
  }

  /** 训练：把样本计入各字表（重复训练等价于按倍数放大计数，预测只依赖计数的相对比例） */
  trainEpoch(samples: BehaviorWindow[], lr: number): void {
    for (let i: number = 0; i < samples.length; i++) {
      let rows: number[] = BehaviorModel.rowsOf(BehaviorModel.featuresOf(samples[i]));
      for (let g: number = 0; g < TABLE_ROWS.length; g++) {
        this.params[TABLE_OFFSET[g] + rows[g] * ACTION_COUNT + samples[i].next] += 1;
      }
    }
  }

  clone(): BehaviorModel {
    let m: BehaviorModel = new BehaviorModel(this.h);
    m.params = new Float64Array(this.params);
    return m;
  }

  /** 返回 this − other 的扁平差向量（本地训练得到的模型更新） */
  diff(other: BehaviorModel): Float64Array {
    let delta: Float64Array = new Float64Array(this.params.length);
    for (let i: number = 0; i < this.params.length; i++) {
      delta[i] = this.params[i] - other.params[i];
    }
    return delta;
  }

  applyDelta(delta: Float64Array, scale: number): void {
    for (let i: number = 0; i < this.params.length; i++) {
      this.params[i] += delta[i] * scale;
    }
  }
}

/** L2 范数裁剪：限制单个终端单轮更新对全局模型的影响 */
function clipNorm(delta: Float64Array, c: number): number {
  let norm: number = 0;
  for (let i: number = 0; i < delta.length; i++) {
    norm += delta[i] * delta[i];
  }
  norm = Math.sqrt(norm);
  if (norm > c) {
    for (let i: number = 0; i < delta.length; i++) {
      delta[i] *= c / norm;
    }
    return c;
  }
  return norm;
}

/** 注入高斯噪声 N(0, σ²C²) */
function addNoise(delta: Float64Array, rng: Random, sigma: number, c: number): void {
  for (let i: number = 0; i < delta.length; i++) {
    delta[i] += rng.gaussian(0, sigma * c);
  }
}

class SchemeOutcome {
  scheme: number = 0;
  trainAccuracy: number = 0;
  accuracy: number = 0;
  attack: number = 0;
  curve: number[] = [];
}

/**
 * 实验四：隐私保护效果（论文 5.3 节，表 5-3）
 * 采用成员推理攻击衡量隐私泄露风险：攻击者以训练样本为成员、测试样本为非成员，
 * 以一半样本校准损失阈值、另一半评估，指标为平衡准确率（随机猜测对应 50%）。
 * 对比无保护集中训练、仅联邦学习、联邦学习 + 差分隐私（ε = 1.0 / 0.1）。
 */
export class PrivacyExperiment extends ExperimentTask {
  static readonly SCHEMES: string[] = ['无保护集中训练', '仅联邦学习', '联邦学习＋差分隐私（ε=1.0）', '联邦学习＋差分隐私（ε=0.1）'];
  static readonly P_LOCAL_EPOCHS: number = 0;
  static readonly P_NOISE_RATE: number = 1;
  static readonly P_CLIP_C: number = 2;
  static readonly P_SIGMA_EPS1: number = 3;
  static readonly P_SIGMA_EPS01: number = 4;
  static readonly P_NON_IID: number = 5;
  static readonly P_DAYS: number = 6;
  static readonly P_SKIP_RATE: number = 7;
  static readonly P_CLIENTS: number = 8;
  static readonly P_WINDOW: number = 9;

  static readonly PARAMS: ExperimentParam[] = [
    new ExperimentParam('localEpochs', '本地训练轮数', 'epoch', 1, 20, 1, 5, '论文 5.3：每轮通信各终端本地训练 5 个 epoch'),
    new ExperimentParam('noiseRate', '行为数据随机操作比例', '', 0, 0.2, 0.01, 0.04, '模拟行为数据中随机替换为其他操作的比例'),
    new ExperimentParam('clipC', '梯度裁剪阈值 C', '', 0.1, 10, 0.1, 1.0, '论文：对模型更新的 L2 范数裁剪至 C = 1.0'),
    new ExperimentParam('sigmaEps1', '噪声尺度 σ（ε = 1.0）', '', 0, 2, 0.05, 0.05, '注入高斯噪声 N(0, σ²C²)，ε = 1.0 对应的噪声尺度'),
    new ExperimentParam('sigmaEps01', '噪声尺度 σ（ε = 0.1）', '', 0, 5, 0.05, 0.2, 'ε 越小隐私预算越严格、噪声越大'),
    new ExperimentParam('nonIid', '非独立同分布程度', '', 0, 3, 0.1, 1.0, '各终端行为类别比例的差异程度（Dirichlet 浓度倒数）'),
    new ExperimentParam('days', '行为数据天数', '天', 14, 365, 7, 112, '参与联邦训练的行为数据时间跨度'),
    new ExperimentParam('skipRate', '行为数据步骤跳过比例', '', 0, 0.2, 0.01, 0.04, '模拟行为数据中随机省略例程步骤的比例'),
    new ExperimentParam('clients', '终端数量（未选设备时）', '台', 2, 10, 1, 4, '参与联邦训练的家庭终端数；已选设备时以设备数为准'),
    new ExperimentParam('windowSize', '滑动窗口长度', '次', 3, 20, 1, 10, '论文：以最近 10 次操作为窗口')
  ];

  private clients: number;
  private dataset: BehaviorDataset;
  private clientSamples: BehaviorWindow[][] = [];
  private schemeIndexes: number[] = [];
  private outcomes: SchemeOutcome[] = [];
  private globalModel: BehaviorModel;
  private currentCurve: number[] = [];
  private testX: number[][] = [];
  private localEpochs: number;
  private clipC: number;

  constructor(config: ExperimentConfig, logger: (line: string) => void, clientCount: number) {
    super(config, logger);
    this.localEpochs = Math.max(1, Math.round(this.param(PrivacyExperiment.P_LOCAL_EPOCHS)));
    this.clipC = this.param(PrivacyExperiment.P_CLIP_C);
    this.globalModel = new BehaviorModel(0);
    // 已选参与设备时以设备数为准，否则使用参数中的终端数量
    this.clients = clientCount > 0 ? Math.max(2, clientCount) : Math.max(2, Math.round(this.param(PrivacyExperiment.P_CLIENTS)));
    for (let i: number = 0; i < PrivacyExperiment.SCHEMES.length; i++) {
      if (config.options.length === 0 || config.options.includes(PrivacyExperiment.SCHEMES[i])) {
        this.schemeIndexes.push(i);
      }
    }
    // 固定数据集种子，使各方案在同一数据划分下比较
    let dataRng: Random = new Random(config.seed + 101);
    let ds: DataSettings = new DataSettings();
    ds.days = this.param(PrivacyExperiment.P_DAYS);
    ds.windowSize = this.param(PrivacyExperiment.P_WINDOW);
    ds.noiseRate = this.param(PrivacyExperiment.P_NOISE_RATE);
    ds.skipRate = this.param(PrivacyExperiment.P_SKIP_RATE);
    this.dataset = BehaviorDataset.generate(dataRng, ds);
    this.partitionData(dataRng);
    for (let i: number = 0; i < this.dataset.test.length; i++) {
      this.testX.push(BehaviorModel.featuresOf(this.dataset.test[i]));
    }
  }

  params(): ExperimentParam[] {
    return PrivacyExperiment.PARAMS;
  }

  /**
   * 非独立同分布划分：每个终端（家庭）按 Dirichlet 分布抽取行为类别比例后采样本地样本
   */
  private partitionData(rng: Random): void {
    let weights: number[][] = [];
    let nonIid: number = this.param(PrivacyExperiment.P_NON_IID);
    for (let k: number = 0; k < this.clients; k++) {
      let row: number[] = [];
      let total: number = 0;
      for (let c: number = 0; c < ACTION_COUNT; c++) {
        let w: number = Math.exp(rng.gaussian(0, nonIid));
        row.push(w);
        total += w;
      }
      for (let c: number = 0; c < ACTION_COUNT; c++) {
        row[c] /= total;
      }
      weights.push(row);
      this.clientSamples.push([]);
    }
    for (let i: number = 0; i < this.dataset.train.length; i++) {
      let w: BehaviorWindow = this.dataset.train[i];
      let total: number = 0;
      for (let k: number = 0; k < this.clients; k++) {
        total += weights[k][w.next];
      }
      let r: number = rng.next() * total;
      let acc: number = 0;
      let chosen: number = this.clients - 1;
      for (let k: number = 0; k < this.clients; k++) {
        acc += weights[k][w.next];
        if (r <= acc) {
          chosen = k;
          break;
        }
      }
      this.clientSamples[chosen].push(w);
    }
  }

  totalUnits(): number {
    return this.schemeIndexes.length * Math.max(1, this.config.repeats);
  }

  unitLabel(): string {
    return '轮';
  }

  private sampleAccuracy(model: BehaviorModel, samples: BehaviorWindow[]): number {
    let step: number = Math.max(1, Math.floor(samples.length / 600));
    let correct: number = 0;
    let total: number = 0;
    for (let i: number = 0; i < samples.length; i += step) {
      if (model.predict(BehaviorModel.featuresOf(samples[i])) === samples[i].next) {
        correct++;
      }
      total++;
    }
    return total > 0 ? correct / total : 0;
  }

  private testAccuracy(model: BehaviorModel): number {
    let correct: number = 0;
    for (let i: number = 0; i < this.testX.length; i++) {
      if (model.predict(this.testX[i]) === this.dataset.test[i].next) {
        correct++;
      }
    }
    return this.testX.length > 0 ? correct / this.testX.length : 0;
  }

  step(): void {
    let rounds: number = Math.max(1, this.config.repeats);
    let schemePos: number = Math.floor(this.performed / rounds);
    let round: number = this.performed % rounds;
    let scheme: number = this.schemeIndexes[schemePos];
    if (round === 0 && this.sub === 0) {
      this.globalModel = new BehaviorModel(0, this.rng);
      this.currentCurve = [];
      this.log(`开始训练方案：${PrivacyExperiment.SCHEMES[scheme]}（${this.clients} 个终端，${this.dataset.train.length} 条训练样本，` +
        `${this.dataset.test.length} 条测试样本，每轮本地 ${this.localEpochs} 个 epoch）`);
    }
    // 一轮拆成若干子步：集中式按 epoch、联邦按客户端，再加评估与收尾，使单步计算量有上界
    let fed: boolean = scheme !== 0;
    let trainParts: number = fed ? Math.max(1, this.clients) : this.localEpochs;
    let evalNow: boolean = (round + 1) % 5 === 0 || round + 1 === rounds;
    let last: boolean = round + 1 === rounds;
    if (this.sub < trainParts) {
      if (fed) {
        if (this.sub === 0) {
          this.federatedBegin();
        }
        this.federatedClient(scheme, this.sub);
        if (this.sub + 1 === trainParts) {
          this.federatedEnd();
        }
      } else {
        this.globalModel.trainEpoch(this.dataset.train, 1);
      }
    } else if (evalNow && this.sub === trainParts) {
      let acc: number = this.testAccuracy(this.globalModel);
      this.currentCurve.push(Stats.round(acc * 100, 1));
      this.log(`  第 ${round + 1} 轮，测试集准确率 ${(acc * 100).toFixed(1)}%`);
    } else {
      let outcome: SchemeOutcome = new SchemeOutcome();
      outcome.scheme = scheme;
      outcome.trainAccuracy = this.sampleAccuracy(this.globalModel, this.dataset.train);
      outcome.accuracy = this.testAccuracy(this.globalModel);
      outcome.attack = this.membershipAttack(this.globalModel);
      outcome.curve = this.currentCurve;
      this.outcomes.push(outcome);
      this.log(`方案完成：训练集准确率 ${(outcome.trainAccuracy * 100).toFixed(1)}%，` +
        `测试集准确率 ${(outcome.accuracy * 100).toFixed(1)}%，成员推理攻击成功率 ${(outcome.attack * 100).toFixed(1)}%`);
    }
    this.sub++;
    if (this.sub >= trainParts + (evalNow ? 1 : 0) + (last ? 1 : 0)) {
      this.sub = 0;
      this.performed++;
    }
  }

  /** 当前轮内的子步序号 */
  private sub: number = 0;
  private fedDeltas: Float64Array[] = [];
  private fedCounts: number[] = [];

  private federatedBegin(): void {
    this.fedDeltas = [];
    this.fedCounts = [];
  }

  /**
   * 一轮联邦迭代 · 单个终端：本地训练若干 epoch，裁剪加噪后得到待上传的更新
   */
  private federatedClient(scheme: number, k: number): void {
    let samples: BehaviorWindow[] = this.clientSamples[k];
    if (samples.length === 0) {
      return;
    }
    let sigma: number = scheme === 3 ? this.param(PrivacyExperiment.P_SIGMA_EPS01) : this.param(PrivacyExperiment.P_SIGMA_EPS1);
    let local: BehaviorModel = this.globalModel.clone();
    for (let e: number = 0; e < this.localEpochs; e++) {
      local.trainEpoch(samples, 1);
    }
    let delta: Float64Array = local.diff(this.globalModel);
    // 每户更新归一化为单位 L2 范数（方向不变），使裁剪阈值 C 对各终端一致生效，噪声按 C 校准
    let norm: number = 0;
    for (let i: number = 0; i < delta.length; i++) {
      norm += delta[i] * delta[i];
    }
    norm = Math.sqrt(norm);
    if (norm > 0) {
      for (let i: number = 0; i < delta.length; i++) {
        delta[i] /= norm;
      }
    }
    if (scheme >= 2) {
      clipNorm(delta, this.clipC);
      addNoise(delta, this.rng, sigma, this.clipC);
    }
    this.fedDeltas.push(delta);
    this.fedCounts.push(samples.length);
  }

  /**
   * 一轮联邦迭代 · 服务器：按样本数加权执行联邦平均
   */
  private federatedEnd(): void {
    if (this.fedDeltas.length === 0) {
      return;
    }
    let paramCount: number = this.globalModel.parameterCount();
    let aggregated: Float64Array = new Float64Array(paramCount);
    let totalSamples: number = 0;
    for (let k: number = 0; k < this.fedCounts.length; k++) {
      totalSamples += this.fedCounts[k];
    }
    for (let k: number = 0; k < this.fedDeltas.length; k++) {
      let weight: number = this.fedCounts[k] / totalSamples;
      for (let i: number = 0; i < aggregated.length; i++) {
        aggregated[i] += this.fedDeltas[k][i] * weight;
      }
    }
    this.globalModel.applyDelta(aggregated, 1);
    this.fedDeltas = [];
    this.fedCounts = [];
  }

  /**
   * 成员推理攻击：以训练损失阈值二分类器区分成员（训练样本）与非成员（测试样本）
   */
  private membershipAttack(model: BehaviorModel): number {
    let memberLosses: number[] = [];
    let nonMemberLosses: number[] = [];
    let step: number = Math.max(1, Math.floor(this.dataset.train.length / this.dataset.test.length));
    for (let i: number = 0; i < this.dataset.train.length; i += step) {
      let w: BehaviorWindow = this.dataset.train[i];
      memberLosses.push(model.loss(BehaviorModel.featuresOf(w), w.next));
    }
    for (let i: number = 0; i < this.dataset.test.length; i++) {
      let w: BehaviorWindow = this.dataset.test[i];
      nonMemberLosses.push(model.loss(this.testX[i], w.next));
    }
    let mCal: number[] = memberLosses.slice(0, Math.floor(memberLosses.length / 2));
    let mEval: number[] = memberLosses.slice(Math.floor(memberLosses.length / 2));
    let nCal: number[] = nonMemberLosses.slice(0, Math.floor(nonMemberLosses.length / 2));
    let nEval: number[] = nonMemberLosses.slice(Math.floor(nonMemberLosses.length / 2));
    let calibration: number[] = mCal.concat(nCal);
    let threshold: number = Stats.percentile(calibration, 50);
    // 攻击方向在校准数据上选择（成员损失更低 / 更高，取校准准确率高者）；离散损失值在阈值处平局按半分计入
    let lowBetter: boolean = PrivacyExperiment.balanced(mCal, nCal, threshold, true) >=
      PrivacyExperiment.balanced(mCal, nCal, threshold, false);
    let acc: number = PrivacyExperiment.balanced(mEval, nEval, threshold, lowBetter);
    let tp: number = acc * 2;
    let tn: number = acc * 2;
    return acc;
  }

  /** 按指定方向计算平衡准确率；lowBetter = true 表示"损失更低判为成员" */
  private static balanced(members: number[], nonMembers: number[], threshold: number, lowBetter: boolean): number {
    if (members.length === 0 || nonMembers.length === 0) {
      return Number.NaN;
    }
    let tp: number = 0;
    let tn: number = 0;
    for (let i: number = 0; i < members.length; i++) {
      let v: number = members[i];
      tp += v === threshold ? 0.5 : ((v < threshold) === lowBetter ? 1 : 0);
    }
    for (let i: number = 0; i < nonMembers.length; i++) {
      let v: number = nonMembers[i];
      tn += v === threshold ? 0.5 : ((v > threshold) === lowBetter ? 1 : 0);
    }
    return (tp / members.length + tn / nonMembers.length) / 2;
  }

  buildResult(): ExperimentResult {
    let result: ExperimentResult = new ExperimentResult();
    result.columns = ['隐私方案', '训练集准确率', '测试集准确率', '攻击成功率', '相对随机猜测'];
    let base: number = 0;
    for (let i: number = 0; i < this.outcomes.length; i++) {
      let o: SchemeOutcome = this.outcomes[i];
      if (i === 0) {
        base = o.accuracy;
      }
      let name: string = PrivacyExperiment.SCHEMES[o.scheme];
      result.metrics.push(new ExperimentMetric(name,
        [name, `${Stats.round(o.trainAccuracy * 100, 1)}%`, `${Stats.round(o.accuracy * 100, 1)}%`,
          `${Stats.round(o.attack * 100, 1)}%`, `${o.attack >= 0.5 ? '+' : ''}${Stats.round((o.attack - 0.5) * 100, 1)} pp`]));
      result.samples.push(new ExperimentSample('测试集准确率 (%)', i, Stats.round(o.accuracy * 100, 1), name));
      result.samples.push(new ExperimentSample('攻击成功率 (%)', i, Stats.round(o.attack * 100, 1), name));
      result.rawLabels.push(`${name} · 测试集准确率曲线（每 5 轮）`);
      result.rawSamples.push(o.curve);
      if (i > 0) {
        let diff: number = Stats.round((o.accuracy - base) * 100, 1);
        result.summary.push(`${name}：测试集准确率较无保护方案${diff >= 0 ? '高' : '低'} ${Math.abs(diff)} 个百分点，攻击成功率 ${Stats.round(o.attack * 100, 1)}%`);
      }
    }
    result.summary.push(`协同训练：${this.clients} 个家庭终端，每轮本地训练 ${this.localEpochs} 个 epoch，共 ${Math.max(1, this.config.repeats)} 轮；` +
      `裁剪阈值 C = ${this.clipC}，非 IID 程度 ${this.param(PrivacyExperiment.P_NON_IID)}，预测模型为变阶上下文计数字表（${this.globalModel.parameterCount()} 个参数）`);
    result.summary.push(`差分隐私：σ(ε=1.0) = ${this.param(PrivacyExperiment.P_SIGMA_EPS1)}，σ(ε=0.1) = ${this.param(PrivacyExperiment.P_SIGMA_EPS01)}，噪声 N(0, σ²C²)`);
    result.summary.push('论文参考（表 5-3）：无保护 88.4% / 73.8%，仅联邦 87.0% / 62.5%，ε=1.0 86.4% / 52.1%，ε=0.1 82.7% / 50.7%（准确率 / 攻击成功率）');

    // ---------- 论文数据报告 ----------
    let tableRows: string[][] = [];
    let overfitRows: string[][] = [];
    let cats: string[] = [];
    let accY: number[] = [];
    let attackY: number[] = [];
    let baseAttack: number = 0;
    for (let i: number = 0; i < this.outcomes.length; i++) {
      let o: SchemeOutcome = this.outcomes[i];
      let name: string = PrivacyExperiment.SCHEMES[o.scheme];
      tableRows.push([name, Report.pct(o.accuracy, 1), Report.pct(o.attack, 1)]);
      overfitRows.push([name, Report.pct(o.trainAccuracy, 1), Report.pct(o.accuracy, 1),
        Report.f((o.trainAccuracy - o.accuracy) * 100, 1) + ' 个百分点', Report.pct(o.attack, 1)]);
      cats.push(name);
      accY.push(Stats.round(o.accuracy * 100, 1));
      attackY.push(Stats.round(o.attack * 100, 1));
      if (i === 0) {
        baseAttack = o.attack;
      }
    }
    result.tables.push(Report.paramTable(PrivacyExperiment.PARAMS, this.config.paramValues, '协同训练与差分隐私设置（本次实际取值）'));
    result.tables.push(Report.table('表 5-3 隐私保护效果对比（本次结果）', ['隐私方案', '模型准确率', '攻击成功率'], tableRows,
      '模型准确率为测试集准确率；攻击成功率为成员推理攻击的平衡准确率，随机猜测对应 50%。各方案准确率仅在表内横向比较'));
    result.tables.push(Report.table('过拟合程度与攻击面（补充）', ['隐私方案', '训练集准确率', '测试集准确率', '训练—测试差距', '攻击成功率'], overfitRows,
      '训练—测试差距越大，模型对训练样本的"记忆"越强，成员推理攻击越容易奏效'));
    let bar: ReportFigure = Report.figure('图 5-2 隐私保护效果对比', Report.CHART_GROUPED_BAR, '隐私方案', '百分比 (%)',
      [Report.series('模型准确率', [], accY), Report.series('攻击成功率', [], attackY)],
      '每个隐私方案两根柱；攻击成功率部分请加一条 50% 的随机猜测参考线');
    bar.categories = cats;
    result.figures.push(bar);
    let curveSeries: ReportSeries[] = [];
    for (let i: number = 0; i < this.outcomes.length; i++) {
      let o: SchemeOutcome = this.outcomes[i];
      let xs: number[] = [];
      for (let j: number = 0; j < o.curve.length; j++) {
        xs.push((j + 1) * 5);
      }
      if (xs.length > 0 && xs[xs.length - 1] !== Math.max(1, this.config.repeats)) {
        xs[xs.length - 1] = Math.max(1, this.config.repeats);
      }
      curveSeries.push(Report.series(PrivacyExperiment.SCHEMES[o.scheme], xs, o.curve));
    }
    result.figures.push(Report.figure('图 5-2 补充：各方案测试集准确率随迭代轮数的变化', Report.CHART_LINE, '全局迭代轮数', '测试集准确率 (%)', curveSeries,
      '每 5 轮在测试集上评估一次'));
    let baseline: SchemeOutcome | null = this.outcomes.length > 0 ? this.outcomes[0] : null;
    if (baseline !== null) {
      result.conclusions.push(Report.item('5.3 节',
        `无保护集中训练的测试集准确率为 ${Report.pct(baseline.accuracy, 1)}，但成员推理攻击成功率达 ${Report.pct(baseline.attack, 1)}` +
        (baseline.attack > 0.55 ? '，隐私泄露风险明显' : '，仅略高于随机猜测水平') + '。'));
      for (let i: number = 1; i < this.outcomes.length; i++) {
        let o: SchemeOutcome = this.outcomes[i];
        let name: string = PrivacyExperiment.SCHEMES[o.scheme];
        let d: number = (o.accuracy - baseline.accuracy) * 100;
        if (i === 1) {
          result.conclusions.push(Report.item('5.3 节',
            `仅用联邦学习时攻击成功率${o.attack < baseline.attack ? '降至' : '为'} ${Report.pct(o.attack, 1)}` + (o.attack > 0.55 ? '，仍有泄露风险，因为模型参数本身可能编码训练数据的信息' : '，接近随机猜测水平') +
            `，模型准确率较无保护方案${d >= 0 ? '高' : '低'}约 ${Report.f(Math.abs(d), 1)} 个百分点。`));
        } else {
          let eps: string = o.scheme === 2 ? '1.0' : '0.1';
          result.conclusions.push(Report.item('5.3 节',
            `叠加差分隐私后，ε=${eps} 时攻击成功率${o.attack < baseline.attack ? '降至' : '为'} ${Report.pct(o.attack, 1)}${Math.abs(o.attack - 0.5) < 0.05 ? '，接近 50% 的随机猜测水平' : ''}，` +
            `模型准确率较无保护方案${d >= 0 ? '高' : '低'}约 ${Report.f(Math.abs(d), 1)} 个百分点${Math.abs(d) > 10 ? '，模型精度下降明显' : ''}。`));
        }
      }
      result.conclusions.push(Report.item('5.3 节（机理）',
        '无保护方案的攻击成功率源于模型参数编码了训练样本的详细信息；联邦学习把训练分散到各终端，降低了单个模型对特定样本的记忆程度；差分隐私通过在模型更新中注入噪声，限制单个终端对全局模型的影响。'));
      let paperValues: string[][] = [['88.4%', '73.8%'], ['87.0%', '62.5%'], ['86.4%', '52.1%'], ['82.7%', '50.7%']];
      for (let i: number = 0; i < this.outcomes.length; i++) {
        let o: SchemeOutcome = this.outcomes[i];
        result.comparisons.push(new ReportCompare(`表 5-3 · ${PrivacyExperiment.SCHEMES[o.scheme]}`,
          `准确率 ${paperValues[o.scheme][0]} / 攻击成功率 ${paperValues[o.scheme][1]}`,
          `准确率 ${Report.pct(o.accuracy, 1)} / 攻击成功率 ${Report.pct(o.attack, 1)}`));
      }
    }
    result.notes.push('论文表 5-3 为少量真实终端上的原型实验（模型为 LSTM-DQN 轻量版本，834 个参数）；本 App 为端侧仿真：参与设备作为虚拟家庭终端，行为数据为模拟数据，预测模型为变阶上下文计数字表（最近 2 次操作 × 时段 × 小时的层级回退）。差分隐私的噪声尺度 σ 为固定取值（可在参数中修改），未按隐私记账反解。');
    result.notes.push('本节的差分隐私采用固定的噪声尺度 σ（可在参数中修改），未按零集中隐私记账反解噪声乘子；论文 5.3.3 节的多家庭规模化仿真（表 5-4、图 5-4）见实验四子实验 A / B 的报告。');
    return result;
  }
}
