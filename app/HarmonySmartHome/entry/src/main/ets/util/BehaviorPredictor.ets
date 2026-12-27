/**
 * 端侧行为预测器：基于最近操作序列的轻量预测
 * 对应论文中" LSTM-DQN 端侧行为预测 + 置信度阈值触发预执行 "的设计思想
 */
export interface Prediction {
  action: number;
  confidence: number;
  canPreExecute: boolean;
}

export class BehaviorPredictor {
  private history: number[] = [];
  private windowSize: number = 10;
  private confidenceThreshold: number = 0.6;

  record(action: number): void {
    this.history.push(action);
    if (this.history.length > this.windowSize * 2) {
      this.history.shift();
    }
  }

  /**
   * 预测下一动作：统计当前状态下最频繁的后续操作
   */
  predict(): Prediction {
    if (this.history.length < 3) {
      return { action: -1, confidence: 0, canPreExecute: false };
    }
    let recent: number[] = this.history.slice(-this.windowSize);
    let last: number = recent[recent.length - 1];
    let freq: Map<number, number> = new Map<number, number>();
    for (let i: number = 1; i < recent.length; i++) {
      if (recent[i - 1] === last) {
        let next: number = recent[i];
        let count: number | undefined = freq.get(next);
        freq.set(next, count === undefined ? 1 : count + 1);
      }
    }
    let bestAction: number = -1;
    let bestCount: number = 0;
    let total: number = 0;
    freq.forEach((value: number, key: number) => {
      total += value;
      if (value > bestCount) {
        bestCount = value;
        bestAction = key;
      }
    });
    let confidence: number = total > 0 ? bestCount / total : 0;
    return {
      action: bestAction,
      confidence: confidence,
      canPreExecute: confidence >= this.confidenceThreshold
    };
  }

  clear(): void {
    this.history = [];
  }
}

export const BEHAVIOR_PREDICTOR: BehaviorPredictor = new BehaviorPredictor();
