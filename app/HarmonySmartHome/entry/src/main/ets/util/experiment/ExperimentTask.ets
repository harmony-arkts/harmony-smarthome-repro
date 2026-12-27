import { ExperimentConfig, ExperimentParam, ExperimentResult } from '../../model/Models';

/**
 * 带种子的伪随机数发生器（LCG + 高位取整），保证实验在相同种子下可复现
 */
export class Random {
  private state: number;

  constructor(seed: number) {
    let s: number = seed >>> 0;
    this.state = s === 0 ? 0x9E3779B9 : s;
  }

  /** [0, 1) 均匀分布 */
  next(): number {
    this.state = (this.state * 1664525 + 1013904223) >>> 0;
    return this.state / 4294967296;
  }

  uniform(min: number, max: number): number {
    return min + (max - min) * this.next();
  }

  /** 正态分布（Box-Muller） */
  gaussian(mean: number, std: number): number {
    let u1: number = Math.max(this.next(), 1e-12);
    let u2: number = this.next();
    return mean + std * Math.sqrt(-2 * Math.log(u1)) * Math.cos(2 * Math.PI * u2);
  }

  /** 对数正态分布：median 为中位数，sigma 为对数标准差 */
  lognormal(median: number, sigma: number): number {
    return median * Math.exp(sigma * this.gaussian(0, 1));
  }

  chance(p: number): boolean {
    return this.next() < p;
  }

  /** 从数组中随机取一个下标 */
  index(length: number): number {
    return Math.min(length - 1, Math.floor(this.next() * length));
  }
}

/**
 * 统计工具：均值、标准差、百分位数
 */
export class Stats {
  static mean(values: number[]): number {
    if (values.length === 0) {
      return 0;
    }
    let total: number = 0;
    for (let i: number = 0; i < values.length; i++) {
      total += values[i];
    }
    return total / values.length;
  }

  /** 样本标准差（n-1） */
  static std(values: number[]): number {
    if (values.length < 2) {
      return 0;
    }
    let m: number = Stats.mean(values);
    let total: number = 0;
    for (let i: number = 0; i < values.length; i++) {
      total += (values[i] - m) * (values[i] - m);
    }
    return Math.sqrt(total / (values.length - 1));
  }

  /** 中位数（空数组返回 NaN） */
  static median(values: number[]): number {
    return values.length === 0 ? Number.NaN : Stats.percentile(values, 50);
  }

  static sorted(values: number[]): number[] {
    let copy: number[] = values.slice();
    return copy.sort((a: number, b: number) => a - b);
  }

  /** 线性插值百分位数，p 取 0~100 */
  static percentile(values: number[], p: number): number {
    if (values.length === 0) {
      return 0;
    }
    let s: number[] = Stats.sorted(values);
    let pos: number = (s.length - 1) * p / 100;
    let lo: number = Math.floor(pos);
    let hi: number = Math.min(s.length - 1, lo + 1);
    return s[lo] + (s[hi] - s[lo]) * (pos - lo);
  }

  static round(v: number, digits: number): number {
    let f: number = Math.pow(10, digits);
    return Math.round(v * f) / f;
  }

  static fmt(v: number, digits: number): string {
    return v.toFixed(digits);
  }

  /**
   * Wilcoxon 符号秩检验（双侧，正态近似），返回 p 值；样本少于 6 个时返回 1
   */
  static wilcoxonSignedRank(a: number[], b: number[]): number {
    let diffs: number[] = [];
    for (let i: number = 0; i < Math.min(a.length, b.length); i++) {
      let d: number = a[i] - b[i];
      if (Math.abs(d) > 1e-9) {
        diffs.push(d);
      }
    }
    let n: number = diffs.length;
    if (n < 6) {
      return 1;
    }
    let absDiffs: number[] = [];
    for (let i: number = 0; i < n; i++) {
      absDiffs.push(Math.abs(diffs[i]));
    }
    let order: number[] = [];
    for (let i: number = 0; i < n; i++) {
      order.push(i);
    }
    order.sort((x: number, y: number) => absDiffs[x] - absDiffs[y]);
    let ranks: number[] = new Array<number>(n).fill(0);
    let i: number = 0;
    while (i < n) {
      let j: number = i;
      while (j + 1 < n && Math.abs(absDiffs[order[j + 1]] - absDiffs[order[i]]) < 1e-12) {
        j++;
      }
      let avg: number = (i + j) / 2 + 1;
      for (let k: number = i; k <= j; k++) {
        ranks[order[k]] = avg;
      }
      i = j + 1;
    }
    let wPlus: number = 0;
    for (let k: number = 0; k < n; k++) {
      if (diffs[k] > 0) {
        wPlus += ranks[k];
      }
    }
    let meanW: number = n * (n + 1) / 4;
    let varW: number = n * (n + 1) * (2 * n + 1) / 24;
    let z: number = (wPlus - meanW) / Math.sqrt(varW);
    return Stats.normalCdf(-Math.abs(z)) * 2;
  }

  private static normalCdf(x: number): number {
    return 0.5 * (1 + Stats.erf(x / Math.sqrt(2)));
  }

  private static erf(x: number): number {
    // Abramowitz-Stegun 近似
    let t: number = 1 / (1 + 0.3275911 * Math.abs(x));
    let y: number = 1 - (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t +
      0.254829592) * t * Math.exp(-x * x);
    return x >= 0 ? y : -y;
  }
}

/**
 * 实验任务基类：把一次实验拆成若干"工作单元"，由 ExperimentStore 分帧执行，
 * 避免长时间计算阻塞界面，并支持中途停止。
 */
export abstract class ExperimentTask {
  protected config: ExperimentConfig;
  protected rng: Random;
  private logger: (line: string) => void;
  performed: number = 0;

  constructor(config: ExperimentConfig, logger: (line: string) => void) {
    this.config = config;
    this.logger = logger;
    this.rng = new Random(config.seed);
  }

  /** 工作单元总数 */
  abstract totalUnits(): number;

  /** 工作单元的计量名称，如"次"、"轮" */
  abstract unitLabel(): string;

  /** 执行一个工作单元 */
  abstract step(): void;

  /**
   * 是否已全部完成。默认按单元数判断；单元数为估算值的任务（如分片状态机）可覆盖此方法
   */
  done(): boolean {
    return this.performed >= this.totalUnits();
  }

  /** 组装结果（完成后或中途停止时调用） */
  abstract buildResult(): ExperimentResult;

  /** 本实验的参数规格（顺序与配置中的参数值一一对应） */
  abstract params(): ExperimentParam[];

  /**
   * 读取第 index 个参数：配置中缺失（旧记录或下标越界）时回落到论文默认值
   */
  param(index: number): number {
    let values: number[] = this.config.paramValues;
    let specs: ExperimentParam[] = this.params();
    if (index < 0 || index >= specs.length) {
      return 0;
    }
    if (index >= values.length) {
      return specs[index].defaultValue;
    }
    let spec: ExperimentParam = specs[index];
    let v: number = values[index];
    if (Number.isNaN(v)) {
      return spec.defaultValue;
    }
    return Math.min(spec.max, Math.max(spec.min, v));
  }

  log(line: string): void {
    this.logger(line);
  }

  progress(): number {
    let total: number = this.totalUnits();
    return total <= 0 ? 1 : Math.min(1, this.performed / total);
  }

  /** 当前单元的开始时间（毫秒），用于记录阶段耗时 */
  static now(): number {
    return Date.now();
  }
}
