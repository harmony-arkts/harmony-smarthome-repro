import { ACTION_COUNT, BehaviorWindow } from './BehaviorDataset';

/**
 * 端侧轻量预测器接口
 * 说明：论文中 LSTM / DQN 由 PyTorch 训练并在 NPU 上推理；本应用在端侧以可解释的轻量实现复现同一评估流程：
 * - 单一 LSTM  → 可变阶上下文序列编码器（PPM，回退式高阶统计），编码最近 10 次操作
 * - 单一 DQN   → 表格型 Q 学习，状态仅含"时段 + 最近 1 次操作"
 * - LSTM-DQN   → 以序列编码分布为先验，用 Q 值（状态含最近 2 次操作）重排序
 */
export interface Predictor {
  name(): string;
  /** 返回各动作的概率分布；返回 null 表示置信度不足、放弃预测（记为漏预测） */
  predict(w: BehaviorWindow): number[] | null;
  parameterCount(): number;
  trainOneEpoch(samples: BehaviorWindow[]): void;
}

/** 预测模型的超参数（论文设置，可在界面修改） */
export class ModelSettings {
  dqnAlpha: number = 0.1;
  dqnGamma: number = 0.95;
  maxOrder: number = 4;
  minCount: number = 3;
  confidence: number = 0.25;
}

function argmax(values: number[]): number {
  let best: number = 0;
  for (let i: number = 1; i < values.length; i++) {
    if (values[i] > values[best]) {
      best = i;
    }
  }
  return best;
}

function maxOf(values: number[], from: number, to: number): number {
  let m: number = from < values.length ? values[from] : 0;
  for (let i: number = from + 1; i < to; i++) {
    if (values[i] > m) {
      m = values[i];
    }
  }
  return m;
}

function minOf(values: number[]): number {
  let m: number = values[0];
  for (let i: number = 1; i < values.length; i++) {
    if (values[i] < m) {
      m = values[i];
    }
  }
  return m;
}

function oneHot(action: number): number[] {
  let v: number[] = [];
  for (let i: number = 0; i < ACTION_COUNT; i++) {
    v.push(i === action ? 1 : 0);
  }
  return v;
}

/**
 * 规则引擎：人工设定"时段 + 上一动作 → 下一动作"的条件规则，无规则时放弃预测
 */
export class RuleEnginePredictor implements Predictor {
  /** 两级规则：先按"时段 + 前两步操作"匹配，再按"时段 + 上一步操作"匹配，都不命中则放弃预测 */
  private pairRules: Map<number, number> = new Map<number, number>();
  private singleRules: Map<number, number> = new Map<number, number>();
  private ruleCount: number = 0;

  constructor() {
    // 规则由模拟数据的作息例程人工推导：只收录在该时段内不产生歧义的转移
    // 两步规则：[前两步, 上一步, 时段, 下一步]
    let pairs: number[][] = [
      // 早晨：[7,0,3,5,6]、[0,2,7,5]
      [7, 0, 0, 3], [0, 3, 0, 5], [3, 5, 0, 6], [0, 2, 0, 7], [2, 7, 0, 5],
      // 白天：[7,2,5,6]、[1,4,1,7]
      [7, 2, 1, 5], [2, 5, 1, 6], [4, 1, 1, 7],
      // 晚间：[7,0,3,5,6,2]、[4,2,0,5,6]、[7,2,0,3]、[5,6,7,0,3]
      [7, 0, 2, 3], [0, 3, 2, 5], [3, 5, 2, 6], [4, 2, 2, 0], [0, 5, 2, 6], [7, 2, 2, 0], [6, 7, 2, 0],
      // 夜间：[1,4,7]、[2,6,1,4,7]
      [1, 4, 3, 7], [2, 6, 3, 1], [6, 1, 3, 4]
    ];
    // 单步规则：[上一步, 时段, 下一步]
    let singles: number[][] = [
      [3, 0, 5], [5, 0, 6],
      [1, 1, 4], [7, 1, 2], [2, 1, 5], [5, 1, 6],
      [4, 2, 2], [5, 2, 6], [0, 2, 3], [2, 2, 0],
      [1, 3, 4], [4, 3, 7], [0, 3, 1], [2, 3, 6], [6, 3, 1]
    ];
    for (let i: number = 0; i < pairs.length; i++) {
      this.pairRules.set(pairs[i][2] * ACTION_COUNT * ACTION_COUNT + pairs[i][0] * ACTION_COUNT + pairs[i][1], pairs[i][3]);
    }
    for (let i: number = 0; i < singles.length; i++) {
      this.singleRules.set(singles[i][1] * ACTION_COUNT + singles[i][0], singles[i][2]);
    }
    this.ruleCount = pairs.length + singles.length;
  }

