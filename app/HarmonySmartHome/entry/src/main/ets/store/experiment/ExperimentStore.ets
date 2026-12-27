import { common } from '@kit.AbilityKit';
import { worker, MessageEvents, ErrorEvent } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { DatabaseManager } from '../../database/DatabaseManager';
import {
  DeviceInfo, ExperimentConfig, ExperimentInfo, ExperimentRecord, ExperimentResult, ExperimentStatus
} from '../../model/Models';
import { ExperimentDefinitions } from '../../util/experiment/ExperimentDefinitions';
import { ExperimentRunner } from '../../util/experiment/ExperimentRunner';
import { ScreenKeepAwake } from '../../util/ScreenKeepAwake';
import { WorkerRequest, WorkerResponse } from '../../util/experiment/WorkerMessages';
import { ExperimentExporter } from '../../util/experiment/ExperimentExporter';
import { PaperReport, ReportEntry } from '../../util/experiment/PaperReport';
import { LOG_TAG } from '../../util/experiment/LogTag';
import { PreferencesUtils } from '../../util/PreferencesUtils';
import { nextId } from '../../util/IdGenerator';
import { DeviceStore } from '../device/DeviceStore';
import { LogStore } from '../system/LogStore';

const TAG: string = LOG_TAG;

/** 一键实验进度在偏好存储中的键 */
const BATCH_PROGRESS_KEY: string = 'experiment_batch_progress';

/** 一键实验队列：按论文设置生成的全部项目 */
class ExperimentBatchQueue {
  ids: string[] = [];
  configs: ExperimentConfig[] = [];
  /** 各项标识：实验编号 + 子实验 */
  keys: string[] = [];
}

/** 供界面展示的上次中断进度摘要 */
export class BatchProgressView {
  doneCount: number = 0;
  total: number = 0;
  time: string = '';
}

/** 一键实验的进度（持久化，用于中断后续跑） */
class BatchProgress {
  items: string[] = [];
  done: string[] = [];
  updatedAt: number = 0;
}

/**
 * 实验仓库：实验运行编排与实验记录的增删查、导出
 */
@ObservedV2
export class ExperimentStore {
  @Trace records: ExperimentRecord[] = [];
  @Trace running: boolean = false;
  @Trace progress: number = 0;
  @Trace progressText: string = '';
  @Trace currentExperimentId: string = '';
  @Trace liveLog: string[] = [];
  @Trace lastResult: ExperimentResult | null = null;
  @Trace lastRecordId: string = '';
  @Trace exporting: boolean = false;
  /** 一键全部实验：是否正在进行、当前第几个（从 1 起）、总数、当前实验标题、已用秒数 */
  @Trace batchRunning: boolean = false;
  @Trace batchIndex: number = 0;
  @Trace batchTotal: number = 0;
  @Trace batchTitle: string = '';
  @Trace batchElapsedS: number = 0;
  /** 全部完成时的回调（参数：完成数、总数、秒数）；中途停止不触发 */
  onBatchFinished: ((completed: number, total: number, seconds: number) => void) | null = null;
  /** 本次一键实验中已自动保存（可在中断后续跑时跳过）的项目数 */
  @Trace batchSaved: number = 0;
  private batchQueue: ExperimentConfig[] = [];
  private batchIds: string[] = [];
  private batchKeys: string[] = [];
  private batchDone: string[] = [];
  private appContext: common.Context | null = null;
  private batchTimer: number = -1;
  private batchNextId: number = -1;

  private deviceStore: DeviceStore;
  private logStore: LogStore;
  private info: ExperimentInfo | null = null;
  private config: ExperimentConfig | null = null;

  constructor(deviceStore: DeviceStore, logStore: LogStore) {
    this.deviceStore = deviceStore;
    this.logStore = logStore;
  }

  // ============================ 实验定义 ============================

  static definitions(): ExperimentInfo[] {
    return ExperimentDefinitions.ALL;
  }

  static findDefinition(experimentId: string): ExperimentInfo | null {
    for (let i: number = 0; i < ExperimentDefinitions.ALL.length; i++) {
      if (ExperimentDefinitions.ALL[i].experimentId === experimentId) {
        return ExperimentDefinitions.ALL[i];
      }
    }
    return null;
  }

  /**
   * 生成默认配置：论文默认参数、默认重复次数、全部选项；modeIndex 指定子实验（无子实验时忽略）
   */
  static defaultConfig(info: ExperimentInfo, modeIndex: number = 0): ExperimentConfig {
    let config: ExperimentConfig = new ExperimentConfig();
    let mode: string = info.modes.length > 0 ? info.modes[Math.min(modeIndex, info.modes.length - 1)] : '';
    config.mode = mode;
    config.options = info.optionsFor(mode).slice();
    config.repeats = info.defaultRepeatsFor(mode);
    config.seed = 22;
    config.paramValues = info.defaultParamValues(mode);
    return config;
  }

