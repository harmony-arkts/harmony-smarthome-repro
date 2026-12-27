import { Random } from './ExperimentTask';

/**
 * 行为数据集：模拟论文所用 CASAS 智能家居行为数据
 * 按时间顺序生成事件流，再按"最近 10 次操作 → 下一步操作"切分为窗口样本，
 * 前 80% 作为训练集、后 20% 作为测试集，二者在时间上无重叠。
 */

export const ACTION_COUNT: number = 8;
export const ACTION_NAMES: string[] = ['开灯', '关灯', '调亮度', '开窗帘', '关窗帘', '开空调', '调温度', '场景切换'];
export const WINDOW_SIZE: number = 10;
export const BUCKET_NAMES: string[] = ['早晨', '白天', '晚间', '夜间'];

/**
 * 日常例程：每个时段有若干典型操作序列（下标对应 ACTION_NAMES）。
 * 例程之间共享部分动作，使行为具有多阶时序依赖；同一时段内下一个例程的选择
 * 依赖于前一个例程（按列表顺序衔接的概率更高），模拟用户习惯的先后顺序。
 */
const ROUTINES: number[][][] = [
  // 早晨：晨起、简约晨起、拉窗帘、晨间工作
  [[7, 0, 3, 5, 6], [2, 3], [3, 5], [0, 2, 7, 5]],
  // 白天：离家、午间、重复离家、降温
  [[1, 4, 7], [7, 2, 5, 6], [1, 4, 1, 7], [2, 5, 6]],
  // 晚间：回家、观影、晚饭、夜跑回来
  [[7, 0, 3, 5, 6, 2], [4, 2, 0, 5, 6], [7, 2, 0, 3], [5, 6, 7, 0, 3]],
  // 夜间：睡前、夜读、起夜、简化睡前
  [[1, 4, 7], [2, 6, 1, 4, 7], [0, 1], [1, 4]]
];
const ROUTINES_PER_BUCKET: number[][] = [[1, 2], [1, 2], [2, 3], [1, 2]];
const SEQUENTIAL_RATE: number = 0.75;
const NOISE_RATE: number = 0.04;
const SKIP_RATE: number = 0.04;

export class BehaviorEvent {
  seq: number = 0;
  action: number = 0;
  hour: number = 0;
  weekday: number = 0;
}

export class BehaviorWindow {
  history: number[] = [];
  hour: number = 0;
  next: number = 0;

  bucket(): number {
    return hourToBucket(this.hour);
  }

  last(): number {
    return this.history.length > 0 ? this.history[this.history.length - 1] : 0;
  }
}

export function hourToBucket(hour: number): number {
  if (hour >= 6 && hour < 10) {
    return 0;
  }
  if (hour >= 10 && hour < 17) {
    return 1;
  }
  if (hour >= 17 && hour < 21) {
    return 2;
  }
  return 3;
}

function bucketHour(rng: Random, bucket: number): number {
  if (bucket === 0) {
    return 6 + rng.index(4);
  }
  if (bucket === 1) {
    return 10 + rng.index(7);
  }
  if (bucket === 2) {
    return 17 + rng.index(4);
  }
  return rng.chance(0.5) ? 21 + rng.index(3) : rng.index(3);
}

/** 行为数据生成的参数（均可由界面配置，默认值为论文设置） */
export class DataSettings {
  days: number = 112;
  windowSize: number = WINDOW_SIZE;
  noiseRate: number = NOISE_RATE;
  skipRate: number = SKIP_RATE;
  sequentialRate: number = SEQUENTIAL_RATE;
}

export class BehaviorDataset {
  events: BehaviorEvent[] = [];
  train: BehaviorWindow[] = [];
  test: BehaviorWindow[] = [];

  /**
   * 生成事件流并切分窗口：每天按时段依次播放若干例程，
   * 例程中的每一步有小概率被随机操作替换（噪声）或被跳过，以模拟用户行为的多样性
   */
  static generate(rng: Random, settings: DataSettings): BehaviorDataset {
    let ds: BehaviorDataset = new BehaviorDataset();
    let windowSize: number = Math.max(2, Math.round(settings.windowSize));
    let seq: number = 0;
    for (let day: number = 0; day < settings.days; day++) {
      let weekend: boolean = day % 7 >= 5;
      for (let bucket: number = 0; bucket < 4; bucket++) {
        let range: number[] = ROUTINES_PER_BUCKET[bucket];
        let count: number = range[0] + rng.index(range[1] - range[0] + 1);
        if (weekend && bucket === 1) {
          count = Math.max(1, count - 1);
        }
        let routines: number[][] = ROUTINES[bucket];
        let previous: number = rng.index(routines.length);
        for (let r: number = 0; r < count; r++) {
          let pick: number = r === 0 || !rng.chance(settings.sequentialRate) ?
            rng.index(routines.length) : (previous + 1) % routines.length;
          previous = pick;
          let routine: number[] = routines[pick];
          for (let k: number = 0; k < routine.length; k++) {
            if (rng.chance(settings.skipRate)) {
              continue;
            }
            let action: number = routine[k];
            if (rng.chance(settings.noiseRate)) {
              action = rng.index(ACTION_COUNT);
            }
            let e: BehaviorEvent = new BehaviorEvent();
            e.seq = seq++;
            e.action = action;
            e.hour = bucketHour(rng, bucket);
            e.weekday = day % 7;
            ds.events.push(e);
          }
        }
      }
    }
    let total: number = ds.events.length - windowSize;
    let split: number = Math.floor(total * 0.8);
    for (let i: number = 0; i < total; i++) {
      let w: BehaviorWindow = new BehaviorWindow();
      for (let j: number = 0; j < windowSize; j++) {
        w.history.push(ds.events[i + j].action);
      }
      w.hour = ds.events[i + windowSize].hour;
      w.next = ds.events[i + windowSize].action;
      if (i < split) {
        ds.train.push(w);
      } else {
        ds.test.push(w);
      }
    }
    return ds;
  }

  /**
   * 各时段测试样本占比（用于日志）
   */
  bucketDistribution(samples: BehaviorWindow[]): number[] {
    let counts: number[] = [0, 0, 0, 0];
    for (let i: number = 0; i < samples.length; i++) {
      counts[samples[i].bucket()]++;
    }
    return counts;
  }
}
