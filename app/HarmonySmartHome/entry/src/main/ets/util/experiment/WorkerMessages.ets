/**
 * 实验子线程与主线程之间的消息类型（两端共用，保证字段一致）
 */

/** 主线程 → 子线程 */
export interface WorkerRequest {
  /** start / stop */
  type: string;
  experimentId: string;
  /** ExperimentConfig 的 JSON */
  configJson: string;
  deviceNames: string[];
}

/** 子线程 → 主线程 */
export interface WorkerResponse {
  /** progress / done / error */
  type: string;
  progress: number;
  /** 进度文字 */
  text: string;
  /** 新增的日志行 */
  lines: string[];
  /** 实验结果的 JSON（仅 done） */
  resultJson: string;
  stopped: boolean;
  /** 错误说明（仅 error） */
  message: string;
}
