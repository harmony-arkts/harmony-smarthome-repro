import { hilog } from '@kit.PerformanceAnalysisKit';
import { ExperimentConfig, ExperimentInfo, ExperimentResult } from '../../model/Models';
import { ExperimentTask } from './ExperimentTask';
import { LOG_TAG } from './LogTag';
import { ExperimentDefinitions } from './ExperimentDefinitions';
import { DiscoveryExperiment } from './DiscoveryExperiment';
import { LatencyExperiment } from './LatencyExperiment';
import { ScheduleSimulation } from './ScheduleSimulation';
import { SensitivityAnalysis } from './SensitivityAnalysis';
import { BehaviorExperiment } from './BehaviorExperiment';
import { PrivacyExperiment } from './PrivacyExperiment';
import { ScaleSimulation } from './ScaleSimulation';
import { AvailabilityExperiment } from './AvailabilityExperiment';

const TAG: string = LOG_TAG;

/**
 * 实验执行器：创建任务、按时间切片推进、汇总进度与日志。
 * 不依赖界面与状态管理，可同时在主线程（兜底）与 Worker 子线程中使用。
 */
export class ExperimentRunner {
  task: ExperimentTask | null = null;
  private experimentId: string = '';
  private lines: string[] = [];
  /** 尚未被调用方取走的日志行 */
  private fresh: string[] = [];
  /** 单元平均耗时超过该阈值（毫秒）时输出诊断日志，便于定位卡顿来源 */
  private static readonly SLOW_STEP_MS: number = 150;
  /** 每执行多少个单元检查一次时间预算（取 2 的幂） */
  private static readonly CHECK_EVERY: number = 64;

  /**
   * 创建实验任务；返回空串表示成功，否则返回失败原因
   */
  start(experimentId: string, config: ExperimentConfig, deviceNames: string[]): string {
    this.experimentId = experimentId;
    let runner: ExperimentRunner = this;
    let logger = (line: string): void => {
      runner.log(line);
    };
    let info: ExperimentInfo | null = ExperimentDefinitions.findById(experimentId);
    if (info === null) {
      return '实验不存在';
    }
    this.task = ExperimentRunner.createTask(info, config, logger, deviceNames);
    if (this.task === null) {
      return '实验配置无效，请至少选择一个选项';
    }
    return '';
  }

  log(line: string): void {
    this.lines.push(line);
    this.fresh.push(line);
  }

  /** 取走自上次调用以来新增的日志行 */
  takeFreshLines(): string[] {
    let out: string[] = this.fresh;
    this.fresh = [];
    return out;
  }

  allLines(): string[] {
    return this.lines;
  }

  done(): boolean {
    return this.task === null || this.task.done();
  }

  progress(): number {
    return this.task === null ? 1 : this.task.progress();
  }

  progressText(): string {
    if (this.task === null) {
      return '';
    }
    // 单元数可能为估算值（分片任务），显示时不超过总量
    let shown: number = Math.min(this.task.performed, this.task.totalUnits());
    return `${shown} / ${this.task.totalUnits()} ${this.task.unitLabel()}`;
  }

  /**
   * 在时间预算（毫秒）内连续执行若干工作单元；预算每 CHECK_EVERY 个单元检查一次，
   * 避免上百万个单元时频繁取时间。主线程调用时应取小预算，Worker 子线程可取大预算
   */
  runSlice(budgetMs: number): void {
    let task: ExperimentTask | null = this.task;
    if (task === null) {
      return;
    }
    let deadline: number = Date.now() + budgetMs;
    let count: number = 0;
    let sliceStart: number = deadline - budgetMs;
    while (!task.done()) {
      task.step();
      count++;
      if ((count & (ExperimentRunner.CHECK_EVERY - 1)) === 0) {
        let now: number = Date.now();
        // 诊断：一批单元的平均耗时过高时输出日志，便于定位卡顿来源
        if (now - sliceStart >= ExperimentRunner.SLOW_STEP_MS * ExperimentRunner.CHECK_EVERY) {
          hilog.warn(0x0000, TAG, 'slow units: %{public}s unit %{public}d: %{public}d units took %{public}d ms',
            this.experimentId, task.performed, ExperimentRunner.CHECK_EVERY, now - sliceStart);
        }
        sliceStart = now;
        if (now >= deadline) {
          break;
        }
      }
    }
  }

  /**
   * 汇总结果（完成或中途停止）
   */
  buildResult(stopped: boolean): ExperimentResult {
    let result: ExperimentResult = this.task === null ? new ExperimentResult() : this.task.buildResult();
    result.status = stopped ? 'stopped' : 'completed';
    return result;
  }

  /** 中途停止时写入日志的进度描述 */
  stopSummary(): string {
    return this.task === null ? '' : `完成 ${this.task.performed} / ${this.task.totalUnits()} ${this.task.unitLabel()}`;
  }

  /**
   * 按实验编号与子实验创建任务
   */
  static createTask(info: ExperimentInfo, config: ExperimentConfig, logger: (line: string) => void,
    names: string[]): ExperimentTask | null {
    if (info.experimentId === 'exp1') {
      // 终端数量由参数决定；所选设备名作为前若干台终端的名称
      return new DiscoveryExperiment(config, logger, names);
    }
    if (info.experimentId === 'exp2') {
      let modeIdx: number = info.modeIndex(config.mode);
      return modeIdx === 0 ? new LatencyExperiment(config, logger, names) :
        (modeIdx === 1 ? new ScheduleSimulation(config, logger) : new SensitivityAnalysis(config, logger));
    }
    if (info.experimentId === 'exp3') {
      return new BehaviorExperiment(config, logger, names);
    }
    if (info.experimentId === 'exp4') {
      return info.modeIndex(config.mode) === 0 ? new PrivacyExperiment(config, logger, names.length) :
        new ScaleSimulation(config, logger);
    }
    if (info.experimentId === 'exp5') {
      return new AvailabilityExperiment(config, logger, names);
    }
    return null;
  }
}
