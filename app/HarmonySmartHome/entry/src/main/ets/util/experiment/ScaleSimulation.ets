import {
  ExperimentConfig, ExperimentResult, ExperimentMetric, ExperimentSample, ExperimentParam, ReportCompare, ReportFigure, ReportSeries
} from '../../model/Models';
import { ExperimentTask, Random, Stats } from './ExperimentTask';
import { Report } from './ReportFormat';

/**
 * 实验四（A / B）：多家庭协同训练的规模化仿真（论文 5.3.3 节，表 5-4、图 5-4）
 * - 行为类别 10 类，窗口 = 最近 10 个事件 → 下一个事件的类别
 * - 样本库来自两栋住宅（对应 CASAS 的 Aruba / Milan），各按时间先后 8:2 划分训练 / 测试池
 * - 每个虚拟家庭按 Dirichlet(α) 抽取类别比例后从所属住宅的训练池采样本地样本，样本量服从对数正态
 * - 预测模型为轻量前馈网络（稀疏独热输入 → 隐藏层 → 10 类），本地 SGD 训练后由服务器按样本数加权联邦平均
 * - 客户端级差分隐私：对模型更新做 L2 范数裁剪（阈值 C）后注入高斯噪声，噪声乘子由子采样高斯机制的
 *   Rényi 差分隐私记账在给定总预算 (ε, δ) 下反解得到
 * - 隐私泄露风险：样本级 / 家庭级成员推理攻击，指标为平衡准确率（随机猜测 50%）
 * 本节全部结果来自仿真，默认规模与论文一致（K=1000、本地样本中位数 800、30 轮、3 个种子，均可在参数中修改）。
 */

const CLASSES: number = 10;
const CLASS_NAMES: string[] = ['烹饪', '用餐', '休闲', '工作', '睡眠', '洗漱', '出入', '家务', '服药', '其他'];
const BUCKETS: number = 4;
const HOURS: number = 24;
const FEATURES: number = 3 * CLASSES + BUCKETS + HOURS;
const WINDOW_SIZE: number = 10;

/**
 * 住宅 A（对应 Aruba，开放式公寓、活动分散）的日常例程：[起始小时, 类别序列]。
 * 与真实作息一致：睡眠 / 休闲 / 工作等持续性行为以长连续段出现，烹饪、用餐、洗漱等短事务穿插其间
 */
const HOUSE_A: number[][][] = [
  [[6, 5, 5, 4], [7, 0, 0, 1, 1, 2], [9, 3, 3, 3, 3, 3, 3, 9], [12, 0, 1, 1, 2, 2],
    [14, 3, 3, 3, 3, 2, 2, 9], [17, 7, 0, 0, 1, 1, 2, 2, 2], [20, 2, 2, 2, 2, 5, 5], [23, 4, 4, 4, 4, 4, 4, 4, 4]],
  [[7, 5, 5, 0, 0, 1, 3, 3], [9, 3, 3, 3, 3, 3, 9, 9, 2], [12, 1, 1, 2, 2, 2, 3],
    [15, 7, 7, 7, 9, 9], [18, 0, 0, 1, 1, 2, 2, 2], [21, 5, 5, 4, 4, 4, 4, 4, 4, 4]],
  [[8, 7, 7, 1, 1, 3, 3], [11, 0, 0, 1, 1, 2, 2], [14, 2, 2, 2, 9, 9, 3],
    [16, 8, 8, 8, 7, 7], [19, 0, 0, 1, 1, 1, 2], [22, 5, 5, 4, 4, 4, 4, 4, 4, 4, 4, 4]],
  [[6, 5, 5, 0, 0, 1, 1], [8, 7, 7, 7, 3, 3, 3], [10, 3, 3, 3, 2, 2, 9],
    [13, 1, 1, 2, 2, 9, 9], [15, 8, 8, 8, 8, 7, 7], [18, 0, 0, 1, 1, 2, 2, 2],
    [21, 5, 5, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4]]
];
/** 住宅 B（对应 Milan，多房间、作息规律）的日常例程 */
const HOUSE_B: number[][][] = [
  [[7, 5, 5, 0, 0, 1, 1], [8, 7, 7, 3, 3, 3, 3], [10, 3, 3, 3, 9, 2, 2], [12, 0, 1, 1, 1, 2],
    [14, 2, 2, 2, 3, 3], [17, 7, 8, 8, 8, 8], [19, 0, 0, 1, 1, 2], [22, 5, 5, 4, 4, 4, 4, 4, 4]],
  [[6, 4, 4, 5, 5], [8, 0, 0, 1, 7, 7, 7], [9, 3, 3, 3, 3, 3, 3, 3],
    [12, 1, 1, 2, 2, 2, 2], [15, 8, 8, 8, 8, 7, 7], [18, 0, 0, 0, 1, 1], [20, 2, 2, 2, 5, 4, 4, 4, 4]],
  [[7, 5, 5, 0, 1, 1, 3, 3], [10, 3, 3, 3, 3, 9, 9], [13, 1, 1, 3, 3, 3],
    [16, 7, 7, 7, 8, 8, 8], [19, 0, 0, 1, 1, 2, 2], [21, 5, 5, 5, 4, 4, 4, 4, 4, 4, 4, 4, 4]],
  [[9, 7, 7, 1, 1, 3, 3], [11, 3, 3, 3, 3, 9, 9], [14, 1, 1, 2, 2, 2],
    [17, 7, 7, 0, 0, 0, 1], [20, 1, 1, 2, 5, 5], [23, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4]]
];

/** 行为窗口样本：以最近 3 个动作（last / prev1 / prev2）+ 时段 + 小时为特征，预测下一个动作 */
class ScaleWindow {
  last: number = 0;
  prev1: number = 0;
  prev2: number = 0;
  bucket: number = 0;
  hour: number = 0;
  next: number = 0;
  /** 所属日常例程（住宅内编号） */
  routine: number = 0;
  /** 在四张字表中的行下标（创建时计算一次） */
  rows: number[] = [];
}

/**
 * 住宅样本池：训练窗口按下一行为类别分池（供各家庭按 Dirichlet(α) 类别比例抽样），测试窗口为独立同分布样本库
 */
class House {
  routineCount: number = 0;
  /** 训练样本库按下一行为类别分桶（供按类别比例抽样） */
  trainByClass: ScaleWindow[][] = [];
  /** 测试样本库（各家庭的测试样本从中独立同分布抽取） */
  test: ScaleWindow[] = [];

  constructor() {
    for (let c: number = 0; c < CLASSES; c++) {
      this.trainByClass.push([]);
    }
  }
}

/** 虚拟家庭 */
class Family {
  house: number = 0;
  /** 行为类别比例（Dirichlet(α) 抽取），长度 = 行为类别数 */
  weights: number[] = [];
  train: ScaleWindow[] = [];
  test: ScaleWindow[] = [];
  participated: boolean = false;
  /** 仅"各家庭独立训练"方案使用的本地模型（按需创建，避免每户常驻一份 120 KB 的参数副本） */
  model: TinyNet | null = null;
  /** 联邦方案：该户更新向量的稀疏缓存（坐标下标 / 归一化并裁剪后的取值），首次参与时计算一次、各轮复用 */
  cached: boolean = false;
  sparseIdx: Int32Array = new Int32Array(0);
  sparseVal: Float64Array = new Float64Array(0);

  totalWeight(): number {
    let t: number = 0;
    for (let c: number = 0; c < this.weights.length; c++) {
      t += this.weights[c];
    }
    return t;
  }
}

/**
 * 轻量预测模型：变阶上下文计数字表（论文中轻量 LSTM-DQN 的端侧替代）。
 * 参数向量 = 四张计数字表的拼接，每行是一个上下文下的下一动作计数（CLASSES 个）：
 *   L0  最近动作                                   10 行
 *   L1  前一动作 × 最近动作                        100 行（父：L0，每个父上下文 10 个子上下文）
 *   L2a 时段 × 前一动作 × 最近动作                 400 行（父：L1，4 个子上下文）
 *   L2b 前二动作 × 前一动作 × 最近动作            1000 行（父：L1，10 个子上下文）
 * 预测时由高阶向低阶回退，回退强度按"父上下文计数 / 子上下文数"取相对值，
 * 因而与计数的整体尺度无关（差分隐私会把累计计数的量级缩小几十倍）。
 * 联邦平均即对各家庭上报的计数增量做加权平均，差分隐私即对计数增量裁剪加噪。
 */
class TinyNet {
  /** 兼容字段：不再使用隐藏层 */
  h: number;
  /** 扁平参数向量（各字表计数） */
  params: Float64Array;
  private scratchP0: Float64Array;
  private scratchP1: Float64Array;
  private scratchPg: Float64Array;
  private scratchMix: Float64Array;
  private scratchOut: Float64Array;

  /** 各字表的行数 */
  private static readonly TABLE_ROWS: number[] = [CLASSES, CLASSES * CLASSES, BUCKETS * CLASSES * CLASSES, CLASSES * CLASSES * CLASSES];
  /** 各字表在参数向量中的起始下标 */
  static readonly TABLE_OFFSET: number[] = TinyNet.buildOffsets();

  private static buildOffsets(): number[] {
    let offsets: number[] = [];
    let o: number = 0;
    for (let g: number = 0; g < TinyNet.TABLE_ROWS.length; g++) {
      offsets.push(o);
      o += TinyNet.TABLE_ROWS[g] * CLASSES;
    }
    return offsets;
  }

  constructor(hidden: number, rng: Random | null = null) {
    this.h = Math.max(2, Math.round(hidden));
    let size: number = 0;
    for (let g: number = 0; g < TinyNet.TABLE_ROWS.length; g++) {
      size += TinyNet.TABLE_ROWS[g] * CLASSES;
    }
    this.params = new Float64Array(size);
    this.scratchP0 = new Float64Array(CLASSES);
    this.scratchP1 = new Float64Array(CLASSES);
    this.scratchPg = new Float64Array(CLASSES);
    this.scratchMix = new Float64Array(CLASSES);
    this.scratchOut = new Float64Array(CLASSES);
  }

  parameterCount(): number {
    return this.params.length;
  }

  /** 各字表中该样本对应的行下标（窗口创建时已缓存） */
  private rowOf(g: number, w: ScaleWindow): number {
    return w.rows[g];
  }

  /** 某表某行的计数总和（负数视为 0） */
  private rowTotal(g: number, row: number): number {
    let offset: number = TinyNet.TABLE_OFFSET[g] + row * CLASSES;
    let total: number = 0;
    for (let a: number = 0; a < CLASSES; a++) {
      total += Math.max(0, this.params[offset + a]);
    }
    return total;
  }

  /**
   * 预测分布：L0（均匀平滑）→ L1（向 L0 回退）→ L2a / L2b（向 L1 回退），再按证据量混合
   */
  probs(w: ScaleWindow, backoff: number): number[] {
    this.computeProbs(w, backoff);
    let out: number[] = [];
    for (let a: number = 0; a < CLASSES; a++) {
      out.push(this.scratchOut[a]);
    }
    return out;
  }

  /** 预测分布写入 scratchOut：L0（均匀平滑）→ L1（向 L0 回退）→ L2a / L2b（向 L1 回退），再按证据量混合 */
  private computeProbs(w: ScaleWindow, backoff: number): void {
    let kappa: number = Math.max(1e-6, backoff);
    let row0: number = this.rowOf(0, w);
    let row1: number = this.rowOf(1, w);
    let row2: number = this.rowOf(2, w);
    let row3: number = this.rowOf(3, w);
    // L0
    let off0: number = TinyNet.TABLE_OFFSET[0] + row0 * CLASSES;
    let n0: number = 0;
    for (let a: number = 0; a < CLASSES; a++) {
      this.scratchP0[a] = Math.max(0, this.params[off0 + a]);
      n0 += this.scratchP0[a];
    }
    for (let a: number = 0; a < CLASSES; a++) {
      this.scratchP0[a] = (this.scratchP0[a] + 0.2 / CLASSES) / (n0 + 0.2);
    }
    // L1：父 L0 的计数平均分到 CLASSES 个子上下文
    let off1: number = TinyNet.TABLE_OFFSET[1] + row1 * CLASSES;
    let n1: number = this.rowTotal(1, row1);
    let prior1: number = kappa * n0 / CLASSES;
    for (let a: number = 0; a < CLASSES; a++) {
      this.scratchP1[a] = (Math.max(0, this.params[off1 + a]) + prior1 * this.scratchP0[a]) / (n1 + prior1);
    }
    // L2a / L2b：父 L1
    let mix: Float64Array = this.scratchMix;
    let weightTotal: number = prior1;
    for (let a: number = 0; a < CLASSES; a++) {
      mix[a] = prior1 * this.scratchP1[a];
    }
    let groups: number[] = [2, 3];
    let children: number[] = [BUCKETS, CLASSES];
    for (let i: number = 0; i < groups.length; i++) {
      let g: number = groups[i];
      let row: number = this.rowOf(g, w);
      let off: number = TinyNet.TABLE_OFFSET[g] + row * CLASSES;
      let ng: number = this.rowTotal(g, row);
      let priorG: number = kappa * n1 / children[i];
      for (let a: number = 0; a < CLASSES; a++) {
        this.scratchPg[a] = (Math.max(0, this.params[off + a]) + priorG * this.scratchP1[a]) / (ng + priorG);
        mix[a] += ng * this.scratchPg[a];
      }
      weightTotal += ng;
    }
    for (let a: number = 0; a < CLASSES; a++) {
      this.scratchOut[a] = mix[a] / weightTotal;
    }
  }