  // ============================ 实验记录：查 ============================

  recordsOf(experimentId: string): ExperimentRecord[] {
    let result: ExperimentRecord[] = [];
    for (let i: number = 0; i < this.records.length; i++) {
      if (this.records[i].experimentId === experimentId) {
        result.push(this.records[i]);
      }
    }
    return result;
  }

  latestRecord(experimentId: string): ExperimentRecord | null {
    let list: ExperimentRecord[] = this.recordsOf(experimentId);
    return list.length > 0 ? list[0] : null;
  }

  findRecord(recordId: string): ExperimentRecord | null {
    for (let i: number = 0; i < this.records.length; i++) {
      if (this.records[i].recordId === recordId) {
        return this.records[i];
      }
    }
    return null;
  }

  /**
   * 把某条历史记录的结果载入到当前视图
   */
  viewRecord(recordId: string): void {
    let record: ExperimentRecord | null = this.findRecord(recordId);
    if (record === null) {
      return;
    }
    this.lastRecordId = record.recordId;
    this.lastResult = record.result();
    this.liveLog = record.logText.length > 0 ? record.logText.split('\n').slice(-6) : [];
  }

  deviceNames(deviceIds: string[]): string[] {
    let names: string[] = [];
    for (let i: number = 0; i < deviceIds.length; i++) {
      let device = this.deviceStore.findDevice(deviceIds[i]);
      if (device !== null) {
        names.push(device.deviceName);
      }
    }
    return names;
  }

  // ============================ 实验记录：删 ============================

  removeRecord(recordId: string): void {
    this.records = this.records.filter((r: ExperimentRecord) => r.recordId !== recordId);
    DatabaseManager.deleteExperimentRecord(recordId).catch((e: Error) => {
      this.logStore.add('error', `删除实验记录失败：${e.message}`, '实验');
    });
    if (this.lastRecordId === recordId) {
      this.lastResult = null;
      this.lastRecordId = '';
    }
  }

  clearRecords(experimentId: string): void {
    this.records = this.records.filter((r: ExperimentRecord) => r.experimentId !== experimentId);
    DatabaseManager.deleteExperimentRecordsByExperiment(experimentId).catch((e: Error) => {
      this.logStore.add('error', `删除实验记录失败：${e.message}`, '实验');
    });
    this.lastResult = null;
    this.lastRecordId = '';
  }

  applySnapshot(records: ExperimentRecord[]): void {
    this.records = records;
  }

  // ============================ 一键全部实验 ============================

  /** 绑定应用上下文（用于一键实验的进度持久化与自动保存文件） */
  attachContext(context: common.Context): void {
    this.appContext = context;
  }

  /** 队列项的标识：实验编号 + 子实验 */
  private static batchKey(experimentId: string, config: ExperimentConfig): string {
    return `${experimentId}|${config.mode}`;
  }

  /**
   * 一键实验的默认队列：实验一 ~ 五及各子实验，每项使用论文默认参数、默认重复次数、
   * 全部对比选项与当前家庭的全部设备
   */
  private buildBatchQueue(): ExperimentBatchQueue {
    let deviceIds: string[] = [];
    let devices: DeviceInfo[] = this.deviceStore.currentDevices();
    for (let i: number = 0; i < devices.length; i++) {
      deviceIds.push(devices[i].deviceId);
    }
    let queue: ExperimentBatchQueue = new ExperimentBatchQueue();
    let all: ExperimentInfo[] = ExperimentDefinitions.ALL;
    for (let i: number = 0; i < all.length; i++) {
      let modeCount: number = Math.max(1, all[i].modes.length);
      for (let m: number = 0; m < modeCount; m++) {
        let config: ExperimentConfig = ExperimentStore.defaultConfig(all[i], m);
        config.deviceIds = deviceIds.slice();
        queue.configs.push(config);
        queue.ids.push(all[i].experimentId);
        queue.keys.push(ExperimentStore.batchKey(all[i].experimentId, config));
      }
    }
    return queue;
  }

  /** 一键实验队列的项目总数 */
  batchSize(): number {
    return this.buildBatchQueue().keys.length;
  }

  /** 上次中断进度的摘要（供界面提示） */
  resumableSummary(): BatchProgressView {
    let view: BatchProgressView = new BatchProgressView();
    view.total = this.batchSize();
    let progress: BatchProgress | null = this.resumableBatch();
    if (progress !== null) {
      view.doneCount = progress.done.length;
      view.time = new Date(progress.updatedAt).toLocaleString();
    }
    return view;
  }