  name(): string {
    return '规则引擎';
  }

  parameterCount(): number {
    return this.ruleCount;
  }

  trainOneEpoch(samples: BehaviorWindow[]): void {
  }

  predict(w: BehaviorWindow): number[] | null {
    let prev2: number = w.history[w.history.length - 3];
    let prev1: number = w.last();
    let next: number | undefined = this.pairRules.get(w.bucket() * ACTION_COUNT * ACTION_COUNT + prev2 * ACTION_COUNT + prev1);
    if (next === undefined) {
      next = this.singleRules.get(w.bucket() * ACTION_COUNT + prev1);
    }
    return next === undefined ? null : oneHot(next);
  }
}

/**
 * 表格型 Q 学习（离线设定，无探索率）
 * 奖励：预测与用户实际操作一致 +1，不一致 -1；目标网络以软更新方式滞后同步
 */
export class TabularDqnPredictor implements Predictor {
  private q: Float64Array;
  private target: Float64Array;
  private states: number;
  private order: number;
  private alpha: number;
  private gamma: number;

  /**
   * order = 1：状态为"时段 + 最近 1 次操作"；order = 2：再纳入最近第 2 次操作
   * alpha：学习率；gamma：折扣因子
   */
  constructor(order: number, alpha: number, gamma: number) {
    this.order = order;
    this.alpha = alpha;
    this.gamma = gamma;
    this.states = 4 * Math.pow(ACTION_COUNT, order);
    this.q = new Float64Array(this.states * ACTION_COUNT);
    this.target = new Float64Array(this.states * ACTION_COUNT);
  }

  name(): string {
    return this.order === 1 ? '单一 DQN' : 'LSTM-DQN';
  }

  parameterCount(): number {
    return this.states * ACTION_COUNT;
  }

  stateOf(w: BehaviorWindow): number {
    let s: number = w.bucket();
    let h: number[] = w.history;
    for (let k: number = 1; k <= this.order; k++) {
      let idx: number = h.length - k;
      s = s * ACTION_COUNT + (idx >= 0 ? h[idx] : 0);
    }
    return s;
  }