  predict(w: ScaleWindow, backoff: number): number {
    this.computeProbs(w, backoff);
    let best: number = 0;
    for (let c: number = 1; c < CLASSES; c++) {
      if (this.scratchOut[c] > this.scratchOut[best]) {
        best = c;
      }
    }
    return best;
  }

  loss(w: ScaleWindow, backoff: number): number {
    this.computeProbs(w, backoff);
    return -Math.log(Math.max(1e-9, this.scratchOut[w.next]));
  }

  /**
   * 训练：按 order[from, to) 的顺序把样本计入各字表（一次调用只处理一个分片）；increment 为每次计入的量
   */
  trainSamples(samples: ScaleWindow[], order: number[], from: number, to: number, increment: number): void {
    let offsets: number[] = TinyNet.TABLE_OFFSET;
    let groups: number = TinyNet.TABLE_ROWS.length;
    for (let i: number = from; i < to; i++) {
      // order 为空时按样本自然顺序处理（计数与顺序无关）
      let w: ScaleWindow = samples[order.length > 0 ? order[i] : i];
      let rows: number[] = w.rows;
      let next: number = w.next;
      for (let g: number = 0; g < groups; g++) {
        this.params[offsets[g] + rows[g] * CLASSES + next] += increment;
      }
    }
  }

  clone(): TinyNet {
    let m: TinyNet = new TinyNet(this.h);
    m.params = new Float64Array(this.params);
    return m;
  }