  /**
   * 上次未完成的一键实验进度：已有一部分完成、且队列与当前默认队列一致时返回进度，否则返回 null
   */
  resumableBatch(): BatchProgress | null {
    let progress: BatchProgress | null = this.loadBatchProgress();
    if (progress === null) {
      return null;
    }
    let keys: string[] = this.buildBatchQueue().keys;
    if (progress.items.length !== keys.length || progress.done.length === 0 || progress.done.length >= keys.length) {
      return null;
    }
    for (let i: number = 0; i < keys.length; i++) {
      if (progress.items[i] !== keys[i]) {
        return null;
      }
    }
    return progress;
  }

  /**
   * 按论文实验设置依次运行实验一 ~ 五（含各子实验），前一个完成后自动开始下一个。
   * resume 为 true 且存在上次中断的进度时，跳过已完成的项从中断处继续。返回空串表示已启动
   */
  startAll(resume: boolean): string {
    if (this.running || this.batchRunning) {
      return '已有实验正在运行，请先停止';
    }
    let queue: ExperimentBatchQueue = this.buildBatchQueue();
    if (queue.configs.length === 0) {
      return '没有可运行的实验';
    }
    let done: string[] = [];
    if (resume) {
      let progress: BatchProgress | null = this.resumableBatch();
      if (progress !== null) {
        done = progress.done;
      }
    }
    // 从第一个未完成的项开始
    let startIndex: number = 0;
    while (startIndex < queue.keys.length && done.indexOf(queue.keys[startIndex]) >= 0) {
      startIndex++;
    }
    this.batchQueue = queue.configs;
    this.batchIds = queue.ids;
    this.batchKeys = queue.keys;
    this.batchDone = done;
    this.batchTotal = queue.keys.length;
    this.batchIndex = startIndex;
    this.batchSaved = done.length;
    this.batchElapsedS = 0;
    this.batchRunning = true;
    this.updateKeepAwake();
    this.batchTitle = '准备中…';
    if (done.length > 0) {
      this.logStore.add('info', `一键实验从中断处继续：已完成 ${done.length} / ${this.batchTotal} 项，从第 ${startIndex + 1} 项开始`, '实验');
    } else {
      this.logStore.add('info', `一键开始全部实验：共 ${this.batchTotal} 项（实验一 ~ 五及各子实验，按论文参数），每项完成后自动保存，中断后可续跑`, '实验');
    }
    hilog.info(0x0000, TAG, 'batch start: resume=%{public}s done=%{public}d/%{public}d', `${resume}`, done.length, this.batchTotal);
    this.saveBatchProgress(queue.keys, done);
    this.batchTimer = setInterval(() => {
      this.batchElapsedS++;
    }, 1000);
    this.runBatchNext();
    return '';
  }

  /**
   * 启动队列中的下一项；全部完成则收尾
   */
  private runBatchNext(): void {
    if (!this.batchRunning) {
      return;
    }
    if (this.batchIndex >= this.batchQueue.length) {
      this.finishBatch();
      return;
    }
    let config: ExperimentConfig = this.batchQueue[this.batchIndex];
    let experimentId: string = this.batchIds[this.batchIndex];
    this.batchIndex++;
    let info: ExperimentInfo | null = ExperimentDefinitions.findById(experimentId);
    this.batchTitle = info === null ? experimentId :
      `${info.title}${config.mode === '' ? '' : `（${config.mode}）`}`;
    hilog.info(0x0000, TAG, 'batch item %{public}d/%{public}d start: %{public}s', this.batchIndex, this.batchTotal,
      ExperimentStore.batchKey(experimentId, config));
    let message: string = this.start(experimentId, config);
    if (message !== '') {
      this.logStore.add('warn', `跳过 ${this.batchTitle}：${message}`, '实验');
      hilog.warn(0x0000, TAG, 'batch item skipped: %{public}s', message);
      this.runBatchNext();
    }
  }

  /**
   * 停止一键实验：停止当前实验并取消剩余项目（已完成的项保留，下次可从中断处继续）
   */
  stopAll(): void {
    if (this.batchRunning) {
      this.cancelBatch();
    }
    this.stop();
  }

  /** 取消一键实验的剩余项目（不停止当前正在运行的那一项）；进度保留，便于续跑 */
  private cancelBatch(): void {
    this.batchRunning = false;
    this.updateKeepAwake();
    if (this.batchTimer !== -1) {
      clearInterval(this.batchTimer);
      this.batchTimer = -1;
    }
    if (this.batchNextId !== -1) {
      clearTimeout(this.batchNextId);
      this.batchNextId = -1;
    }
    this.batchTitle = '已停止';
    let done: number = this.batchDone.length;
    this.logStore.add('warn', `一键实验已停止：已完成 ${done} / ${this.batchTotal} 项，再次点击"一键开始"可从中断处继续`, '实验');
    hilog.warn(0x0000, TAG, 'batch stopped: done %{public}d/%{public}d', done, this.batchTotal);
    this.batchQueue = [];
    this.batchIds = [];
  }