  qValues(s: number): number[] {
    let v: number[] = [];
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      v.push(this.q[s * ACTION_COUNT + a]);
    }
    return v;
  }

  /**
   * 离线设定：样本的动作取用户实际的下一步操作并给予正奖励（正目标），
   * 模型预测与之一致时保持、不一致时对预测动作施加负目标；下一状态由窗口后移一个事件得到
   */
  trainOneEpoch(samples: BehaviorWindow[]): void {
    for (let i: number = 0; i < samples.length; i++) {
      let w: BehaviorWindow = samples[i];
      let s: number = this.stateOf(w);
      let sn: number = i + 1 < samples.length ? this.stateOf(samples[i + 1]) : s;
      let nextMax: number = this.target[sn * ACTION_COUNT];
      for (let a: number = 1; a < ACTION_COUNT; a++) {
        nextMax = Math.max(nextMax, this.target[sn * ACTION_COUNT + a]);
      }
      // 先用当前 Q 值给出模型预测，再按样本更新
      let pred: number = argmax(this.qValues(s));
      // 实际动作：正目标
      let idxActual: number = s * ACTION_COUNT + w.next;
      this.q[idxActual] += this.alpha * (1 + this.gamma * nextMax - this.q[idxActual]);
      this.target[idxActual] += 0.1 * (this.q[idxActual] - this.target[idxActual]);
      // 误判动作：施加负目标（−1 + γ·maxQ(s')，低于实际动作的正目标 1 + γ·maxQ(s')）
      if (pred !== w.next) {
        let idxPred: number = s * ACTION_COUNT + pred;
        this.q[idxPred] += this.alpha * (-1 + this.gamma * nextMax - this.q[idxPred]);
        this.target[idxPred] += 0.1 * (this.q[idxPred] - this.target[idxPred]);
      }
    }
  }

  /**
   * 状态 s 下各动作 Q 值归一化后的 Softmax 分布，作为 DQN 的动作偏好
   */
  preference(s: number): number[] {
    let q: number[] = this.qValues(s);
    let minQ: number = minOf(q);
    let maxQ: number = maxOf(q, 0, ACTION_COUNT);
    let span: number = Math.max(1e-9, maxQ - minQ);
    let exps: number[] = [];
    let total: number = 0;
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      let e: number = Math.exp((q[a] - minQ) / span * 4);
      exps.push(e);
      total += e;
    }
    let p: number[] = [];
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      p.push(exps[a] / total);
    }
    return p;
  }

  /**
   * 前两名动作的 Q 值差距小于 0.1 时视为无把握（该离线 TD 设定下 Q 值量级约为 1~2，各动作交替领先），
   * 放弃预测并记为漏预测
   */
  predict(w: BehaviorWindow): number[] | null {
    let q: number[] = this.qValues(this.stateOf(w));
    let maxQ: number = maxOf(q, 0, ACTION_COUNT);
    let second: number = -Infinity;
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      if (q[a] < maxQ && q[a] > second) {
        second = q[a];
      }
    }
    if (maxQ - second < 0.1) {
      return null;
    }
    return this.preference(this.stateOf(w));
  }
}

/**
 * 序列编码器：以时段 + 最近 1~4 次操作为上下文的可变阶回退统计模型
 */
export class SequenceEncoderPredictor implements Predictor {
  private counts: Map<string, number[]> = new Map<string, number[]>();
  private prior: number[] = [];
  private maxOrder: number;
  private minCount: number;
  private threshold: number;

  /**
   * maxOrder：最大上下文阶数；minCount：低于该出现次数时回退到更低阶；threshold：置信度低于该值放弃预测
   */
  constructor(maxOrder: number, minCount: number, threshold: number) {
    this.maxOrder = Math.max(1, Math.round(maxOrder));
    this.minCount = Math.max(1, Math.round(minCount));
    this.threshold = threshold;
  }

  name(): string {
    return '单一 LSTM';
  }

  parameterCount(): number {
    return this.counts.size * ACTION_COUNT;
  }

  private key(w: BehaviorWindow, order: number): string {
    let parts: string[] = [`${w.bucket()}`];
    for (let k: number = 1; k <= order; k++) {
      let idx: number = w.history.length - k;
      parts.push(idx >= 0 ? `${w.history[idx]}` : 's');
    }
    return parts.join(',');
  }

  trainOneEpoch(samples: BehaviorWindow[]): void {
    for (let i: number = 0; i < samples.length; i++) {
      let w: BehaviorWindow = samples[i];
      for (let order: number = 1; order <= this.maxOrder; order++) {
        let k: string = this.key(w, order);
        let bucket: number[] | undefined = this.counts.get(k);
        if (bucket === undefined) {
          bucket = [];
          for (let a: number = 0; a < ACTION_COUNT; a++) {
            bucket.push(0);
          }
          this.counts.set(k, bucket);
        }
        bucket[w.next]++;
      }
    }
    if (this.prior.length === 0) {
      for (let a: number = 0; a < ACTION_COUNT; a++) {
        this.prior.push(0);
      }
    }
    for (let i: number = 0; i < samples.length; i++) {
      this.prior[samples[i].next]++;
    }
  }