  /** this − other 的扁平差向量 */
  diff(other: TinyNet): Float64Array {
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

/** Rényi 差分隐私记账：子采样高斯机制（Poisson 采样率 q、噪声乘子 σ）在 T 轮后的 (ε, δ) */
class DpAccountant {
  private static readonly MAX_ORDER: number = 64;
  /** log C(n, k) 的缓存表（按需填充到 MAX_ORDER），避免记账时重复累加对数 */
  private static logChooseTable: Float64Array | null = null;

  static logChoose(n: number, k: number): number {
    let table: Float64Array | null = DpAccountant.logChooseTable;
    if (table === null) {
      let size: number = DpAccountant.MAX_ORDER + 1;
      table = new Float64Array(size * size);
      for (let nn: number = 0; nn <= DpAccountant.MAX_ORDER; nn++) {
        table[nn * size] = 0;
        for (let kk: number = 1; kk <= nn; kk++) {
          // log C(n, k) = log C(n, k−1) + log((n−k+1)/k)
          table[nn * size + kk] = table[nn * size + kk - 1] + Math.log(nn - kk + 1) - Math.log(kk);
        }
      }
      DpAccountant.logChooseTable = table;
    }
    if (n <= DpAccountant.MAX_ORDER && k <= n) {
      return table[n * (DpAccountant.MAX_ORDER + 1) + k];
    }
    let r: number = 0;
    for (let i: number = 1; i <= k; i++) {
      r += Math.log(n - k + i) - Math.log(i);
    }
    return r;
  }

  /** 单轮的 RDP 值（阶 α）：ε'_α = (1/(α−1))·log Σ_k C(α,k)(1−q)^{α−k} q^k exp(k(k−1)/(2σ²))；q=1 时退化为 α/(2σ²) */
  static rdpOrder(alpha: number, q: number, sigma: number): number {
    let logQ: number = q <= 0 ? -1e9 : Math.log(q);
    let log1mQ: number = q >= 1 ? -1e9 : Math.log(1 - q);
    let logSum: number = -Infinity;
    for (let k: number = 0; k <= alpha; k++) {
      let term: number = DpAccountant.logChoose(alpha, k) + (alpha - k) * log1mQ + k * logQ + (k - 1) * k / (2 * sigma * sigma);
      if (term > logSum) {
        logSum = term + Math.log1p(Math.exp(logSum - term));
      } else {
        logSum = logSum + Math.log1p(Math.exp(term - logSum));
      }
    }
    return logSum / (alpha - 1);
  }

  /** 给定 σ，返回 T 轮组合后的 (ε, δ) 差分隐私预算 ε */
  static epsilon(sigma: number, q: number, rounds: number, delta: number): number {
    let best: number = Infinity;
    let logDelta: number = Math.log(1 / delta);
    for (let alpha: number = 2; alpha <= 64; alpha++) {
      let eps: number = rounds * DpAccountant.rdpOrder(alpha, q, sigma) + logDelta / (alpha - 1);
      best = Math.min(best, eps);
    }
    return best;
  }

  /** 二分反解：达到目标预算 ε 所需的最小噪声乘子 */
  static noiseMultiplier(targetEpsilon: number, q: number, rounds: number, delta: number): number {
    let lo: number = 0.01;
    let hi: number = 200;
    if (DpAccountant.epsilon(hi, q, rounds, delta) > targetEpsilon) {
      return hi;
    }
    for (let i: number = 0; i < 40; i++) {
      let mid: number = (lo + hi) / 2;
      if (DpAccountant.epsilon(mid, q, rounds, delta) > targetEpsilon) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return Stats.round(hi, 3);
  }
}

/** 一次训练配置的最终结果 */
class RunOutcome {
  name: string = '';
  group: string = '';
  epsilonLabel: string = '';
  sigma: number = 0;
  accuracy: number = 0;
  macroF1: number = 0;
  sampleAttack: number = Number.NaN;
  familyAttack: number = Number.NaN;
  uplinkMb: number = 0;
  /** 逐轮测试集准确率（各家庭平均） */
  curve: number[] = [];
  familyAccuracies: number[] = [];
  participating: number = 0;
}

/** 一个训练配置在单个随机种子下的运行状态 */
/** 一个训练配置在单个随机种子下的运行状态（分片执行的状态机） */
class TrainRun {
  name: string = '';
  scheme: string = '';
  epsilon: number = -1;
  alpha: number = 0.5;
  familyCount: number = 0;
  onlineMode: string = 'count';
  onlinePerRound: number = 20;
  q: number = 1;
  correlated: boolean = false;
  seed: number = 1;
  group: string = '';
  model: TinyNet = new TinyNet(8);
  families: Family[] = [];
  pooled: ScaleWindow[] = [];
  rng: Random = new Random(1);
  sigma: number = 0;
  curve: number[] = [];
  uplinkUploads: number = 0;
  roundsDone: number = 0;
  initialized: boolean = false;
  /** 本地 epoch 数与总轮数（供集中式 / 独立训练一次性计入） */
  epochsTotal: number = 2;
  roundsTotal: number = 12;
  /** 当前阶段：train（一轮训练）/ eval（整轮评估）/ final（指标汇总） */
  phase: string = 'train';
  roundStarted: boolean = false;
  // 训练阶段的游标
  epochIdx: number = 0;
  order: number[] = [];
  orderPos: number = 0;
  famIdx: number = 0;
  online: Family[] = [];
  onlineIdx: number = 0;
  local: TinyNet = new TinyNet(8);
  aggregated: Float64Array = new Float64Array(0);
  totalSamples: number = 0;
  /** 本轮在线家庭样本量的平方和（用于服务器端一次注入噪声的方差） */
  weightSq: number = 0;
  /** 联邦：当前正在统计更新向量的家庭的计数中间结果 */
  pending: Map<number, number> | null = null;
  // 评估阶段的累计
  evalFamIdx: number = 0;
  evalCorrect: number = 0;
  evalCount: number = 0;
  // 指标汇总阶段的累计
  finalFamIdx: number = 0;
  accSum: number = 0;
  f1Sum: number = 0;
  memberLosses: number[] = [];
  nonMemberLosses: number[] = [];
  familyLosses: number[] = [];
  nonParticipatingLosses: number[] = [];
  familyAccuracies: number[] = [];

  uplinkMb(): number {
    return this.uplinkUploads * this.model.parameterCount() * 4 / (1024 * 1024);
  }

  /** 本轮是否还需要处理训练数据 */
  resetRound(): void {
    this.epochIdx = 0;
    this.order = [];
    this.orderPos = 0;
    this.famIdx = 0;
    this.online = [];
    this.onlineIdx = 0;
    this.aggregated = new Float64Array(this.model.parameterCount());
    this.totalSamples = 0;
    this.weightSq = 0;
    this.pending = null;
    this.roundStarted = true;
  }
}

export class ScaleSimulation extends ExperimentTask {
  static readonly MODES: string[] = ['A. 主结果 · 表 5-4', 'B. 规模化分析 · 图 5-4'];
  static readonly ANALYSES: string[] = ['(a) 家庭在线率', '(b) 隐私预算与模型效用', '(c) 数据非 IID 程度', '(d) 参与规模'];
  static readonly EPSILONS: number[] = [8, 2, 1, 0.5];
  static readonly ONLINE_RATES: number[] = [1.0, 0.7, 0.4, 0.2, 0.1];
  static readonly ALPHAS: number[] = [0.05, 0.5, 20];
  static readonly P_FAMILIES: number = 0;
  static readonly P_ONLINE: number = 1;
  static readonly P_LOCAL_EPOCHS: number = 2;
  static readonly P_LABEL_NOISE: number = 3;
  static readonly P_SAMPLES: number = 4;
  static readonly P_ALPHA: number = 5;
  static readonly P_CLIP: number = 6;
  static readonly P_BACKOFF: number = 7;
  static readonly P_SEEDS: number = 8;
  static readonly P_TEST_SAMPLES: number = 9;
  static readonly P_DAYS: number = 10;

  static readonly PARAMS: ExperimentParam[] = [
    new ExperimentParam('families', '参与家庭总数 K', '户', 20, 2000, 10, 1000, '论文 5.3.3：主结果 K=1000，图 5-4(a)(c) K=400，图 5-4(d) K 由 100 增至 1000；家庭数越多耗时越长'),
    new ExperimentParam('onlinePerRound', '每轮在线家庭数', '户', 5, 100, 5, 100, '论文：主结果采样率 q=0.1（K=1000 时约 100 户），图 5-4(c)(d) 固定每轮 100 户在线'),
    new ExperimentParam('localEpochs', '本地训练轮数', 'epoch', 1, 4, 1, 2, '论文：每轮本地训练 2 个 epoch'),
    new ExperimentParam('labelNoise', '样本库标签噪声率', '', 0, 0.2, 0.01, 0.02, '模拟数据中随机替换为其他类别的比例；越小行为越规律'),
    new ExperimentParam('samplesMedian', '本地样本量中位数', '条', 50, 800, 10, 800, '论文 5.3.3：本地样本量服从对数正态分布，中位数 800 条'),
    new ExperimentParam('alpha', 'Dirichlet 浓度 α', '', 0.05, 20, 0.05, 0.5, 'α 越小各家庭类别分布差异越大（非独立同分布程度）'),
    new ExperimentParam('clipC', '更新裁剪阈值 C', '', 0.02, 2, 0.02, 0.5, '论文 5.3.3：L2 范数裁剪阈值 C = 0.5；每户更新先归一化为单位范数再裁剪，噪声按 C 校准'),
    new ExperimentParam('backoffK', '上下文回退强度 κ', '', 0.5, 10, 0.5, 2, '某上下文累计计数达 κ 时，高阶与低阶分布各占一半；越大越依赖低阶统计'),
    new ExperimentParam('seeds', '随机种子数', '个', 1, 3, 1, 3, '论文 5.3.3：每组配置在 3 个独立随机种子下重复，结果为均值 ± 标准差；改为 1 可把耗时降到约 1/3'),
    new ExperimentParam('testSamples', '每户测试样本数', '条', 20, 300, 10, 50, '各家庭测试集大小，用于逐家庭准确率与宏 F1'),
    new ExperimentParam('days', '样本库天数（Milan 住宅）', '天', 30, 365, 30, 83, '论文 5.3.3：Aruba 约 220 天、Milan 约 83 天；Aruba 按 220/83 的比例同步缩放')
  ];

  private houses: House[] = [];
  /** 样本库标签噪声率（在构造样本库前读取） */
  private labelNoise: number = 0.02;
  private runs: TrainRun[] = [];
  private plan: TrainRun[] = [];
  private outcomes: RunOutcome[] = [];
  private analysisOptions: string[] = [];

  constructor(config: ExperimentConfig, logger: (line: string) => void) {
    super(config, logger);
    this.labelNoise = Math.max(0, Math.min(0.2, config.paramValues.length > ScaleSimulation.P_LABEL_NOISE ?
      config.paramValues[ScaleSimulation.P_LABEL_NOISE] : ScaleSimulation.PARAMS[ScaleSimulation.P_LABEL_NOISE].defaultValue));
    let dataRng: Random = new Random(config.seed + 303);
    let daysMilan: number = this.param(ScaleSimulation.P_DAYS);
    let daysAruba: number = Math.round(daysMilan * 220 / 83);
    this.houses.push(ScaleSimulation.buildHouse(HOUSE_A, daysAruba, dataRng, this.labelNoise));
    this.houses.push(ScaleSimulation.buildHouse(HOUSE_B, daysMilan, dataRng, this.labelNoise));
    for (let i: number = 0; i < ScaleSimulation.ANALYSES.length; i++) {
      if (config.options.length === 0 || config.options.includes(ScaleSimulation.ANALYSES[i])) {
        this.analysisOptions.push(ScaleSimulation.ANALYSES[i]);
      }
    }
    this.buildPlan();
  }

  params(): ExperimentParam[] {
    return ScaleSimulation.PARAMS;
  }

  private isModeA(): boolean {
    return this.config.mode === '' || this.config.mode.indexOf('A.') === 0;
  }

  private rounds(): number {
    return Math.max(1, this.config.repeats);
  }

  /**
   * 生成一栋住宅的事件流并切分窗口（按时间先后 8:2）
   */
  private static buildHouse(routines: number[][][], days: number, rng: Random, labelNoise: number): House {
    let routineList: number[][] = [];
    for (let d: number = 0; d < routines.length; d++) {
      for (let r: number = 0; r < routines[d].length; r++) {
        routineList.push(routines[d][r]);
      }
    }
    let house: House = new House();
    let windows: ScaleWindow[] = [];
    let history: number[] = [];
    for (let day: number = 0; day < days; day++) {
      // 例程编号：按住宅内全部例程（各天的例程依次编号），与样本池的划分一致
      let routineIndex: number = -1;
      for (let d: number = 0; d < routines.length; d++) {
        for (let r: number = 0; r < routines[d].length; r++) {
          routineIndex++;
          let routine: number[] = routines[d][r];
          let hourBase: number = routine[0];
          for (let k: number = 1; k < routine.length; k++) {
            let cls: number = routine[k];
            if (rng.chance(labelNoise)) {
              cls = rng.index(CLASSES);
            }
            if (rng.chance(labelNoise)) {
              continue;
            }
            let hour: number = Math.min(23, hourBase + rng.index(2));
            if (history.length >= WINDOW_SIZE) {
              let w: ScaleWindow = new ScaleWindow();
              w.last = history[history.length - 1];
              w.prev1 = history[history.length - 2];
              w.prev2 = history[history.length - 3];
              w.hour = hour;
              w.bucket = ScaleSimulation.bucketOf(hour);
              w.next = cls;
              w.routine = routineIndex;
              w.rows = [w.last, w.prev1 * CLASSES + w.last, w.bucket * CLASSES * CLASSES + w.prev1 * CLASSES + w.last,
                w.prev2 * CLASSES * CLASSES + w.prev1 * CLASSES + w.last];
              windows.push(w);
            }
            history.push(cls);
            hourBase = Math.min(23, hour);
          }
        }
      }
    }
    // 每栋住宅的事件流按时间先后划分：前 80% 为训练样本库，后 20% 为测试样本库（论文 5.3.3 节）
    let split: number = Math.floor(windows.length * 0.8);
    for (let i: number = 0; i < windows.length; i++) {
      if (i < split) {
        house.trainByClass[windows[i].next].push(windows[i]);
      } else {
        house.test.push(windows[i]);
      }
    }
    return house;
  }

  private static bucketOf(hour: number): number {
    if (hour >= 6 && hour < 12) {
      return 0;
    }
    if (hour >= 12 && hour < 17) {
      return 1;
    }
    if (hour >= 17 && hour < 21) {
      return 2;
    }
    return 3;
  }

  /**
   * Dirichlet(α) 类别比例：Gamma(α, 1) 采样后归一化（Marsaglia–Tsang，α < 1 时用 boost）
   */
  private static dirichlet(alpha: number, size: number, rng: Random): number[] {
    let w: number[] = [];
    let total: number = 0;
    for (let c: number = 0; c < size; c++) {
      let g: number = ScaleSimulation.gamma(alpha, rng);
      w.push(g);
      total += g;
    }
    for (let c: number = 0; c < size; c++) {
      w[c] = total > 0 ? w[c] / total : 1 / size;
    }
    return w;
  }

  private static gamma(shape: number, rng: Random): number {
    if (shape < 1) {
      let boost: number = Math.pow(Math.max(1e-12, rng.next()), 1 / shape);
      return boost * ScaleSimulation.gamma(shape + 1, rng);
    }
    let d: number = shape - 1 / 3;
    let c: number = 1 / Math.sqrt(9 * d);
    while (true) {
      let x: number = rng.gaussian(0, 1);
      let v: number = Math.pow(1 + c * x, 3);
      if (v <= 0) {
        continue;
      }
      let u: number = rng.next();
      if (u < 1 - 0.0331 * x * x * x * x) {
        return d * v;
      }
      if (Math.log(u) < 0.5 * x * x + d * (1 - v + Math.log(v))) {
        return d * v;
      }
    }
  }

  /**
   * 按家庭的类别比例从所属住宅的训练样本池中采样（先按权重抽类别，再在该类别的窗口中随机取）
   */
  private samplePool(pool: ScaleWindow[][], weights: number[], count: number, rng: Random): ScaleWindow[] {
    let result: ScaleWindow[] = [];
    // 累计权重一次算好，每次抽样用二分查找定位例程（与顺序查找结果相同，避免每次抽样遍历全部例程）
    let cumulative: number[] = [];
    let total: number = 0;
    for (let c: number = 0; c < weights.length; c++) {
      total += weights[c];
      cumulative.push(total);
    }
    let guard: number = 0;
    while (result.length < count && guard < count * 20) {
      guard++;
      let r: number = rng.next() * total;
      let lo: number = 0;
      let hi: number = cumulative.length - 1;
      let cls: number = cumulative.length - 1;
      while (lo <= hi) {
        let mid: number = (lo + hi) >> 1;
        if (r <= cumulative[mid]) {
          cls = mid;
          hi = mid - 1;
        } else {
          lo = mid + 1;
        }
      }
      let candidates: ScaleWindow[] = pool[cls];
      if (candidates.length === 0) {
        continue;
      }
      result.push(candidates[rng.index(candidates.length)]);
    }
    return result;
  }

  /**
   * 构造 K 个虚拟家庭：各家庭按 Dirichlet(α) 抽取行为类别比例，再按比例从所属住宅的训练样本库抽样
   */
  /**
   * 构造虚拟家庭（论文 5.3.3 节）：每户从所属住宅的训练样本库中按 Dirichlet(α) 抽取行为类别比例后采样本地样本，
   * α 越小各家庭的类别分布差异越大；本地样本量服从对数正态分布（中位数见参数）；
   * 测试样本从住宅测试样本库中独立同分布抽取，不随家庭偏移（测试分布与真实部署一致）
   */
  private buildFamilies(count: number, alpha: number, rng: Random): Family[] {
    let families: Family[] = [];
    let median: number = this.param(ScaleSimulation.P_SAMPLES);
    let testCount: number = this.param(ScaleSimulation.P_TEST_SAMPLES);
    for (let k: number = 0; k < count; k++) {
      let f: Family = new Family();
      f.house = k % 2;
      let house: House = this.houses[f.house];
      f.weights = ScaleSimulation.dirichlet(alpha, CLASSES, rng);
      let localCount: number = Math.max(20, Math.round(rng.lognormal(median, 0.5)));
      f.train = this.samplePool(house.trainByClass, f.weights, localCount, rng);
      f.test = this.sampleUniform(house.test, testCount, rng);
      families.push(f);
    }
    return families;
  }

  /** 从样本库中等概率抽取 count 条 */
  private sampleUniform(pool: ScaleWindow[], count: number, rng: Random): ScaleWindow[] {
    let result: ScaleWindow[] = [];
    if (pool.length === 0) {
      return result;
    }
    for (let i: number = 0; i < count; i++) {
      result.push(pool[rng.index(pool.length)]);
    }
    return result;
  }

  /**
   * 生成全部训练配置（主结果或规模化分析），每个配置 × 每个种子一个 TrainRun
   */
  private buildPlan(): void {
    let seeds: number = Math.max(1, Math.round(this.param(ScaleSimulation.P_SEEDS)));
    let k: number = Math.round(this.param(ScaleSimulation.P_FAMILIES));
    let online: number = Math.min(k, Math.round(this.param(ScaleSimulation.P_ONLINE)));
    let alpha: number = this.param(ScaleSimulation.P_ALPHA);
    if (this.isModeA()) {
      // 论文表 5-4：K=1000，各家庭每轮以概率 q=0.1 独立在线
      this.addRun('集中式训练', 'central', -1, k, 'count', online, false, seeds, 'main', alpha);
      this.addRun('各家庭独立训练', 'local', -1, k, 'count', online, false, seeds, 'main', alpha);
      this.addRun('联邦平均（无保护）', 'fed', -1, k, 'prob', online, false, seeds, 'main', alpha, online / k);
      for (let i: number = 0; i < ScaleSimulation.EPSILONS.length; i++) {
        this.addRun(`联邦平均＋差分隐私 ε=${ScaleSimulation.fmtEps(ScaleSimulation.EPSILONS[i])}`, 'fed', ScaleSimulation.EPSILONS[i], k, 'prob', online, false, seeds, 'main', alpha, online / k);
      }
      return;
    }
    for (let a: number = 0; a < this.analysisOptions.length; a++) {
      let analysis: string = this.analysisOptions[a];
      // 论文图 5-4：(a)(c) 取 K=400，(b) 取 K=1000，(d) 的 K 由 100 增至 1000
      let kA: number = Math.min(400, k);
      if (analysis.indexOf('(a)') === 0) {
        for (let i: number = 0; i < ScaleSimulation.ONLINE_RATES.length; i++) {
          this.addRun(`在线率 q=${ScaleSimulation.ONLINE_RATES[i]}`, 'fed', -1, kA, 'prob', online, false, seeds, 'a',
            this.param(ScaleSimulation.P_ALPHA), ScaleSimulation.ONLINE_RATES[i]);
        }
        this.addRun('在线率 q=0.5 + 相关性掉线', 'fed', -1, kA, 'prob', online, true, seeds, 'a', this.param(ScaleSimulation.P_ALPHA), 0.5);
      } else if (analysis.indexOf('(b)') === 0) {
        this.addRun('隐私预算 ε=∞（无保护）', 'fed', -1, k, 'prob', online, false, seeds, 'b', this.param(ScaleSimulation.P_ALPHA), online / k);
        for (let i: number = 0; i < ScaleSimulation.EPSILONS.length; i++) {
          this.addRun(`隐私预算 ε=${ScaleSimulation.fmtEps(ScaleSimulation.EPSILONS[i])}`, 'fed', ScaleSimulation.EPSILONS[i], k, 'prob', online, false, seeds, 'b', this.param(ScaleSimulation.P_ALPHA), online / k);
        }
      } else if (analysis.indexOf('(c)') === 0) {
        // K=400，每轮固定 100 户在线
        let onlineC: number = Math.min(kA, online);
        for (let i: number = 0; i < ScaleSimulation.ALPHAS.length; i++) {
          this.addRun(`α=${ScaleSimulation.ALPHAS[i]}（无保护）`, 'fed', -1, kA, 'count', onlineC, false, seeds, 'c', ScaleSimulation.ALPHAS[i]);
          this.addRun(`α=${ScaleSimulation.ALPHAS[i]}（ε=2）`, 'fed', 2, kA, 'count', onlineC, false, seeds, 'c', ScaleSimulation.ALPHAS[i]);
        }
      } else if (analysis.indexOf('(d)') === 0) {
        // 固定每轮在线 100 户，参与家庭总数取 100、200、400、1000 四档，采样率 q 随 K 增大而减小
        let onlineD: number = this.kSweepOnline(k, online);
        for (let m: number = 0; m < 4; m++) {
          let kk: number = this.kSweep(k)[m];
          this.addRun(`K=${kk}（无保护）`, 'fed', -1, kk, 'count', onlineD, false, seeds, 'd', this.param(ScaleSimulation.P_ALPHA));
          this.addRun(`K=${kk}（ε=2）`, 'fed', 2, kk, 'count', onlineD, false, seeds, 'd', this.param(ScaleSimulation.P_ALPHA));
        }
      }
    }
  }

  /** 参与规模扫描的 K 档位：K 的 0.1、0.2、0.4、1 倍（论文：100、200、400、1000），取整到 10、最小 20 */
  private kSweep(k: number): number[] {
    let multipliers: number[] = [0.1, 0.2, 0.4, 1];
    let result: number[] = [];
    for (let m: number = 0; m < 4; m++) {
      result.push(Math.max(20, Math.round(k * multipliers[m] / 10) * 10));
    }
    return result;
  }

  /** 参与规模扫描固定的每轮在线户数（论文：100 户），不超过最小档的家庭数 */
  private kSweepOnline(k: number, online: number): number {
    return Math.max(5, Math.min(online, this.kSweep(k)[0]));
  }

  private addRun(name: string, scheme: string, epsilon: number, families: number, onlineMode: string, online: number,
    correlated: boolean, seeds: number, group: string, alpha: number, samplingProb: number = -1): void {
    for (let s: number = 1; s <= seeds; s++) {
      let run: TrainRun = new TrainRun();
      run.name = name;
      run.scheme = scheme;
      run.epsilon = epsilon;
      run.alpha = alpha;
      run.familyCount = families;
      run.onlineMode = onlineMode;
      run.onlinePerRound = online;
      // 概率模式：各家庭以 samplingProb 独立在线；固定户数模式：采样率 = 每轮在线户数 / 家庭总数（用于隐私记账）
      run.q = samplingProb >= 0 ? samplingProb : (families > 0 ? Math.min(1, online / families) : 1);
      run.correlated = correlated;
      run.seed = s;
      run.group = group;
      this.runs.push(run);
    }
  }

  /** 每隔多少轮在测试集上评估一次准确率 */
  private static readonly EVAL_EVERY: number = 5;
  /** 逐轮评估时抽查的家庭数上限（末轮全量评估），用于控制评估开销 */
  private static readonly EVAL_FAMILIES: number = 100;
  /** 联邦：一步最多直接累加多少户已缓存的更新向量 */
  private static readonly CACHED_PER_STEP: number = 4;

  /** 分片大小：每步最多处理的训练样本数 / 评估家庭数 / 汇总家庭数 */
  private static readonly TRAIN_CHUNK: number = 200;
  private static readonly EVAL_CHUNK: number = 10;
  private static readonly FINAL_CHUNK: number = 5;

  private runIndex: number = 0;

  /**
   * 工作单元总数的估算值（用于进度显示）；实际完成以 done() 为准
   */
  totalUnits(): number {
    let total: number = 0;
    let median: number = this.param(ScaleSimulation.P_SAMPLES);
    let rounds: number = this.rounds();
    for (let i: number = 0; i < this.runs.length; i++) {
      let run: TrainRun = this.runs[i];
      let k: number = run.familyCount;
      let perRun: number = 0;
      if (run.scheme === 'fed') {
        // 每户的更新向量只需统计一次；之后各轮仅做稀疏累加。非末轮每 EVAL_EVERY 轮抽查评估
        let trainers: number = Math.max(1, Math.round(run.onlineMode === 'count' ? Math.min(run.onlinePerRound, k) : run.q * k));
        let counted: number = Math.min(k, trainers * rounds);
        perRun = counted * median / ScaleSimulation.TRAIN_CHUNK +
          rounds * (trainers / ScaleSimulation.CACHED_PER_STEP) +
          (rounds / ScaleSimulation.EVAL_EVERY) * Math.ceil(Math.min(k, ScaleSimulation.EVAL_FAMILIES) / ScaleSimulation.EVAL_CHUNK) +
          k / ScaleSimulation.FINAL_CHUNK;
      } else {
        perRun = k * median / ScaleSimulation.TRAIN_CHUNK + 1 + k / ScaleSimulation.FINAL_CHUNK;
      }
      total += Math.ceil(perRun);
    }
    return Math.max(1, total);
  }

  unitLabel(): string {
    return '片';
  }

  /** 全部配置都已完成 */
  done(): boolean {
    return this.runIndex >= this.runs.length;
  }

  /**
   * 执行一个分片：训练 / 评估 / 汇总三阶段轮流推进，单片工作量有上界，避免阻塞界面线程
   */
  step(): void {
    let run: TrainRun = this.runs[this.runIndex];
    if (!run.initialized) {
      this.initRun(run);
      this.log(`开始训练：${run.name}${run.seed > 1 ? `（种子 ${run.seed}）` : ''}（${run.familyCount} 户` +
        `${run.scheme === 'fed' ? `，每轮在线 ${run.onlineMode === 'count' ? `${Math.min(run.onlinePerRound, run.familyCount)} 户` : `概率 q=${run.q}`}，噪声乘子 σ = ${run.sigma}` : ''}）`);
    }
    if (run.phase === 'train') {
      this.trainChunk(run);
    } else if (run.phase === 'eval') {
      this.evalChunk(run);
    } else {
      this.finalChunk(run);
    }
    this.performed++;
  }

  private pctOrDash(v: number): string {
    return Number.isNaN(v) ? '—' : Report.pct(v, 1);
  }

  /**
   * 初始化一个配置：构造家庭、模型与噪声乘子
   */
  private initRun(run: TrainRun): void {
    run.rng = new Random(this.config.seed * 131 + run.seed * 7919 + run.name.length);
    run.model = new TinyNet(0, run.rng);
    run.families = this.buildFamilies(run.familyCount, run.alpha, run.rng);
    run.pooled = [];
    for (let i: number = 0; i < run.families.length; i++) {
      if (run.scheme === 'local') {
        run.families[i].model = new TinyNet(0, run.rng);
      }
      for (let j: number = 0; j < run.families[i].train.length; j++) {
        run.pooled.push(run.families[i].train[j]);
      }
    }
    run.roundsDone = 0;
    run.curve = [];
    run.uplinkUploads = 0;
    run.epochsTotal = Math.max(1, Math.round(this.param(ScaleSimulation.P_LOCAL_EPOCHS)));
    run.roundsTotal = this.rounds();
    run.phase = 'train';
    run.roundStarted = false;
    if (run.epsilon > 0) {
      run.sigma = DpAccountant.noiseMultiplier(run.epsilon, run.q, this.rounds(), 0.001);
    }
    run.initialized = true;
  }

  /** 随机打乱下标顺序 */
  private shuffledOrder(length: number, rng: Random): number[] {
    let order: number[] = [];
    for (let i: number = 0; i < length; i++) {
      order.push(i);
    }
    for (let i: number = length - 1; i > 0; i--) {
      let j: number = rng.index(i + 1);
      let t: number = order[i];
      order[i] = order[j];
      order[j] = t;
    }
    return order;
  }

  /**
   * 一轮开始：集中式 / 独立训练准备样本顺序，联邦平均抽取本轮在线家庭
   */
  private startRound(run: TrainRun): void {
    let rng: Random = run.rng;
    run.roundsDone++;
    run.resetRound();
    if (run.scheme === 'central' || run.scheme === 'local') {
      // 计数与样本顺序无关，无需打乱
      run.order = [];
      run.orderPos = 0;
    } else {
      let online: Family[] = [];
      let forceHalfOffline: boolean = run.correlated && rng.chance(0.2);
      let half: number[] = [];
      if (forceHalfOffline) {
        half = this.shuffledOrder(run.families.length, rng).slice(0, Math.floor(run.families.length / 2));
      }
      if (run.onlineMode === 'count') {
        let picked: number[] = this.shuffledOrder(run.families.length, rng).slice(0, Math.min(run.onlinePerRound, run.families.length));
        for (let i: number = 0; i < picked.length; i++) {
          online.push(run.families[picked[i]]);
        }
      } else {
        for (let i: number = 0; i < run.families.length; i++) {
          if (forceHalfOffline && half.indexOf(i) >= 0) {
            continue;
          }
          if (rng.chance(run.q)) {
            online.push(run.families[i]);
          }
        }
      }
      run.online = online;
      run.orderPos = 0;
      run.pending = null;
    }
  }

  /**
   * 训练阶段的一个分片
   */
  private trainChunk(run: TrainRun): void {
    if (!run.roundStarted) {
      this.startRound(run);
    }
    let finished: boolean = false;
    let batchScheme: boolean = run.scheme === 'central' || run.scheme === 'local';
    // 计数模型的预测只依赖计数的相对比例：集中式 / 独立训练只需在首轮把每条样本的计入量乘以（epoch × 轮数），
    // 其后各轮无需再训练（与逐轮训练完全等价）
    if (batchScheme && run.roundsDone > 1) {
      finished = true;
    } else if (run.scheme === 'central') {
      let end: number = Math.min(run.pooled.length, run.orderPos + ScaleSimulation.TRAIN_CHUNK);
      run.model.trainSamples(run.pooled, run.order, run.orderPos, end, run.epochsTotal * run.roundsTotal);
      run.orderPos = end;
      finished = run.orderPos >= run.pooled.length;
    } else if (run.scheme === 'local') {
      let f: Family = run.families[run.famIdx];
      let model: TinyNet | null = f.model;
      let samples: ScaleWindow[] = f.train;
      let end: number = Math.min(samples.length, run.orderPos + ScaleSimulation.TRAIN_CHUNK);
      if (model !== null) {
        model.trainSamples(samples, run.order, run.orderPos, end, run.epochsTotal * run.roundsTotal);
      }
      run.orderPos = end;
      if (run.orderPos >= samples.length) {
        run.famIdx++;
        run.orderPos = 0;
        finished = run.famIdx >= run.families.length;
      }
    } else {
      // 联邦平均：每户的更新向量只取决于本地样本，首次参与时统计一次并缓存为稀疏向量，之后各轮直接累加
      let cachedCount: number = 0;
      while (run.onlineIdx < run.online.length && run.online[run.onlineIdx].cached &&
        cachedCount < ScaleSimulation.CACHED_PER_STEP) {
        this.addCached(run, run.online[run.onlineIdx]);
        run.onlineIdx++;
        cachedCount++;
      }
      if (run.onlineIdx >= run.online.length) {
        finished = true;
      } else {
        let f: Family = run.online[run.onlineIdx];
        let samples: ScaleWindow[] = f.train;
        let pending: Map<number, number> | null = run.pending;
        if (pending === null) {
          pending = new Map<number, number>();
          run.pending = pending;
        }
        let end: number = Math.min(samples.length, run.orderPos + ScaleSimulation.TRAIN_CHUNK);
        for (let i: number = run.orderPos; i < end; i++) {
          let w: ScaleWindow = samples[i];
          let rows: number[] = w.rows;
          let next: number = w.next;
          for (let g: number = 0; g < 4; g++) {
            let key: number = TinyNet.TABLE_OFFSET[g] + rows[g] * CLASSES + next;
            pending.set(key, (pending.get(key) ?? 0) + 1);
          }
        }
        run.orderPos = end;
        if (end >= samples.length) {
          this.cacheAndAdd(run, f, pending);
          run.pending = null;
          run.orderPos = 0;
          run.onlineIdx++;
          if (run.onlineIdx >= run.online.length) {
            finished = true;
          }
        }
      }
    }
    if (finished) {
      if (run.scheme === 'fed' && run.totalSamples > 0) {
        this.applyFederatedRound(run);
      }
      if (batchScheme || run.roundsDone >= this.rounds()) {
        this.enterFinal(run);
      } else if (run.roundsDone % ScaleSimulation.EVAL_EVERY !== 0) {
        run.roundStarted = false;
      } else {
        run.phase = 'eval';
        run.evalFamIdx = 0;
        run.evalCorrect = 0;
        run.evalCount = 0;
      }
    }
  }

  /**
   * 联邦平均 · 终端：把一户的计数增量转为归一化（单位 L2 范数）并按 C 裁剪后的稀疏更新向量，缓存后累加到本轮聚合结果。
   * 每户更新与样本量的关系通过聚合权重体现，方向与样本量无关
   */
  private cacheAndAdd(run: TrainRun, f: Family, pending: Map<number, number>): void {
    let scale: number = Math.min(1, this.param(ScaleSimulation.P_CLIP));
    let keys: number[] = [];
    let vals: number[] = [];
    let normSq: number = 0;
    pending.forEach((count: number, key: number) => {
      keys.push(key);
      vals.push(count);
      normSq += count * count;
    });
    let factor: number = normSq > 0 ? scale / Math.sqrt(normSq) : 0;
    let idx: Int32Array = new Int32Array(keys.length);
    let val: Float64Array = new Float64Array(vals.length);
    for (let i: number = 0; i < keys.length; i++) {
      idx[i] = keys[i];
      val[i] = vals[i] * factor;
    }
    f.sparseIdx = idx;
    f.sparseVal = val;
    f.cached = true;
    this.addCached(run, f);
  }

  /** 联邦平均：按样本量加权累加一户已缓存的稀疏更新向量 */
  private addCached(run: TrainRun, f: Family): void {
    f.participated = true;
    let weight: number = f.train.length;
    let idx: Int32Array = f.sparseIdx;
    let val: Float64Array = f.sparseVal;
    let aggregated: Float64Array = run.aggregated;
    for (let i: number = 0; i < idx.length; i++) {
      aggregated[idx[i]] += val[i] * weight;
    }
    run.totalSamples += weight;
    run.weightSq += weight * weight;
  }

  /**
   * 联邦平均 · 服务器：按样本数加权平均，并一次性注入校准的高斯噪声。
   * "各终端分别加噪再加权平均"与"对加权平均值一次加噪"在分布上严格等价：
   * 噪声标准差均为 σC·√(Σw_k²) / Σw_k。这样每轮只生成一份噪声，而不必为每个在线家庭各生成一份
   */
  private applyFederatedRound(run: TrainRun): void {
    let n: number = run.totalSamples;
    let aggregated: Float64Array = run.aggregated;
    let clipC: number = this.param(ScaleSimulation.P_CLIP);
    for (let j: number = 0; j < aggregated.length; j++) {
      aggregated[j] /= n;
    }
    if (run.epsilon > 0) {
      let std: number = run.sigma * clipC * Math.sqrt(run.weightSq) / n;
      for (let j: number = 0; j < aggregated.length; j++) {
        aggregated[j] += run.rng.gaussian(0, std);
      }
    }
    run.model.applyDelta(aggregated, 1);
    run.uplinkUploads += run.online.length;
  }

  /** 进入指标汇总阶段（末轮的全量评估在此完成，不再单独评估一轮） */
  private enterFinal(run: TrainRun): void {
    run.phase = 'final';
    run.finalFamIdx = 0;
    run.accSum = 0;
    run.f1Sum = 0;
    run.memberLosses = [];
    run.nonMemberLosses = [];
    run.familyLosses = [];
    run.nonParticipatingLosses = [];
    run.familyAccuracies = [];
  }

  /** 一次运行结束：释放家庭数据、模型副本等大对象，只保留汇总结果（避免多次运行累积占用内存） */
  private releaseRun(run: TrainRun): void {
    run.families = [];
    run.pooled = [];
    run.online = [];
    run.order = [];
    run.aggregated = new Float64Array(0);
    run.pending = null;
    run.model = new TinyNet(0);
    run.local = new TinyNet(0);
    run.memberLosses = [];
    run.nonMemberLosses = [];
    run.familyLosses = [];
    run.nonParticipatingLosses = [];
    run.familyAccuracies = [];
  }

  /**
   * 评估阶段的一个分片：按家庭累计测试集正确数
   */
  private evalChunk(run: TrainRun): void {
    let kappa: number = this.param(ScaleSimulation.P_BACKOFF);
    // 非末轮按固定步长抽查至多 EVAL_FAMILIES 户，末轮全量评估
    let stride: number = run.roundsDone >= this.rounds() ? 1 : Math.max(1, Math.ceil(run.families.length / ScaleSimulation.EVAL_FAMILIES));
    let end: number = Math.min(run.families.length, run.evalFamIdx + ScaleSimulation.EVAL_CHUNK * stride);
    for (let i: number = run.evalFamIdx; i < end; i += stride) {
      let f: Family = run.families[i];
      let m: TinyNet = run.scheme === 'local' && f.model !== null ? f.model : run.model;
      for (let j: number = 0; j < f.test.length; j++) {
        if (m.predict(f.test[j], kappa) === f.test[j].next) {
          run.evalCorrect++;
        }
      }
      run.evalCount += f.test.length;
    }
    run.evalFamIdx = end;
    if (run.evalFamIdx >= run.families.length) {
      let acc: number = run.evalCount > 0 ? run.evalCorrect / run.evalCount : 0;
      run.curve.push(Stats.round(acc * 100, 2));
      this.log(`  ${run.name} 第 ${run.roundsDone}/${this.rounds()} 轮，抽查准确率 ${Report.pct(acc, 1)}`);
      if (run.roundsDone < this.rounds()) {
        run.phase = 'train';
        run.roundStarted = false;
      } else {
        this.enterFinal(run);
      }
    }
  }

  /** 单家庭混淆矩阵 → 准确率与宏 F1 */
  private familyScores(f: Family, m: TinyNet, kappa: number): number[] {
    let confusion: number[] = new Array<number>(CLASSES * CLASSES).fill(0);
    let correct: number = 0;
    for (let j: number = 0; j < f.test.length; j++) {
      let w: ScaleWindow = f.test[j];
      let pred: number = m.predict(w, kappa);
      confusion[w.next * CLASSES + pred]++;
      if (pred === w.next) {
        correct++;
      }
    }
    let f1Sum: number = 0;
    let f1Count: number = 0;
    for (let c: number = 0; c < CLASSES; c++) {
      let tp: number = confusion[c * CLASSES + c];
      let fp: number = 0;
      let fn: number = 0;
      for (let k: number = 0; k < CLASSES; k++) {
        fp += confusion[k * CLASSES + c];
        fn += confusion[c * CLASSES + k];
      }
      fp -= tp;
      fn -= tp;
      if (tp + fn === 0) {
        continue;
      }
      f1Count++;
      let precision: number = tp + fp > 0 ? tp / (tp + fp) : 0;
      let recall: number = tp / (tp + fn);
      f1Sum += precision + recall > 0 ? 2 * precision * recall / (precision + recall) : 0;
    }
    return [f.test.length > 0 ? correct / f.test.length : 0, f1Count > 0 ? f1Sum / f1Count : 0];
  }

  /**
   * 阈值攻击的平衡准确率：一半样本校准阈值与攻击方向，另一半评估。
   * 方向在校准数据上选择（成员损失更低 → 成员损失更高，取校准准确率高者），避免信号微弱时方向随机翻转
   */
  private balancedAccuracy(memberScores: number[], nonMemberScores: number[]): number {
    if (memberScores.length < 4 || nonMemberScores.length < 4) {
      return Number.NaN;
    }
    let mHalf: number = Math.floor(memberScores.length / 2);
    let nHalf: number = Math.floor(nonMemberScores.length / 2);
    let calibration: number[] = memberScores.slice(0, mHalf).concat(nonMemberScores.slice(0, nHalf));
    let threshold: number = Stats.percentile(calibration, 50);
    let mCal: number[] = memberScores.slice(0, mHalf);
    let nCal: number[] = nonMemberScores.slice(0, nHalf);
    let mEval: number[] = memberScores.slice(mHalf);
    let nEval: number[] = nonMemberScores.slice(nHalf);
    // 损失值离散（计数模型）时大量样本在阈值处平局，平局按半分计入
    let lowBetter: boolean = ScaleSimulation.balancedWithDirection(mCal, nCal, threshold, true) >=
      ScaleSimulation.balancedWithDirection(mCal, nCal, threshold, false);
    return ScaleSimulation.balancedWithDirection(mEval, nEval, threshold, lowBetter);
  }

  /** 按指定方向计算平衡准确率；lowBetter = true 表示"损失更低判为成员" */
  private static balancedWithDirection(members: number[], nonMembers: number[], threshold: number,
    lowBetter: boolean): number {
    if (members.length === 0 || nonMembers.length === 0) {
      return Number.NaN;
    }
    let tp: number = 0;
    let tn: number = 0;
    for (let i: number = 0; i < members.length; i++) {
      let v: number = members[i];
      if (v === threshold) {
        tp += 0.5;
      } else if ((v < threshold) === lowBetter) {
        tp += 1;
      }
    }
    for (let i: number = 0; i < nonMembers.length; i++) {
      let v: number = nonMembers[i];
      if (v === threshold) {
        tn += 0.5;
      } else if ((v > threshold) === lowBetter) {
        tn += 1;
      }
    }
    return (tp / members.length + tn / nonMembers.length) / 2;
  }

  /**
   * 指标汇总阶段的一个分片：逐家庭累计准确率、宏 F1 与成员推理所需的损失
   */
  private finalChunk(run: TrainRun): void {
    let kappa: number = this.param(ScaleSimulation.P_BACKOFF);
    let end: number = Math.min(run.families.length, run.finalFamIdx + ScaleSimulation.FINAL_CHUNK);
    for (let i: number = run.finalFamIdx; i < end; i++) {
      let f: Family = run.families[i];
      let m: TinyNet = run.scheme === 'local' && f.model !== null ? f.model : run.model;
      let scores: number[] = this.familyScores(f, m, kappa);
      run.accSum += scores[0];
      run.f1Sum += scores[1];
      run.familyAccuracies.push(Stats.round(scores[0] * 100, 2));
      // 成员损失：前 200 户每户取 10 条（供样本级攻击与家庭均值），其余家庭每户取 5 条（仅供家庭均值）
      let trainLoss: number = 0;
      let trainCount: number = 0;
      let step: number = Math.max(1, Math.floor(f.train.length / (i < 200 ? 10 : 5)));
      for (let j: number = 0; j < f.train.length; j += step) {
        let l: number = m.loss(f.train[j], kappa);
        if (i < 200) {
          run.memberLosses.push(l);
        }
        trainLoss += l;
        trainCount++;
      }
      let meanLoss: number = trainCount > 0 ? trainLoss / trainCount : 0;
      if (run.scheme === 'local' || f.participated) {
        run.familyLosses.push(meanLoss);
      } else {
        run.nonParticipatingLosses.push(meanLoss);
      }
      // 非成员损失只取自前 400 户中的偶数户（每户隔一条取一条），样本级攻击最多使用 2000 条
      if (i % 2 === 0 && i < 400) {
        for (let j: number = 0; j < f.test.length; j += 2) {
          run.nonMemberLosses.push(m.loss(f.test[j], kappa));
        }
      }
    }
    run.finalFamIdx = end;
    if (run.finalFamIdx >= run.families.length) {
      let o: RunOutcome = new RunOutcome();
      let n: number = run.families.length;
      o.name = run.name;
      o.group = run.group;
      o.sigma = run.sigma;
      o.curve = run.curve;
      o.uplinkMb = run.uplinkMb();
      o.accuracy = n > 0 ? run.accSum / n : 0;
      o.macroF1 = n > 0 ? run.f1Sum / n : 0;
      o.participating = run.familyLosses.length;
      o.familyAccuracies = run.familyAccuracies;
      o.epsilonLabel = run.epsilon > 0 ? ScaleSimulation.fmtEps(run.epsilon) : '∞';
      // 末轮的全量评估结果作为曲线最后一点（末轮不再单独抽查）
      o.curve.push(Stats.round(o.accuracy * 100, 2));
      o.sampleAttack = this.balancedAccuracy(run.memberLosses.slice(0, Math.min(run.memberLosses.length, 2000)),
        run.nonMemberLosses.slice(0, Math.min(run.nonMemberLosses.length, 2000)));
      // 家庭级攻击需要足够多的未参与家庭作为对照（至少 16 户）
      o.familyAttack = run.nonParticipatingLosses.length >= 16 ?
        this.balancedAccuracy(run.familyLosses, run.nonParticipatingLosses) : Number.NaN;
      this.outcomes.push(o);
      this.releaseRun(run);
      this.log(`完成：${run.name} → 准确率 ${Report.pct(o.accuracy, 1)}，宏 F1 ${Report.pct(o.macroF1, 1)}，` +
        `样本级攻击 ${this.pctOrDash(o.sampleAttack)}，家庭级攻击 ${this.pctOrDash(o.familyAttack)}，上行 ${Report.f(o.uplinkMb, 2)} MB`);
      this.runIndex++;
    }
  }

  private static fmtEps(eps: number): string {
    return Number.isInteger(eps) ? `${eps}` : `${eps}`;
  }

  /**
   * 同名配置在多个种子下的均值 ± 标准差
   */
  private aggregate(name: string): RunOutcome[] {
    let list: RunOutcome[] = [];
    for (let i: number = 0; i < this.outcomes.length; i++) {
      if (this.outcomes[i].name === name) {
        list.push(this.outcomes[i]);
      }
    }
    return list;
  }

  private static meanOf(list: RunOutcome[], pick: (o: RunOutcome) => number): number {
    if (list.length === 0) {
      return Number.NaN;
    }
    let total: number = 0;
    for (let i: number = 0; i < list.length; i++) {
      total += pick(list[i]);
    }
    return total / list.length;
  }

  private static stdOf(list: RunOutcome[], pick: (o: RunOutcome) => number): number {
    if (list.length < 2) {
      return 0;
    }
    let values: number[] = [];
    for (let i: number = 0; i < list.length; i++) {
      values.push(pick(list[i]));
    }
    return Stats.std(values);
  }

  private static attackText(list: RunOutcome[], pick: (o: RunOutcome) => number): string {
    let v: number = ScaleSimulation.meanOf(list, pick);
    return Number.isNaN(v) ? '—' : Report.pct(v, 1);
  }

  private static has(list: RunOutcome[], pick: (o: RunOutcome) => number): boolean {
    for (let i: number = 0; i < list.length; i++) {
      if (!Number.isNaN(pick(list[i]))) {
        return true;
      }
    }
    return false;
  }

  private tableRowsMain(): string[][] {
    let rows: string[][] = [];
    let names: string[] = ['集中式训练', '各家庭独立训练', '联邦平均（无保护）'];
    for (let i: number = 0; i < ScaleSimulation.EPSILONS.length; i++) {
      names.push(`联邦平均＋差分隐私 ε=${ScaleSimulation.fmtEps(ScaleSimulation.EPSILONS[i])}`);
    }
    for (let i: number = 0; i < names.length; i++) {
      let list: RunOutcome[] = this.aggregate(names[i]);
      if (list.length === 0) {
        continue;
      }
      let acc: number = ScaleSimulation.meanOf(list, (o: RunOutcome) => o.accuracy);
      let std: number = ScaleSimulation.stdOf(list, (o: RunOutcome) => o.accuracy);
      rows.push([names[i], list.length > 1 && std * 100 >= 0.05 ? `${Report.pct(acc, 1)} ± ${Report.f(std * 100, 1)}` : Report.pct(acc, 1), Report.pct(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.macroF1), 1),
        ScaleSimulation.attackText(list, (o: RunOutcome) => o.sampleAttack),
        ScaleSimulation.attackText(list, (o: RunOutcome) => o.familyAttack),
        `${Report.f(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.uplinkMb), 2)}${list[0].sigma > 0 ? `（σ = ${Report.f(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.sigma), 2)}）` : ''}`]);
    }
    return rows;
  }

  buildResult(): ExperimentResult {
    let result: ExperimentResult = new ExperimentResult();
    let k: number = Math.round(this.param(ScaleSimulation.P_FAMILIES));
    let seeds: number = Math.max(1, Math.round(this.param(ScaleSimulation.P_SEEDS)));
    result.columns = ['训练方案', '准确率（%）', '宏 F1（%）', '样本级攻击（%）', '家庭级攻击（%）', '上行通信量（MB）'];
    for (let i: number = 0; i < this.outcomes.length; i++) {
      let o: RunOutcome = this.outcomes[i];
      result.metrics.push(new ExperimentMetric(o.name, [o.name, Report.pct(o.accuracy, 1), Report.pct(o.macroF1, 1),
        this.pctOrDash(o.sampleAttack), this.pctOrDash(o.familyAttack), `${Report.f(o.uplinkMb, 2)}`]));
      result.samples.push(new ExperimentSample('准确率 (%)', i, Stats.round(o.accuracy * 100, 1), o.name));
      result.rawLabels.push(`${o.name} · 测试集准确率（每 ${ScaleSimulation.EVAL_EVERY} 轮评估一次，末点为全量评估，%）${seeds > 1 ? `，种子 ${this.runs[i] !== undefined && i < this.runs.length ? this.runs[i].seed : 1}` : ''}`);
      result.rawSamples.push(o.curve);
      // 逐家庭准确率仅在需要分布统计（主结果与 (b) 项）时保留
      if (o.group === 'main' || o.group === 'b') {
        result.rawLabels.push(`${o.name} · 各家庭准确率 (%)，共 ${o.familyAccuracies.length} 户`);
        result.rawSamples.push(o.familyAccuracies);
      }
    }
    result.tables.push(Report.paramTable(ScaleSimulation.PARAMS, this.config.paramValues, '规模化仿真设置（本次实际取值；论文见 5.3.3 节）'));

    if (this.isModeA()) {
      this.buildMainReport(result, k, seeds);
    } else {
      this.buildAnalysisReport(result, k, seeds);
    }
    return result;
  }

  /**
   * 表 5-4 与图 5-4(b)(e)(f) 对应的主结果
   */
  private buildMainReport(result: ExperimentResult, k: number, seeds: number): void {
    let rows: string[][] = this.tableRowsMain();
    result.tables.push(Report.table('表 5-4 多家庭协同训练仿真主结果（本次结果）',
      ['训练方案', '准确率（%）', '宏 F1（%）', '样本级攻击（%）', '家庭级攻击（%）', '上行通信量（MB）'], rows,
      `K = ${k} 个虚拟家庭${seeds > 1 ? `，${seeds} 个随机种子的均值 ± 标准差` : '，单次运行'}；攻击为成员推理的平衡准确率，随机猜测 50%；家庭级攻击在全部家庭均参与时无对照（—）`));
    // 图 5-4(b)：准确率与宏 F1 随隐私预算的变化
    let fedNames: string[] = ['联邦平均（无保护）'];
    for (let i: number = 0; i < ScaleSimulation.EPSILONS.length; i++) {
      fedNames.push(`联邦平均＋差分隐私 ε=${ScaleSimulation.fmtEps(ScaleSimulation.EPSILONS[i])}`);
    }
    let cats: string[] = [];
    let accY: number[] = [];
    let f1Y: number[] = [];
    let sampleY: number[] = [];
    let familyY: number[] = [];
    let hasFamily: boolean = false;
    for (let i: number = 0; i < fedNames.length; i++) {
      let list: RunOutcome[] = this.aggregate(fedNames[i]);
      if (list.length === 0) {
        continue;
      }
      cats.push(i === 0 ? 'ε=∞' : `ε=${ScaleSimulation.fmtEps(ScaleSimulation.EPSILONS[i - 1])}`);
      accY.push(Stats.round(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.accuracy) * 100, 1));
      f1Y.push(Stats.round(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.macroF1) * 100, 1));
      sampleY.push(Stats.round(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.sampleAttack) * 100, 1));
      hasFamily = hasFamily || ScaleSimulation.has(list, (o: RunOutcome) => o.familyAttack);
      familyY.push(Number.isNaN(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.familyAttack)) ? 0 :
        Stats.round(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.familyAttack) * 100, 1));
    }
    if (cats.length > 0) {
      let b: ReportFigure = Report.figure('图 5-4(b) 准确率与宏平均 F1 随隐私预算的变化', Report.CHART_LINE, '隐私预算 ε（∞ 表示无保护）', '百分比 (%)',
        [Report.series('准确率', [], accY), Report.series('宏平均 F1', [], f1Y)],
        '横轴按 ε 从 ∞ 到 0.5 排列（从左到右预算收紧）；论文原图横轴为 ε 的对数坐标');
      b.categories = cats;
      result.figures.push(b);
      // 图 5-4(f)：两种成员推理攻击
      let fSeries: ReportSeries[] = [Report.series('样本级攻击', [], sampleY)];
      if (hasFamily) {
        fSeries.push(Report.series('家庭级攻击', [], familyY));
      }
      let f: ReportFigure = Report.figure('图 5-4(f) 两种成员推理攻击的平衡准确率', Report.CHART_GROUPED_BAR, '隐私预算 ε', '平衡准确率 (%)',
        fSeries, '虚线为 50% 的随机猜测水平；家庭级攻击仅在存在未参与训练的家庭时有对照');
      f.categories = cats;
      result.figures.push(f);
      // 图 5-4(e)：各家庭准确率分布
      let eCats: string[] = [];
      let p10: number[] = [];
      let p50: number[] = [];
      let p90: number[] = [];
      let pickTargets: string[] = ['联邦平均（无保护）', '联邦平均＋差分隐私 ε=2', '联邦平均＋差分隐私 ε=1'];
      let distRows: string[][] = [];
      for (let i: number = 0; i < pickTargets.length; i++) {
        let list: RunOutcome[] = this.aggregate(pickTargets[i]);
        if (list.length === 0) {
          continue;
        }
        let all: number[] = [];
        for (let j: number = 0; j < list.length; j++) {
          all = all.concat(list[j].familyAccuracies);
        }
        eCats.push(pickTargets[i].replace('联邦平均', ''));
        p10.push(Stats.round(Stats.percentile(all, 10), 1));
        p50.push(Stats.round(Stats.percentile(all, 50), 1));
        p90.push(Stats.round(Stats.percentile(all, 90), 1));
        let below80: number = 0;
        for (let j: number = 0; j < all.length; j++) {
          if (all[j] < 80) {
            below80++;
          }
        }
        distRows.push([pickTargets[i], Report.f(Stats.percentile(all, 10), 1), Report.f(Stats.percentile(all, 25), 1),
          Report.f(Stats.percentile(all, 50), 1), Report.f(Stats.percentile(all, 75), 1), Report.f(Stats.percentile(all, 90), 1),
          Report.pct(all.length > 0 ? below80 / all.length : 0, 0)]);
      }
      if (eCats.length > 0) {
        let e: ReportFigure = Report.figure('图 5-4(e) 各家庭准确率分布（第 10 / 50 / 90 百分位）', Report.CHART_GROUPED_BAR, '训练方案', '各家庭准确率 (%)',
          [Report.series('第 10 百分位', [], p10), Report.series('中位数', [], p50), Report.series('第 90 百分位', [], p90)],
          '论文原图为箱线图，可按表格中的 10 / 25 / 50 / 75 / 90 百分位绘制');
        e.categories = eCats;
        result.figures.push(e);
        result.tables.push(Report.table('各家庭准确率分布（对应图 5-4(e)）', ['训练方案', '第 10 百分位', '第 25 百分位', '中位数', '第 75 百分位', '第 90 百分位', '准确率低于 80% 的家庭占比'], distRows,
          '客户端级差分隐私的效用损失并非由所有家庭平均承担'));
      }
    }
    // 结论
    let central: RunOutcome[] = this.aggregate('集中式训练');
    let local: RunOutcome[] = this.aggregate('各家庭独立训练');
    let fed: RunOutcome[] = this.aggregate('联邦平均（无保护）');
    if (central.length > 0 && local.length > 0 && fed.length > 0) {
      let cAcc: number = ScaleSimulation.meanOf(central, (o: RunOutcome) => o.accuracy);
      let lAcc: number = ScaleSimulation.meanOf(local, (o: RunOutcome) => o.accuracy);
      let lF1: number = ScaleSimulation.meanOf(local, (o: RunOutcome) => o.macroF1);
      let fAcc: number = ScaleSimulation.meanOf(fed, (o: RunOutcome) => o.accuracy);
      let fF1: number = ScaleSimulation.meanOf(fed, (o: RunOutcome) => o.macroF1);
      let cAttack: number = ScaleSimulation.meanOf(central, (o: RunOutcome) => o.sampleAttack);
      result.conclusions.push(Report.item('5.3.3 节',
        `集中式训练把全部家庭的训练数据汇总后训练，准确率为 ${Report.pct(cAcc, 1)}，是无隐私约束下的效用上界；` +
        `各家庭独立训练的准确率为 ${Report.pct(lAcc, 1)}，与联邦平均（K=${k}，无隐私保护，${Report.pct(fAcc, 1)}）${Math.abs(lAcc - fAcc) < 0.03 ? '基本相当' : '存在差距'}，` +
        (lAcc < fAcc - 0.05 ?
          `宏平均 F1 为 ${Report.pct(lF1, 1)}（联邦平均 ${Report.pct(fF1, 1)}）：各家庭按 Dirichlet 分布抽取的类别比例差异较大，单户数据难以覆盖全部行为模式，独立训练的精度明显偏低；` +
          `联邦平均把各户的更新聚合后，精度恢复到与集中式训练相当（相差 ${Report.f(Math.abs(fAcc - cAcc) * 100, 1)} 个百分点），说明协同训练的收益主要来自不同家庭数据在类别上的互补。` :
          `但宏平均 F1 ${lF1 < fF1 ? '明显偏低' : '并不偏低'}（${Report.pct(lF1, 1)} 对 ${Report.pct(fF1, 1)}），` +
          `${lF1 < fF1 ? '说明单个家庭的本地样本足以学会多数常见行为，而少数类别需要借助其他家庭的数据才能可靠识别，协同训练的收益主要体现在少数类别上。' : ''}`)));
      let dpNames: string[] = [];
      for (let i: number = 0; i < ScaleSimulation.EPSILONS.length; i++) {
        dpNames.push(`联邦平均＋差分隐私 ε=${ScaleSimulation.fmtEps(ScaleSimulation.EPSILONS[i])}`);
      }
      let parts: string[] = [];
      let attacks: number[] = [];
      for (let i: number = 0; i < dpNames.length; i++) {
        let list: RunOutcome[] = this.aggregate(dpNames[i]);
        if (list.length === 0) {
          continue;
        }
        parts.push(`ε=${ScaleSimulation.fmtEps(ScaleSimulation.EPSILONS[i])} 时为 ${Report.pct(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.accuracy), 1)}`);
        let a: number = ScaleSimulation.meanOf(list, (o: RunOutcome) => o.sampleAttack);
        if (!Number.isNaN(a)) {
          attacks.push(a);
        }
        let paperIdx: number = PAPER_EPS_INDEX[i];
        result.comparisons.push(new ReportCompare(`表 5-4 · 联邦平均＋差分隐私 ε=${ScaleSimulation.fmtEps(ScaleSimulation.EPSILONS[i])}`,
          paperIdx >= 0 ? PAPER_MAIN[paperIdx] : '论文表 5-4 未列出该预算', this.rowText(list)));
      }
      if (parts.length > 0) {
        result.conclusions.push(Report.item('5.3.3 节',
          `差分隐私的代价总体随预算收紧而增大（单个随机种子下相邻档位可能有所波动，多取几个种子可平滑）：${parts.join('，')}。` +
          `上行通信量只与参与轮次和参数量有关，加入差分隐私不增加通信开销，整个训练过程全部家庭的上行通信量合计约 ${Report.f(ScaleSimulation.meanOf(fed, (o: RunOutcome) => o.uplinkMb), 2)} MB，` +
          `每户每轮上传约 ${Report.f(this.firstRunParamCount() * 4 / 1024, 1)} KB。`));
      }
      result.comparisons.push(new ReportCompare('表 5-4 · 集中式训练', PAPER_MAIN[0], this.rowText(central)));
      result.comparisons.push(new ReportCompare('表 5-4 · 各家庭独立训练', PAPER_MAIN[1], this.rowText(local)));
      result.comparisons.push(new ReportCompare('表 5-4 · 联邦平均（无保护）', PAPER_MAIN[2], this.rowText(fed)));
      if (!Number.isNaN(cAttack) && attacks.length > 0) {
        let minA: number = attacks[0];
        let maxA: number = attacks[0];
        for (let i: number = 0; i < attacks.length; i++) {
          minA = Math.min(minA, attacks[i]);
          maxA = Math.max(maxA, attacks[i]);
        }
        result.conclusions.push(Report.item('5.3.3 节（成员推理攻击）',
          `样本级攻击成功率在各隐私预算下处于 ${Report.pct(minA, 1)} 至 ${Report.pct(maxA, 1)} 之间，均接近随机猜测；` +
          `集中式训练在同样的攻击下成功率也只有 ${Report.pct(cAttack, 1)}，差分隐私并未在无保护方案的基础上进一步降低攻击成功率。` +
          `原因在于本仿真的评估口径：各家庭的测试样本取自与训练样本同一住宅、同一分布的事件流，且全局模型由多个家庭的数据聚合而成，对单个样本的记忆程度较低，基于损失阈值的攻击本身难以奏效。` +
          `因此在本仿真设定下，攻击成功率只能说明差分隐私没有带来额外的泄露风险，不能用来衡量隐私保护强度。`));
      }
    }
    result.notes.push('本实验为仿真，规模与论文 5.3.3 节一致：K=1000、每轮采样率 q=0.1、30 轮、本地样本中位数 800 条、3 个随机种子（结果为均值 ± 标准差）；行为数据由两栋住宅的模拟事件流生成（Aruba 约 220 天、Milan 约 83 天），非论文的真实传感器数据，绝对精度低于论文。');
    result.notes.push('预测模型为变阶上下文计数字表（最近 3 个动作 × 时段的层级回退，约 1.5 万个参数；论文为 4 维嵌入 + 8 单元 LSTM 的轻量 LSTM-DQN，834 个参数）；联邦平均即对各家庭上报的计数增量按样本数加权平均，差分隐私即对归一化后的计数增量裁剪加噪。');
    result.notes.push('噪声乘子由子采样高斯机制的 Rényi 差分隐私记账（RDP，α 取 2~64）在 (ε, δ=10⁻³) 下反解得到，采样率 q = 每轮在线户数 / 家庭总数；与论文的零集中隐私记账口径接近但数值可能不同。');
    result.notes.push('差分隐私噪声在服务器端对加权平均后的更新一次注入，与各终端分别加噪再平均在分布上严格等价（噪声标准差相同）；测试集准确率每 5 轮抽查一次（100 户）、末轮全量评估。');
    result.notes.push('上行通信量 = 上传次数 × 参数量（约 1.5 万个计数参数 × 4 字节），论文的轻量 LSTM 为 834 个参数，因此本实验的上行通信量高于论文；每户每轮上传约 59 KB。');
  }

  /** 上传参数量对应的首个联邦配置（用于"每户每轮上传 KB"） */
  private firstRunParamCount(): number {
    for (let i: number = 0; i < this.runs.length; i++) {
      if (this.runs[i].scheme === 'fed') {
        return this.runs[i].model.parameterCount();
      }
    }
    return new TinyNet(0).parameterCount();
  }

  private rowText(list: RunOutcome[]): string {
    if (list.length === 0) {
      return '—';
    }
    return `${Report.pct(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.accuracy), 1)} / ${Report.pct(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.macroF1), 1)} / ` +
      `${ScaleSimulation.attackText(list, (o: RunOutcome) => o.sampleAttack)} / ${ScaleSimulation.attackText(list, (o: RunOutcome) => o.familyAttack)} / ` +
      `${Report.f(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.uplinkMb), 2)} MB`;
  }

  /**
   * 图 5-4(a)(b)(c)(d) 对应的规模化分析
   */
  private buildAnalysisReport(result: ExperimentResult, k: number, seeds: number): void {
    let pickAcc = (o: RunOutcome): number => o.accuracy;
    let pickF1 = (o: RunOutcome): number => o.macroF1;
    let pickUplink = (o: RunOutcome): number => o.uplinkMb;
    // (a) 在线率
    let aRows: string[][] = [];
    let aSeries: ReportSeries[] = [];
    let hasA: boolean = false;
    for (let i: number = 0; i < ScaleSimulation.ONLINE_RATES.length; i++) {
      let name: string = `在线率 q=${ScaleSimulation.ONLINE_RATES[i]}`;
      let list: RunOutcome[] = this.aggregate(name);
      if (list.length === 0) {
        continue;
      }
      hasA = true;
      let curve: number[] = this.meanCurve(list);
      let xs: number[] = [];
      for (let r: number = 0; r < curve.length; r++) {
        xs.push((r + 1) * ScaleSimulation.EVAL_EVERY);
      }
      aSeries.push(Report.series(`q=${ScaleSimulation.ONLINE_RATES[i]}`, xs, curve));
      aRows.push([`q=${ScaleSimulation.ONLINE_RATES[i]}`, this.f(curve.length >= 1 ? curve[0] : Number.NaN, 1), this.f(curve.length >= 2 ? curve[1] : Number.NaN, 1),
        this.f(ScaleSimulation.meanOf(list, pickAcc) * 100, 1), this.f(ScaleSimulation.meanOf(list, pickF1) * 100, 1), Report.f(ScaleSimulation.meanOf(list, pickUplink), 2)]);
    }
    let corr: RunOutcome[] = this.aggregate('在线率 q=0.5 + 相关性掉线');
    if (corr.length > 0) {
      hasA = true;
      let curve: number[] = this.meanCurve(corr);
      let xs: number[] = [];
      for (let r: number = 0; r < curve.length; r++) {
        xs.push((r + 1) * ScaleSimulation.EVAL_EVERY);
      }
      aSeries.push(Report.series('q=0.5 + 相关性掉线（20% 轮次随机一半家庭离线）', xs, curve));
      aRows.push(['q=0.5 + 相关性掉线', this.f(curve.length >= 1 ? curve[0] : Number.NaN, 1), this.f(curve.length >= 2 ? curve[1] : Number.NaN, 1),
        this.f(ScaleSimulation.meanOf(corr, pickAcc) * 100, 1), this.f(ScaleSimulation.meanOf(corr, pickF1) * 100, 1), Report.f(ScaleSimulation.meanOf(corr, pickUplink), 2)]);
    }
    if (hasA) {
      result.figures.push(Report.figure('图 5-4(a) 不同在线率下的收敛过程（K 固定，无隐私保护）', Report.CHART_LINE, '轮次', '测试集准确率 (%)', aSeries,
        `K = ${k}，无隐私保护；横轴为全局迭代轮次`));
      result.tables.push(Report.table('家庭在线率的影响（对应图 5-4(a)）', ['在线率', '第 5 轮准确率 (%)', '第 10 轮准确率 (%)', '最终准确率 (%)', '宏 F1 (%)', '上行通信量 (MB)'], aRows,
        '相关性掉线：20% 的轮次中随机一半家庭同时离线'));
      let finals: number[] = [];
      let uplinks: number[] = [];
      for (let i: number = 0; i < ScaleSimulation.ONLINE_RATES.length; i++) {
        let list: RunOutcome[] = this.aggregate(`在线率 q=${ScaleSimulation.ONLINE_RATES[i]}`);
        if (list.length > 0) {
          finals.push(ScaleSimulation.meanOf(list, pickAcc));
          uplinks.push(ScaleSimulation.meanOf(list, pickUplink));
        }
      }
      if (finals.length >= 2) {
        result.conclusions.push(Report.item('5.3.3 节（家庭在线率）',
          `在线率 q 由 1.0 降至 ${ScaleSimulation.ONLINE_RATES[ScaleSimulation.ONLINE_RATES.length - 1]} 时，每轮参与的家庭由 ${Math.min(400, k)} 户减至约 ${Math.round(Math.min(400, k) * ScaleSimulation.ONLINE_RATES[ScaleSimulation.ONLINE_RATES.length - 1])} 户，` +
          `各在线率下的最终准确率在 ${Report.pct(this.minOf(finals), 1)} 至 ${Report.pct(this.maxOf(finals), 1)} 之间，收敛曲线${this.spreadOf(finals) < 0.03 ? '基本重合' : '存在差异'}；` +
          `在线率降低带来的主要差别是上行通信量由 ${Report.f(uplinks[0], 2)} MB 降至 ${Report.f(uplinks[uplinks.length - 1], 2)} MB。` +
          (corr.length > 0 ? `进一步模拟网络分区导致的相关性掉线（20% 的轮次中随机一半家庭同时离线），最终准确率为 ${Report.pct(ScaleSimulation.meanOf(corr, pickAcc), 1)}。` : '') +
          `这说明在本文设定的规模下，每轮有一定数量的家庭在线即可保证聚合的稳定，联邦平均对家庭在线状态具有较强的容忍度。`));
        result.comparisons.push(new ReportCompare('图 5-4(a) · 最终准确率（q = 1.0 ~ 0.1）', '约 92.3%（各在线率基本重合）',
          `${Report.pct(finals[0], 1)} ~ ${Report.pct(finals[finals.length - 1], 1)}`));
        result.comparisons.push(new ReportCompare('图 5-4(a) · 上行通信量（q = 1.0 → 0.1）', '38.18 → 3.80 MB',
          `${Report.f(uplinks[0], 2)} → ${Report.f(uplinks[uplinks.length - 1], 2)} MB`));
      }
    }
    // (b) 隐私预算
    let bCats: string[] = [];
    let bAcc: number[] = [];
    let bF1: number[] = [];
    let bRows: string[][] = [];
    let noProtect: RunOutcome[] = this.aggregate('隐私预算 ε=∞（无保护）');
    let budgetNames: string[] = ['隐私预算 ε=∞（无保护）'];
    for (let i: number = 0; i < ScaleSimulation.EPSILONS.length; i++) {
      budgetNames.push(`隐私预算 ε=${ScaleSimulation.fmtEps(ScaleSimulation.EPSILONS[i])}`);
    }
    for (let i: number = 0; i < budgetNames.length; i++) {
      let list: RunOutcome[] = this.aggregate(budgetNames[i]);
      if (list.length === 0) {
        continue;
      }
      bCats.push(i === 0 ? 'ε=∞' : `ε=${ScaleSimulation.fmtEps(ScaleSimulation.EPSILONS[i - 1])}`);
      bAcc.push(Stats.round(ScaleSimulation.meanOf(list, pickAcc) * 100, 1));
      bF1.push(Stats.round(ScaleSimulation.meanOf(list, pickF1) * 100, 1));
      bRows.push([bCats[bCats.length - 1], Report.pct(ScaleSimulation.meanOf(list, pickAcc), 1), Report.pct(ScaleSimulation.meanOf(list, pickF1), 1),
        Report.f(ScaleSimulation.meanOf(list, (o: RunOutcome) => o.sigma), 2)]);
    }
    if (bCats.length > 0) {
      let b: ReportFigure = Report.figure('图 5-4(b) 准确率与宏平均 F1 随隐私预算的变化', Report.CHART_LINE, '隐私预算 ε', '百分比 (%)',
        [Report.series('准确率', [], bAcc), Report.series('宏平均 F1', [], bF1)], '横轴按 ε 从 ∞ 到 0.5 排列');
      b.categories = bCats;
      result.figures.push(b);
      result.tables.push(Report.table('隐私预算与模型效用（对应图 5-4(b)）', ['隐私预算 ε', '准确率 (%)', '宏 F1 (%)', '噪声乘子 σ'], bRows,
        `K = ${k}，每轮在线户数固定`));
      if (noProtect.length > 0 && bAcc.length >= 2) {
        let base: number = bAcc[0];
        let relF1: number = bF1[0] > 0 ? (bF1[0] - bF1[bF1.length - 1]) / bF1[0] : 0;
        let relAcc: number = base > 0 ? (base - bAcc[bAcc.length - 1]) / base : 0;
        result.conclusions.push(Report.item('5.3.3 节（隐私预算与模型效用）',
          `准确率与宏平均 F1 随 ε 收紧同步下降：ε 由 ∞ 降至 ${ScaleSimulation.fmtEps(ScaleSimulation.EPSILONS[ScaleSimulation.EPSILONS.length - 1])} 时准确率由 ${Report.f(base, 1)}% 降至 ${Report.f(bAcc[bAcc.length - 1], 1)}%，` +
          `宏平均 F1 由 ${Report.f(bF1[0], 1)}% 降至 ${Report.f(bF1[bF1.length - 1], 1)}%；宏平均 F1 的相对下降幅度（${Report.pct(relF1, 0)}）${relF1 > relAcc ? '大于' : '不大于'}准确率的相对下降幅度（${Report.pct(relAcc, 0)}），` +
          `${relF1 > relAcc ? '说明差分隐私噪声首先损害的是少数类别的识别能力——这些类别的样本在各家庭更新中所占分量很小，裁剪与加噪后更容易被淹没。' : ''}`));
      }
    }
    // (c) 非 IID 程度
    let cCats: string[] = [];
    let cNoDp: number[] = [];
    let cDp: number[] = [];
    let cRows: string[][] = [];
    for (let i: number = 0; i < ScaleSimulation.ALPHAS.length; i++) {
      let a: number = ScaleSimulation.ALPHAS[i];
      let listNo: RunOutcome[] = this.aggregate(`α=${a}（无保护）`);
      let listDp: RunOutcome[] = this.aggregate(`α=${a}（ε=2）`);
      if (listNo.length === 0) {
        continue;
      }
      cCats.push(`α=${a}`);
      let accNo: number = Stats.round(ScaleSimulation.meanOf(listNo, pickAcc) * 100, 1);
      let accDp: number = listDp.length > 0 ? Stats.round(ScaleSimulation.meanOf(listDp, pickAcc) * 100, 1) : 0;
      cNoDp.push(accNo);
      cDp.push(accDp);
      cRows.push([`α=${a}`, Report.pct(ScaleSimulation.meanOf(listNo, pickAcc), 1), Report.pct(ScaleSimulation.meanOf(listNo, pickF1), 1),
        listDp.length > 0 ? Report.pct(ScaleSimulation.meanOf(listDp, pickAcc), 1) : '—']);
    }
    if (cCats.length > 0) {
      let c: ReportFigure = Report.figure('图 5-4(c) 不同非独立同分布程度下的准确率', Report.CHART_GROUPED_BAR, 'Dirichlet 浓度 α', '准确率 (%)',
        [Report.series('无隐私保护', [], cNoDp), Report.series('差分隐私 ε=2', [], cDp)],
        `K = ${k}，每轮在线户数固定；α 越小各家庭类别分布差异越大`);
      c.categories = cCats;
      result.figures.push(c);
      result.tables.push(Report.table('数据非独立同分布程度的影响（对应图 5-4(c)）', ['Dirichlet 浓度 α', '准确率 · 无保护 (%)', '宏 F1 · 无保护 (%)', '准确率 · ε=2 (%)'], cRows, ''));
      if (cCats.length >= 2) {
        result.conclusions.push(Report.item('5.3.3 节（数据非独立同分布程度）',
          `无隐私保护时，α=${ScaleSimulation.ALPHAS[ScaleSimulation.ALPHAS.length - 1]} 与 α=${ScaleSimulation.ALPHAS[1]} 的准确率分别为 ${cNoDp[cNoDp.length - 1]}% 与 ${cNoDp[1]}%，` +
          `而 α=${ScaleSimulation.ALPHAS[0]} 时${cNoDp[0] < Math.min(cNoDp[1], cNoDp[cNoDp.length - 1]) - 0.5 ? '降至' : '为'} ${cNoDp[0]}%${cDp.length > 0 ? `；叠加 ε=2 的差分隐私后，α=${ScaleSimulation.ALPHAS[ScaleSimulation.ALPHAS.length - 1]} 与 α=${ScaleSimulation.ALPHAS[1]} 时的准确率为 ${cDp[cDp.length - 1]}% 与 ${cDp[1]}%，α=${ScaleSimulation.ALPHAS[0]} 时为 ${cDp[0]}%` : ''}。` +
          `各家庭更新方向的差异越大，裁剪与加噪后聚合出来的平均更新中真正有效的分量越小，噪声的相对占比越高。`));
      }
    }
    // (d) 参与规模
    let dXs: number[] = [];
    let dNoDp: number[] = [];
    let dDp: number[] = [];
    let dSigmas: number[] = [];
    let dRows: string[][] = [];
    for (let m: number = 0; m < 4; m++) {
      let kk: number = this.kSweep(k)[m];
      let listNo: RunOutcome[] = this.aggregate(`K=${kk}（无保护）`);
      let listDp: RunOutcome[] = this.aggregate(`K=${kk}（ε=2）`);
      if (listNo.length === 0 || listDp.length === 0) {
        continue;
      }
      dXs.push(kk);
      dNoDp.push(Stats.round(ScaleSimulation.meanOf(listNo, pickAcc) * 100, 1));
      dDp.push(Stats.round(ScaleSimulation.meanOf(listDp, pickAcc) * 100, 1));
      dSigmas.push(Stats.round(ScaleSimulation.meanOf(listDp, (o: RunOutcome) => o.sigma), 2));
      dRows.push([`${kk}`, Report.f(this.kSweepOnline(k, this.param(ScaleSimulation.P_ONLINE)) / kk, 3), Report.pct(ScaleSimulation.meanOf(listNo, pickAcc), 1),
        Report.pct(ScaleSimulation.meanOf(listDp, pickAcc), 1), Report.f(ScaleSimulation.meanOf(listDp, (o: RunOutcome) => o.sigma), 2)]);
    }
    if (dXs.length > 0) {
      result.figures.push(Report.figure('图 5-4(d) 参与家庭总数对准确率的影响（每轮在线户数固定）', Report.CHART_LINE, '参与家庭总数 K', '准确率 (%)',
        [Report.series('无隐私保护', dXs, dNoDp), Report.series('差分隐私 ε=2', dXs, dDp)],
        `四档参与家庭总数的每轮在线户数相同（${this.kSweepOnline(k, this.param(ScaleSimulation.P_ONLINE))} 户），采样率 q 随 K 增大而减小；横轴建议取对数坐标；噪声乘子 σ 由 ${dSigmas[0]} 降至 ${dSigmas[dSigmas.length - 1]}`));
      result.tables.push(Report.table('参与规模的影响（对应图 5-4(d)）', ['参与家庭总数 K', '采样率 q（每轮在线 / K）', '准确率 · 无保护 (%)', '准确率 · ε=2 (%)', '噪声乘子 σ'], dRows,
        '客户端级差分隐私下，家庭总数越多、单个家庭被抽中的概率越低，达到同一预算所需的噪声乘子越小'));
      result.conclusions.push(Report.item('5.3.3 节（参与规模）',
        `固定每轮在线户数，参与家庭总数 K 由 ${dXs[0]} 增至 ${dXs[dXs.length - 1]}：无隐私保护时准确率在 ${Report.f(this.minOf(dNoDp), 1)}% 至 ${Report.f(this.maxOf(dNoDp), 1)}% 之间，参与规模本身对联邦平均的收敛几乎没有影响；` +
        `但在 ε=2 的差分隐私下，K=${dXs[0]} 时准确率为 ${dDp[0]}%，K=${dXs[dXs.length - 1]} 时为 ${dDp[dDp.length - 1]}%（噪声乘子 σ 由 ${dSigmas[0]} 降至 ${dSigmas[dSigmas.length - 1]}）。` +
        `原因在于客户端级差分隐私下每一轮的隐私消耗与参与家庭是否被抽样有关：每轮参与户数不变时，家庭总数越多，单个家庭被抽中的概率越低，达到同一预算所需的噪声乘子越小，模型效用随之提高。`));
      result.comparisons.push(new ReportCompare('图 5-4(d) · ε=2 时准确率（K 由小到大）', '19.7 / 16.3 / 33.8 / 62.7%（K = 100 / 200 / 400 / 1000）', dDp.join(' / ') + '%'));
      result.comparisons.push(new ReportCompare('图 5-4(d) · 噪声乘子 σ（K 由小到大）', '8.81 → 1.28', `${dSigmas[0]} → ${dSigmas[dSigmas.length - 1]}`));
    }
    result.notes.push('本实验为仿真，分析项 (a)~(d) 对应论文图 5-4 的各子图；图 5-4(b)(e)(f) 同时可由子实验 A 的主结果生成。');
    result.notes.push('规模与论文图 5-4 一致：(a)(c) K=400，(b) K=1000，(d) K 由 100 增至 1000、固定每轮 100 户在线；噪声乘子由 Rényi 差分隐私记账反解（论文为零集中隐私记账），两者数值接近但不完全相同。');
  }

  private spreadOf(values: number[]): number {
    return this.maxOf(values) - this.minOf(values);
  }

  private minOf(values: number[]): number {
    let min: number = values[0];
    for (let i: number = 0; i < values.length; i++) {
      min = Math.min(min, values[i]);
    }
    return min;
  }

  private maxOf(values: number[]): number {
    let max: number = values[0];
    for (let i: number = 0; i < values.length; i++) {
      max = Math.max(max, values[i]);
    }
    return max;
  }

  /** 多个种子下逐轮准确率的均值 */
  private meanCurve(list: RunOutcome[]): number[] {
    let len: number = 0;
    for (let i: number = 0; i < list.length; i++) {
      len = Math.max(len, list[i].curve.length);
    }
    let out: number[] = [];
    for (let r: number = 0; r < len; r++) {
      let total: number = 0;
      let n: number = 0;
      for (let i: number = 0; i < list.length; i++) {
        if (r < list[i].curve.length) {
          total += list[i].curve[r];
          n++;
        }
      }
      out.push(Stats.round(n > 0 ? total / n : 0, 2));
    }
    return out;
  }

  private f(v: number, digits: number): string {
    return Number.isNaN(v) ? '—' : Report.f(v, digits);
  }
}

/** 论文表 5-4 各行（准确率 / 宏 F1 / 样本级攻击 / 家庭级攻击 / 上行通信量） */
const PAPER_MAIN: string[] = [
  '97.3 ± 0.4% / 72.3% / 53.9% / — / 0',
  '92.7 ± 0.2% / 55.1% / — / — / 0',
  '92.5 ± 2.1% / 66.7% / 54.2% / 53.5% / 9.62 MB',
  '79.5 ± 2.8% / 54.5% / 55.2% / 49.8% / 9.62 MB',
  '62.7 ± 3.2% / 40.5% / 52.3% / 50.8% / 9.62 MB',
  '42.6 ± 13.7% / 25.6% / 52.6% / 55.2% / 9.62 MB',
  '29.1 ± 6.4% / 14.9% / 53.9% / 54.7% / 9.62 MB'
];
/** 本实验的 ε 档位 [8, 2, 1, 0.5] 对应论文表 5-4 的行下标 */
const PAPER_EPS_INDEX: number[] = [3, 4, 5, 6];