  private finishBatch(): void {
    this.batchRunning = false;
    this.updateKeepAwake();
    if (this.batchTimer !== -1) {
      clearInterval(this.batchTimer);
      this.batchTimer = -1;
    }
    this.batchTitle = '全部完成';
    let seconds: number = this.batchElapsedS;
    let total: number = this.batchTotal;
    this.logStore.add('success', `一键实验全部完成：${total} 项，耗时 ${seconds} 秒`, '实验');
    hilog.info(0x0000, TAG, 'batch finished: %{public}d items in %{public}d s', total, seconds);
    this.clearBatchProgress();
    this.batchQueue = [];
    this.batchIds = [];
    this.batchDone = [];
    let callback: ((completed: number, total: number, seconds: number) => void) | null = this.onBatchFinished;
    if (callback !== null) {
      callback(total, total, seconds);
    }
  }

  /**
   * 一键实验中某一项完成：记录进度、持久化，并把该项目的日志 / 原始数据 / 报告自动保存到沙箱，
   * 这样后续项目失败或应用异常退出时不必从头开始
   */
  private onBatchItemDone(info: ExperimentInfo, config: ExperimentConfig, record: ExperimentRecord): void {
    let key: string = ExperimentStore.batchKey(info.experimentId, config);
    if (this.batchDone.indexOf(key) < 0) {
      this.batchDone.push(key);
    }
    this.batchSaved = this.batchDone.length;
    this.saveBatchProgress(this.batchKeys, this.batchDone);
    let savedPath: string = this.autoSaveRecord(info, config, record);
    this.logStore.add('info', `已自动保存 ${this.batchSaved} / ${this.batchTotal}：${this.batchTitle}` +
      (savedPath === '' ? '' : `（${savedPath}）`), '实验');
    hilog.info(0x0000, TAG, 'batch item done %{public}d/%{public}d: %{public}s', this.batchSaved, this.batchTotal, key);
  }

  /** 进度写入偏好存储（同步落盘） */
  private saveBatchProgress(items: string[], done: string[]): void {
    let p: BatchProgress = new BatchProgress();
    p.items = items;
    p.done = done;
    p.updatedAt = Date.now();
    try {
      PreferencesUtils.putString(BATCH_PROGRESS_KEY, JSON.stringify(p));
    } catch (e) {
      hilog.warn(0x0000, TAG, 'save batch progress failed: %{public}s', (e as Error).message);
    }
  }

  private loadBatchProgress(): BatchProgress | null {
    let text: string = PreferencesUtils.getString(BATCH_PROGRESS_KEY, '');
    if (text === '') {
      return null;
    }
    try {
      let p: BatchProgress = JSON.parse(text) as BatchProgress;
      if (p === null || p === undefined || p.items === undefined || p.done === undefined) {
        return null;
      }
      return p;
    } catch (e) {
      return null;
    }
  }

  private clearBatchProgress(): void {
    PreferencesUtils.putString(BATCH_PROGRESS_KEY, '');
  }

  /**
   * 把一条已完成的记录保存到沙箱目录 batch_auto（日志、原始数据、单实验报告），返回目录路径；失败返回空串
   */
  private autoSaveRecord(info: ExperimentInfo, config: ExperimentConfig, record: ExperimentRecord): string {
    let context: common.Context | null = this.appContext;
    if (context === null) {
      return '';
    }
    try {
      let dir: string = ExperimentExporter.makeSubDir(context, 'batch_auto');
      if (dir === '') {
        return '';
      }
      let names: string[] = this.deviceNames(record.config().deviceIds);
      let entry: ReportEntry = new ReportEntry(info, record, names);
      entry.titleSuffix = config.mode;
      let base: string = entry.fileBase();
      ExperimentExporter.writeTextFile(dir, `${base}_log.txt`, ExperimentExporter.buildLog(info, record, names));
      ExperimentExporter.writeTextFile(dir, `${base}_raw.csv`, PaperReport.rawCsv(record, info));
      ExperimentExporter.writeTextFile(dir, `${base}_实验报告.md`, PaperReport.renderExperiment(entry, 1));
      let lines: string[] = [`一键实验进度：已完成 ${this.batchDone.length} / ${this.batchTotal} 项`, `更新时间：${new Date().toLocaleString()}`, ''];
      for (let i: number = 0; i < this.batchKeys.length; i++) {
        lines.push(`${this.batchDone.indexOf(this.batchKeys[i]) >= 0 ? '[完成]' : '[待运行]'} ${this.batchKeys[i]}`);
      }
      ExperimentExporter.writeTextFile(dir, '进度.txt', lines.join('\n'));
      return dir;
    } catch (e) {
      hilog.warn(0x0000, TAG, 'auto save failed: %{public}s', (e as Error).message);
      return '';
    }
  }