  distribution(w: BehaviorWindow): number[] {
    for (let order: number = this.maxOrder; order >= 1; order--) {
      let c: number[] | undefined = this.counts.get(this.key(w, order));
      if (c !== undefined) {
        let total: number = 0;
        for (let a: number = 0; a < ACTION_COUNT; a++) {
          total += c[a];
        }
        if (total >= this.minCount) {
          let p: number[] = [];
          for (let a: number = 0; a < ACTION_COUNT; a++) {
            p.push((c[a] + 0.5) / (total + 0.5 * ACTION_COUNT));
          }
          return p;
        }
      }
    }
    let total: number = 0;
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      total += this.prior[a];
    }
    let p: number[] = [];
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      p.push(total > 0 ? this.prior[a] / total : 1 / ACTION_COUNT);
    }
    return p;
  }

  predict(w: BehaviorWindow): number[] | null {
    let p: number[] = this.distribution(w);
    return maxOf(p, 0, ACTION_COUNT) < this.threshold ? null : p;
  }
}

/**
 * 混合模型 LSTM-DQN：LSTM 编码给出动作先验，DQN 的 Q 值按奖励约束重排序
 */
export class HybridPredictor implements Predictor {
  private encoder: SequenceEncoderPredictor;
  private dqn: TabularDqnPredictor;

  constructor(encoder: SequenceEncoderPredictor, dqn: TabularDqnPredictor) {
    this.encoder = encoder;
    this.dqn = dqn;
  }

  name(): string {
    return 'LSTM-DQN（本文）';
  }

  parameterCount(): number {
    return this.encoder.parameterCount() + this.dqn.parameterCount();
  }

  trainOneEpoch(samples: BehaviorWindow[]): void {
    this.encoder.trainOneEpoch(samples);
    this.dqn.trainOneEpoch(samples);
  }

  /**
   * LSTM 编码分布作为先验；当先验的前两名动作概率接近（差距 < 0.15）时，
   * 用 DQN 的动作偏好按奖励约束打破平局，否则遵循先验；置信度不足时放弃预测
   */
  predict(w: BehaviorWindow): number[] | null {
    let prior: number[] = this.encoder.distribution(w);
    // 先验置信度不足时放弃预测（与单一 LSTM 的判据一致）
    if (maxOf(prior, 0, ACTION_COUNT) < 0.25) {
      return null;
    }
    let p: number[] = prior.slice();
    let top: number = 0;
    for (let a: number = 1; a < ACTION_COUNT; a++) {
      if (prior[a] > prior[top]) {
        top = a;
      }
    }
    let second: number = -1;
    for (let a: number = 0; a < ACTION_COUNT; a++) {
      if (a !== top && (second < 0 || prior[a] > prior[second])) {
        second = a;
      }
    }
    if (second >= 0 && prior[top] - prior[second] < 0.15) {
      let preference: number[] = this.dqn.preference(this.dqn.stateOf(w));
      for (let a: number = 0; a < ACTION_COUNT; a++) {
        p[a] = 0.5 * prior[a] + 0.5 * preference[a];
      }
    }
    return p;
  }
}

/** 各预测方案的评估指标 */
export class PredictionMetrics {
  name: string = '';
  accuracy: number = 0;
  precision: number = 0;
  recall: number = 0;
  f1: number = 0;
  missRate: number = 0;
  falseRate: number = 0;
  latencyUs: number = 0;
  params: number = 0;
  /** 漏预测 / 误预测的样本数 */
  misses: number = 0;
  wrongs: number = 0;
  /** 混淆矩阵：行 = 实际动作，列 = 预测动作（放弃预测计入最后一列） */
  confusion: number[][] = [];

