import { worker, MessageEvents, ThreadWorkerGlobalScope } from '@kit.ArkTS';
import { ExperimentConfig, ExperimentResult } from '../model/Models';
import { ExperimentRunner } from '../util/experiment/ExperimentRunner';
import { WorkerRequest, WorkerResponse } from '../util/experiment/WorkerMessages';

/**
 * 实验计算子线程：接收主线程的启动指令，在独立线程中执行实验并按切片回传进度。
 * 实验计算量较大（如实验四的联邦训练），放到子线程可避免阻塞界面线程被系统判定为无响应。
 */

const workerPort: ThreadWorkerGlobalScope = worker.workerPort;
let stopRequested: boolean = false;
/** 单个切片的计算时长（毫秒）；切片之间让出线程以接收停止消息 */
const SLICE_MS: number = 200;

workerPort.onmessage = (event: MessageEvents): void => {
  let msg: WorkerRequest = event.data as WorkerRequest;
  if (msg.type === 'stop') {
    stopRequested = true;
    return;
  }
  if (msg.type === 'start') {
    stopRequested = false;
    runExperiment(msg);
  }
};

function post(resp: WorkerResponse): void {
  workerPort.postMessage(resp);
}

function emptyResponse(type: string): WorkerResponse {
  let resp: WorkerResponse = {
    type: type,
    progress: 0,
    text: '',
    lines: [],
    resultJson: '',
    stopped: false,
    message: ''
  };
  return resp;
}

/**
 * 执行一次实验：按切片推进并回传进度；收到停止请求后以 stopped 状态结束
 */
async function runExperiment(msg: WorkerRequest): Promise<void> {
  let runner: ExperimentRunner = new ExperimentRunner();
  let config: ExperimentConfig = ExperimentConfig.fromJson(msg.configJson);
  let error: string = runner.start(msg.experimentId, config, msg.deviceNames);
  if (error !== '') {
    let err: WorkerResponse = emptyResponse('error');
    err.message = error;
    err.lines = runner.takeFreshLines();
    post(err);
    return;
  }
  try {
    while (!runner.done() && !stopRequested) {
      runner.runSlice(SLICE_MS);
      let prog: WorkerResponse = emptyResponse('progress');
      prog.progress = runner.progress();
      prog.text = runner.progressText();
      prog.lines = runner.takeFreshLines();
      post(prog);
      // 让出线程，使 onmessage 有机会处理停止请求
      await new Promise<void>((resolve: () => void) => setTimeout(resolve, 0));
    }
    let result: ExperimentResult = runner.buildResult(stopRequested);
    let done: WorkerResponse = emptyResponse('done');
    done.resultJson = JSON.stringify(result);
    done.stopped = stopRequested;
    done.progress = 1;
    done.lines = runner.takeFreshLines();
    post(done);
  } catch (e) {
    let err: Error = e as Error;
    let fail: WorkerResponse = emptyResponse('error');
    fail.message = `实验执行出错：${err.message}`;
    fail.lines = runner.takeFreshLines();
    post(fail);
  }
}