  // ============================ 运行编排 ============================

  /**
   * 实验运行期间（单个实验或一键实验队列）保持屏幕常亮，全部结束后恢复
   */
  private updateKeepAwake(): void {
    ScreenKeepAwake.set(this.running || this.batchRunning);
  }


  private runner: ExperimentRunner | null = null;
  private workerThread: worker.ThreadWorker | null = null;
  private tickId: number = -1;
  private watchdogId: number = -1;
  private stopWatchdogId: number = -1;
  private startedAt: number = 0;
  private logLines: string[] = [];
  /** 实验计算子线程脚本（模块内路径） */
  private static readonly WORKER_SCRIPT: string = 'entry/ets/workers/ExperimentWorker.ets';
  /** 主线程兜底执行时每帧的计算预算（毫秒） */
  private static readonly MAIN_SLICE_MS: number = 12;
  /** 子线程超过该时长没有任何消息则视为不可用，降级到主线程 */
  private static readonly WORKER_SILENT_MS: number = 15000;
  /** 发出停止请求后等待子线程响应的时长 */
  private static readonly STOP_WAIT_MS: number = 4000;

  /**
   * 开始实验；返回空串表示已启动，否则返回失败原因。
   * 计算在子线程中进行（主线程只接收进度并刷新界面）；子线程不可用时自动降级为主线程分帧执行
   */
  start(experimentId: string, config: ExperimentConfig): string {
    if (this.runner !== null || this.workerThread !== null) {
      return '已有实验正在运行，请先停止';
    }
    let info: ExperimentInfo | null = ExperimentDefinitions.findById(experimentId);
    if (info === null) {
      return '实验不存在';
    }
    let names: string[] = this.deviceNames(config.deviceIds);
    this.info = info;
    this.config = config;
    this.running = true;
    this.updateKeepAwake();
    this.progress = 0;
    this.progressText = '正在启动…';
    this.currentExperimentId = experimentId;
    this.lastRecordId = '';
    this.logLines = [];
    this.liveLog = [];
    this.log(`实验开始：${info.title}（${info.chapter}）`);
    this.log(`配置：${ExperimentExporter.describeConfig(config, names)}`);
    let paramLines: string[] = ExperimentExporter.paramLines(info, config);
    for (let i: number = 0; i < paramLines.length; i++) {
      this.log(`  参数 ${i + 1}/${paramLines.length}：${paramLines[i]}`);
    }
    this.startedAt = Date.now();
    this.logStore.add('info', `开始${info.title}`, '实验');
    if (!this.startWorker(experimentId, config, names)) {
      this.startOnMainThread(experimentId, config, names, '子线程不可用，改为在主线程分帧执行');
    }
    return '';
  }

  /**
   * 手动停止：已完成的工作单元保留，结果标记为 stopped
   */
  stop(): void {
    if (!this.running) {
      return;
    }
    // 一键实验进行中：停止当前实验即取消剩余项目
    if (this.batchRunning) {
      this.cancelBatch();
    }
    let w: worker.ThreadWorker | null = this.workerThread;
    if (w !== null) {
      this.log('正在停止…');
      let req: WorkerRequest = { type: 'stop', experimentId: '', configJson: '', deviceNames: [] };
      try {
        w.postMessage(req);
      } catch (e) {
        // 忽略：下方有超时兜底
      }
      this.stopWatchdogId = setTimeout(() => this.onStopTimeout(), ExperimentStore.STOP_WAIT_MS);
      return;
    }
    if (this.tickId !== -1) {
      clearTimeout(this.tickId);
      this.tickId = -1;
    }
    this.finish(true, null, '');
  }

  // ---------- 子线程 ----------

  /**
   * 创建实验子线程并下发启动消息；失败返回 false
   */
  private startWorker(experimentId: string, config: ExperimentConfig, names: string[]): boolean {
    let w: worker.ThreadWorker | null = null;
    try {
      w = new worker.ThreadWorker(ExperimentStore.WORKER_SCRIPT);
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      hilog.warn(0x0000, TAG, 'create worker failed: %{public}s', err.message);
      return false;
    }
    this.workerThread = w;
    w.onmessage = (event: MessageEvents): void => this.onWorkerMessage(event);
    w.onerror = (err: ErrorEvent): void => this.onWorkerFailure(`子线程出错：${err.message}`);
    w.onexit = (code: number): void => {
      // 正常收尾时 workerThread 已置空；仍在运行说明子线程意外退出
      if (this.workerThread === w && this.running) {
        this.onWorkerFailure(`子线程意外退出（code ${code}）`);
      }
    };
    let req: WorkerRequest = { type: 'start', experimentId: experimentId, configJson: JSON.stringify(config), deviceNames: names };
    try {
      w.postMessage(req);
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      hilog.warn(0x0000, TAG, 'post to worker failed: %{public}s', err.message);
      this.releaseWorker();
      return false;
    }
    this.watchdogId = setTimeout(() => this.onWorkerSilent(), ExperimentStore.WORKER_SILENT_MS);
    this.log('计算线程：子线程');
    return true;
  }