  constructor() {
    for (let r: number = 0; r < ACTION_COUNT; r++) {
      let row: number[] = [];
      for (let c: number = 0; c <= ACTION_COUNT; c++) {
        row.push(0);
      }
      this.confusion.push(row);
    }
  }
}

export class PredictorEvaluator {
  /**
   * 在测试集上评估：准确率、宏平均精确率 / 召回率 / F1、漏预测与误预测占比
   */
  static evaluate(predictor: Predictor, samples: BehaviorWindow[]): PredictionMetrics {
    let m: PredictionMetrics = new PredictionMetrics();
    m.name = predictor.name();
    m.params = predictor.parameterCount();
    let correct: number = 0;
    let misses: number = 0;
    let wrongs: number = 0;
    let tp: number[] = new Array<number>(ACTION_COUNT).fill(0);
    let fp: number[] = new Array<number>(ACTION_COUNT).fill(0);
    let fn: number[] = new Array<number>(ACTION_COUNT).fill(0);
    for (let i: number = 0; i < samples.length; i++) {
      let w: BehaviorWindow = samples[i];
      let p: number[] | null = predictor.predict(w);
      if (p === null) {
        misses++;
        fn[w.next]++;
        m.confusion[w.next][ACTION_COUNT]++;
        continue;
      }
      let pred: number = argmax(p);
      m.confusion[w.next][pred]++;
      if (pred === w.next) {
        correct++;
        tp[pred]++;
      } else {
        wrongs++;
        fp[pred]++;
        fn[w.next]++;
      }
    }
    let n: number = samples.length;
    m.accuracy = n > 0 ? correct / n : 0;
    let errors: number = misses + wrongs;
    m.missRate = errors > 0 ? misses / errors : 0;
    m.falseRate = errors > 0 ? wrongs / errors : 0;
    m.misses = misses;
    m.wrongs = wrongs;
    let pSum: number = 0;
    let rSum: number = 0;
    let fSum: number = 0;
    for (let c: number = 0; c < ACTION_COUNT; c++) {
      let pc: number = tp[c] + fp[c] > 0 ? tp[c] / (tp[c] + fp[c]) : 0;
      let rc: number = tp[c] + fn[c] > 0 ? tp[c] / (tp[c] + fn[c]) : 0;
      let fc: number = pc + rc > 0 ? 2 * pc * rc / (pc + rc) : 0;
      pSum += pc;
      rSum += rc;
      fSum += fc;
    }
    m.precision = pSum / ACTION_COUNT;
    m.recall = rSum / ACTION_COUNT;
    m.f1 = fSum / ACTION_COUNT;
    return m;
  }

  /**
   * 实测端侧推理时延：重复多轮直到累计超过 minMs，取单样本平均
   */
  static measureLatency(predictor: Predictor, samples: BehaviorWindow[], minMs: number): number {
    if (samples.length === 0) {
      return 0;
    }
    let start: number = Date.now();
    let elapsed: number = 0;
    let passes: number = 0;
    while (elapsed < minMs && passes < 200) {
      for (let i: number = 0; i < samples.length; i++) {
        predictor.predict(samples[i]);
      }
      passes++;
      elapsed = Date.now() - start;
    }
    return elapsed * 1000 / (passes * samples.length);
  }
}

/**
 * 构造论文表 4-5 中的四种预测方案
 */
export class PredictorFactory {
  static create(modelName: string, s: ModelSettings): Predictor {
    if (modelName === '规则引擎') {
      return new RuleEnginePredictor();
    }
    if (modelName === '单一 DQN') {
      return new TabularDqnPredictor(1, s.dqnAlpha, s.dqnGamma);
    }
    if (modelName === '单一 LSTM') {
      return new SequenceEncoderPredictor(s.maxOrder, s.minCount, s.confidence);
    }
    let encoder: SequenceEncoderPredictor = new SequenceEncoderPredictor(s.maxOrder, s.minCount, s.confidence);
    return new HybridPredictor(encoder, new TabularDqnPredictor(2, s.dqnAlpha, s.dqnGamma));
  }
}