  private onWorkerMessage(event: MessageEvents): void {
    let resp: WorkerResponse = event.data as WorkerResponse;
    this.appendLines(resp.lines);
    if (resp.type === 'progress') {
      if (this.watchdogId !== -1) {
        clearTimeout(this.watchdogId);
        this.watchdogId = -1;
      }
      this.progress = resp.progress;
      this.progressText = resp.text;
      this.liveLog = this.logLines.slice(-6);
    } else if (resp.type === 'done') {
      this.finish(resp.stopped, ExperimentResult.fromJson(resp.resultJson), resp.stopped ? `已完成子线程回传的部分结果` : '');
    } else if (resp.type === 'error') {
      this.log(resp.message);
      this.finish(true, new ExperimentResult(), '');
    }
  }

  /** 子线程在超时时间内没有任何消息：降级到主线程重新执行 */
  private onWorkerSilent(): void {
    this.watchdogId = -1;
    if (this.running && this.workerThread !== null) {
      this.onWorkerFailure('子线程无响应');
    }
  }

  /** 停止请求超时：直接结束子线程，以空结果收尾 */
  private onStopTimeout(): void {
    this.stopWatchdogId = -1;
    if (this.running && this.workerThread !== null) {
      this.log('子线程未响应停止请求，已强制结束');
      this.finish(true, new ExperimentResult(), '');
    }
  }

  private onWorkerFailure(reason: string): void {
    if (!this.running) {
      return;
    }
    let info: ExperimentInfo | null = this.info;
    let config: ExperimentConfig | null = this.config;
    hilog.warn(0x0000, TAG, '%{public}s', reason);
    this.releaseWorker();
    if (info === null || config === null) {
      this.finish(true, null, '');
      return;
    }
    this.startOnMainThread(info.experimentId, config, this.deviceNames(config.deviceIds), `${reason}，改为在主线程分帧执行`);
  }

  /** 结束并释放子线程（若存在） */
  private releaseWorker(): void {
    if (this.watchdogId !== -1) {
      clearTimeout(this.watchdogId);
      this.watchdogId = -1;
    }
    if (this.stopWatchdogId !== -1) {
      clearTimeout(this.stopWatchdogId);
      this.stopWatchdogId = -1;
    }
    let w: worker.ThreadWorker | null = this.workerThread;
    this.workerThread = null;
    if (w !== null) {
      try {
        w.terminate();
      } catch (e) {
        // 忽略：线程可能已退出
      }
    }
  }

  // ---------- 主线程兜底 ----------

  private startOnMainThread(experimentId: string, config: ExperimentConfig, names: string[], reason: string): void {
    this.log(`${reason}`);
    let runner: ExperimentRunner = new ExperimentRunner();
    let error: string = runner.start(experimentId, config, names);
    if (error !== '') {
      this.log(error);
      this.finish(true, new ExperimentResult(), '');
      return;
    }
    this.runner = runner;
    this.log(`工作单元：${runner.task!.totalUnits()} ${runner.task!.unitLabel()}`);
    this.tickId = setTimeout(() => this.tickMainThread(), 10);
  }

  /**
   * 分帧执行（兜底）：每帧在时间预算内连续执行若干工作单元，然后让出线程刷新界面
   */
  private tickMainThread(): void {
    let runner: ExperimentRunner | null = this.runner;
    if (runner === null) {
      return;
    }
    runner.runSlice(ExperimentStore.MAIN_SLICE_MS);
    this.appendLines(runner.takeFreshLines());
    this.progress = runner.progress();
    this.progressText = runner.progressText();
    this.liveLog = this.logLines.slice(-6);
    if (runner.done()) {
      this.finish(false, null, '');
      return;
    }
    this.tickId = setTimeout(() => this.tickMainThread(), 0);
  }

  // ---------- 收尾 ----------

  private appendLines(lines: string[]): void {
    for (let i: number = 0; i < lines.length; i++) {
      this.logLines.push(lines[i]);
    }
  }

  /**
   * 统一收尾：result 为空时由主线程执行器汇总；stopSummary 为停止时的进度描述
   */
  private finish(stopped: boolean, result: ExperimentResult | null, stopSummary: string): void {
    let info: ExperimentInfo | null = this.info;
    let config: ExperimentConfig | null = this.config;
    let runner: ExperimentRunner | null = this.runner;
    this.runner = null;
    if (this.tickId !== -1) {
      clearTimeout(this.tickId);
      this.tickId = -1;
    }
    this.releaseWorker();
    if (info === null || config === null) {
      this.running = false;
      this.updateKeepAwake();
      return;
    }
    let duration: number = Date.now() - this.startedAt;
    let finalResult: ExperimentResult = result !== null ? result :
      (runner !== null ? runner.buildResult(stopped) : new ExperimentResult());
    finalResult.status = stopped ? 'stopped' : 'completed';
    finalResult.durationMs = duration;
    finalResult.configLines = ExperimentExporter.paramLines(info, config);
    if (stopped) {
      let summary: string = stopSummary !== '' ? stopSummary : (runner !== null ? runner.stopSummary() : '');
      this.log(`实验已手动停止：${summary}`);
    } else {
      this.log(`实验完成，总耗时 ${duration} ms`);
    }
    let ids: string[] = [];
    for (let i: number = 0; i < this.records.length; i++) {
      ids.push(this.records[i].recordId);
    }
    let record: ExperimentRecord = new ExperimentRecord();
    record.recordId = nextId('run', ids);
    record.experimentId = info.experimentId;
    record.title = info.title;
    record.status = stopped ? ExperimentStatus.STOPPED : ExperimentStatus.COMPLETED;
    record.startedAt = new Date(this.startedAt).toLocaleString();
    record.durationMs = duration;
    record.configJson = JSON.stringify(config);
    record.resultJson = JSON.stringify(finalResult);
    record.logText = this.logLines.join('\n');
    this.records.unshift(record);
    DatabaseManager.insertExperimentRecord(record).catch((e: Error) => {
      this.logStore.add('error', `实验结果写入数据库失败：${e.message}`, '实验');
    });
    if (this.batchRunning && !stopped) {
      this.onBatchItemDone(info, config, record);
    }
    hilog.info(0x0000, TAG, 'experiment %{public}s %{public}s in %{public}d ms', info.experimentId, stopped ? 'stopped' : 'done', duration);
    this.logStore.add(stopped ? 'warn' : 'success',
      `${info.title}${stopped ? '已停止' : '完成'}，耗时 ${duration} ms，结果已保存`, '实验');
    this.lastResult = finalResult;
    this.lastRecordId = record.recordId;
    this.running = false;
    this.updateKeepAwake();
    this.progress = 1;
    this.progressText = stopped ? '已停止' : '已完成';
    this.liveLog = this.logLines.slice(-6);
    this.info = null;
    this.config = null;
    // 一键实验：稍作停顿后自动开始下一项
    if (this.batchRunning) {
      this.batchNextId = setTimeout(() => this.runBatchNext(), 400);
    }
  }

  // ============================ 导出 ============================

  /**
   * 某实验指定子实验下最近一条已完成的记录；没有已完成的则返回最近一条
   */
  latestRecordForMode(experimentId: string, mode: string): ExperimentRecord | null {
    let list: ExperimentRecord[] = this.recordsOf(experimentId);
    let fallback: ExperimentRecord | null = null;
    for (let i: number = 0; i < list.length; i++) {
      if (list[i].config().mode !== mode) {
        continue;
      }
      if (list[i].status === ExperimentStatus.COMPLETED) {
        return list[i];
      }
      if (fallback === null) {
        fallback = list[i];
      }
    }
    return fallback;
  }

  /**
   * 某实验最近一条已完成的记录；没有已完成的则返回最近一条（中途停止的）
   */
  latestCompletedRecord(experimentId: string): ExperimentRecord | null {
    let list: ExperimentRecord[] = this.recordsOf(experimentId);
    let fallback: ExperimentRecord | null = null;
    for (let i: number = 0; i < list.length; i++) {
      if (list[i].status === ExperimentStatus.COMPLETED) {
        return list[i];
      }
      if (fallback === null) {
        fallback = list[i];
      }
    }
    return fallback;
  }

  /**
   * 导出单个实验的报告（Markdown：配置、结果表格、原始数据、运行日志，与论文表格 / 图一一对应）
   */
  async exportReport(context: common.Context, recordId: string): Promise<string> {
    let record: ExperimentRecord | null = this.findRecord(recordId);
    let info: ExperimentInfo | null = record !== null ? ExperimentStore.findDefinition(record.experimentId) : null;
    if (record === null || info === null) {
      return '没有可导出的实验记录，请先运行实验';
    }
    this.exporting = true;
    try {
      let entry: ReportEntry = new ReportEntry(info, record, this.deviceNames(record.config().deviceIds));
      let text: string = `# ${PaperReport.TITLE}\n\n> 单实验报告；完整任务说明见"一键导出全部实验数据"生成的汇总报告。\n\n` +
        `## 给 AI 的任务说明\n\n${PaperReport.aiInstructions()}\n\n` + PaperReport.renderExperiment(entry, 1);
      let fileName: string = `${info.experimentId}_实验报告_${ExperimentExporter.formatTime(Date.now())}.md`;
      let path: string = ExperimentExporter.writeSandbox(context, fileName, text);
      let saved: string = await ExperimentExporter.saveWithPicker(context, fileName, text, ['Markdown 文档(.md)|.md']);
      this.logStore.add('success', `导出实验报告：${record.title}`, '实验');
      if (saved === '') {
        return `已取消另存；报告已写入沙箱：${path}`;
      }
      return saved.startsWith('保存失败') ? `${saved}；报告已写入沙箱：${path}` : `已导出 ${fileName}`;
    } finally {
      this.exporting = false;
    }
  }

  /**
   * 一键导出全部实验的数据包：汇总报告（Markdown，含全部表格 / 图表数据 / 结论 / 原始数据）
   * + 各实验的原始数据 CSV 与运行日志，压缩为 zip 后通过保存选择器另存；压缩失败时退化为单个 Markdown
   */
  async exportAll(context: common.Context): Promise<string> {
    let entries: ReportEntry[] = [];
    let missing: string[] = [];
    let all: ExperimentInfo[] = ExperimentDefinitions.ALL;
    for (let i: number = 0; i < all.length; i++) {
      // 有子实验的实验（如实验二 A / B）每个子实验各取一条记录，分别对应论文的不同表格
      let modes: string[] = all[i].modes.length > 0 ? all[i].modes : [''];
      for (let m: number = 0; m < modes.length; m++) {
        let record: ExperimentRecord | null = this.latestRecordForMode(all[i].experimentId, modes[m]);
        if (record === null) {
          missing.push(`${all[i].title}${modes[m] === '' ? '' : `（${modes[m]}）`}`);
          continue;
        }
        let entry: ReportEntry = new ReportEntry(all[i], record, this.deviceNames(record.config().deviceIds));
        entry.titleSuffix = modes[m];
        entries.push(entry);
      }
    }
    if (entries.length === 0) {
      return '尚未运行任何实验，请先运行实验后再导出';
    }
    if (this.running) {
      return '实验正在运行，请等待完成或停止后再导出';
    }
    this.exporting = true;
    try {
      let stamp: string = ExperimentExporter.formatTime(Date.now());
      let dir: string = ExperimentExporter.makeSubDir(context, `paper_${stamp}`);
      if (dir === '') {
        return '导出失败：无法创建导出目录';
      }
      let mdText: string = PaperReport.renderAll(entries, 'HarmonySmartHome 1.0.0');
      let mdPath: string = ExperimentExporter.writeTextFile(dir, '论文实验数据报告.md', mdText);
      for (let i: number = 0; i < entries.length; i++) {
        let e: ReportEntry = entries[i];
        let fileBase: string = e.fileBase();
        ExperimentExporter.writeTextFile(dir, `${fileBase}_raw.csv`, PaperReport.rawCsv(e.record, e.info));
        ExperimentExporter.writeTextFile(dir, `${fileBase}_log.txt`,
          ExperimentExporter.buildLog(e.info, e.record, e.deviceNames));
      }
      let zipPath: string = `${dir}.zip`;
      let zipped: boolean = await ExperimentExporter.zipFolder(dir, zipPath);
      let fileName: string = zipped ? `论文实验数据包_${stamp}.zip` : `论文实验数据报告_${stamp}.md`;
      let suffix: string[] = zipped ? ['压缩包(.zip)|.zip'] : ['Markdown 文档(.md)|.md'];
      let saved: string = await ExperimentExporter.saveFileWithPicker(context, fileName, zipped ? zipPath : mdPath, suffix);
      this.logStore.add('success', `一键导出论文实验数据包（${entries.length} 个实验）`, '实验');
      let missingNote: string = missing.length > 0 ? `；未运行：${missing.join('、')}` : '';
      if (saved === '') {
        return `已取消保存；文件已生成：${dir}${missingNote}`;
      }
      return saved.startsWith('保存失败') ? `${saved}；文件已生成：${dir}${missingNote}` :
        `已导出 ${fileName}（${entries.length} 个实验的报告、原始数据与日志，解压后打开"论文实验数据报告.md"）${missingNote}`;
    } finally {
      this.exporting = false;
    }
  }

  private log(line: string): void {
    let stamp: Date = new Date();
    let p = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    this.logLines.push(`${p(stamp.getHours())}:${p(stamp.getMinutes())}:${p(stamp.getSeconds())} ${line}`);
  }
}
