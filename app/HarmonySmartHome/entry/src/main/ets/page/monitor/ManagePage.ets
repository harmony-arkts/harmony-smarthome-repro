import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { Stores } from '../../store/Stores';
import { ExperimentStore, BatchProgressView } from '../../store/experiment/ExperimentStore';
import { DISTRIBUTED_MANAGER, PeerDevice } from '../../util/DistributedManager';
import {
  ExperimentInfo, ExperimentRecord, ExperimentResult, ExperimentStatus, LogEntry
} from '../../model/Models';

/**
 * 管理页：分布式设备、链路调度、论文实验与日志，严格自上而下
 */
@ComponentV2
export struct ManagePage {
  latestSummary(info: ExperimentInfo): string {
    let record: ExperimentRecord | null = Stores.experimentStore.latestRecord(info.experimentId);
    if (record === null) {
      return '尚未运行';
    }
    let result: ExperimentResult = record.result();
    if (result.metrics.length === 0 || result.columns.length < 2) {
      return record.status === ExperimentStatus.STOPPED ? '已停止' : '已完成（无数据）';
    }
    return `${result.columns[1]}：${result.metrics[0].cells[1]}`;
  }

  aboutToAppear(): void {
    // 一键实验全部完成后自动生成数据包（弹出保存对话框）
    Stores.experimentStore.onBatchFinished = (completed: number, total: number, seconds: number) => {
      promptAction.showToast({ message: `全部实验完成（${total} 项，${seconds} 秒），正在生成数据包…`, duration: 3000 });
      setTimeout(() => this.exportAll(), 600);
    };
  }

  aboutToDisappear(): void {
    Stores.experimentStore.onBatchFinished = null;
  }

  batchButtonText(): string {
    let store: ExperimentStore = Stores.experimentStore;
    if (store.batchRunning) {
      return `停止全部实验（实验进行中 ${store.batchElapsedS} 秒）`;
    }
    return '一键开始全部实验（实验一 ~ 五，按论文参数）';
  }

  /**
   * 一键开始 / 停止：开始后由 ExperimentStore 依次自动运行各实验
   */
  /**
   * 一键开始 / 停止：开始时若存在上次中断的进度，询问从中断处继续还是重新全部运行
   */
  onBatchButton(): void {
    let store: ExperimentStore = Stores.experimentStore;
    if (store.batchRunning) {
      store.stopAll();
      return;
    }
    let progress: BatchProgressView = store.resumableSummary();
    if (progress.doneCount > 0) {
      this.getUIContext().showAlertDialog({
        title: '继续上次的实验？',
        message: `上次一键实验已完成 ${progress.doneCount} / ${progress.total} 项后中断（${progress.time}）。` +
          `可从中断处继续，或重新全部运行。`,
        autoCancel: true,
        alignment: DialogAlignment.Center,
        primaryButton: {
          value: '重新全部运行',
          fontColor: '#007DFF',
          action: () => {
            this.launchBatch(false);
          }
        },
        secondaryButton: {
          value: '从中断处继续',
          fontColor: '#007DFF',
          action: () => {
            this.launchBatch(true);
          }
        }
      });
      return;
    }
    this.launchBatch(false);
  }

  private launchBatch(resume: boolean): void {
    let message: string = Stores.experimentStore.startAll(resume);
    if (message !== '') {
      promptAction.showToast({ message: message });
    }
  }

  /**
   * 一键导出全部实验的论文数据包（汇总报告 + 原始数据 + 日志，zip）
   */
  exportAll(): void {
    if (Stores.experimentStore.exporting) {
      return;
    }
    let host = this.getUIContext().getHostContext();
    if (host === undefined) {
      promptAction.showToast({ message: '无法获取应用上下文' });
      return;
    }
    promptAction.showToast({ message: '正在生成数据包…' });
    Stores.experimentStore.exportAll(host as common.Context).then((message: string) => {
      promptAction.showToast({ message: message, duration: 4000 });
    }).catch((e: Error) => {
      promptAction.showToast({ message: `导出失败：${e.message}` });
    });
  }

  build() {
    Column() {
      Text('系统管理')
        .fontSize(22).fontWeight(FontWeight.Bold).fontColor('#1A1A1A')
        .width('100%')
        .padding({ left: 16, top: 16, bottom: 12 })

      Scroll() {
        Column() {
          // 论文实验验证卡片
          Column() {
            Row() {
              Text('论文实验验证').fontSize(16).fontWeight(FontWeight.Medium).layoutWeight(1)
              Text(Stores.experimentStore.running ? '实验运行中' : `${Stores.experimentStore.records.length} 条记录`)
                .fontSize(12).fontColor(Stores.experimentStore.running ? '#007DFF' : '#999999')
            }
            .width('100%')
            Text('对应论文 3.3 / 4.3 / 5.3 节：设备发现、指令时延、行为预测、隐私保护与系统可用性')
              .fontSize(12).fontColor('#999999')
              .alignSelf(ItemAlign.Start).margin({ top: 6 })

            ForEach(ExperimentStore.definitions(), (info: ExperimentInfo) => {
              Row() {
                Text(info.icon).fontSize(20).width(32)
                Column() {
                  Text(info.title).fontSize(14).fontWeight(FontWeight.Medium).fontColor('#333333')
                  Text(info.chapter).fontSize(11).fontColor('#999999').margin({ top: 2 })
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                Column() {
                  Text(this.latestSummary(info)).fontSize(11).fontColor('#007DFF').maxLines(1)
                  Text(Stores.experimentStore.running &&
                    Stores.experimentStore.currentExperimentId === info.experimentId ?
                    `${Math.round(Stores.experimentStore.progress * 100)}%` : '进入 ›')
                    .fontSize(11).fontColor('#999999').margin({ top: 2 })
                }
                .alignItems(HorizontalAlign.End).margin({ left: 8 })
              }
              .width('100%')
              .padding({ top: 10, bottom: 10 })
              .border({ width: { bottom: 1 }, color: '#F5F5F5' })
              .onClick(() => router.pushUrl({
                url: 'page/experiment/ExperimentDetailPage', params: { experimentId: info.experimentId }
              }))
            }, (info: ExperimentInfo) => info.experimentId)
            Text('按论文 3.3 / 4.3 / 5.3 节的实验设置，从实验一到实验五（含各子实验）依次自动运行：每个实验使用论文默认参数、默认重复次数、全部对比选项与当前家庭的全部设备，完成后保存结果与结论说明')
              .fontSize(11).fontColor('#999999').lineHeight(16).margin({ top: 10, bottom: 10 })
            Button(this.batchButtonText())
              .width('100%').height(40).fontSize(14)
              .backgroundColor(Stores.experimentStore.batchRunning ? '#FF3B30' : '#1F1F1F').fontColor('#FFFFFF')
              .enabled(!Stores.experimentStore.exporting)
              .onClick(() => this.onBatchButton())
            if (Stores.experimentStore.batchRunning) {
              Row({ space: 8 }) {
                Progress({ value: Stores.experimentStore.batchIndex - (Stores.experimentStore.running ? 1 : 0),
                  total: Math.max(1, Stores.experimentStore.batchTotal), type: ProgressType.Linear })
                  .layoutWeight(1).color('#1F1F1F').backgroundColor('#E5E5E5')
                Text(`${Stores.experimentStore.batchIndex}/${Stores.experimentStore.batchTotal}`)
                  .fontSize(11).fontColor('#666666')
              }.width('100%').margin({ top: 10 })
              Text(Stores.experimentStore.batchTitle).fontSize(12).fontColor('#333333')
                .width('100%').margin({ top: 6 }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(`已自动保存 ${Stores.experimentStore.batchSaved} / ${Stores.experimentStore.batchTotal} 项，中断后可续跑`)
                .fontSize(11).fontColor('#999999').width('100%').margin({ top: 4 })
              if (Stores.experimentStore.running) {
                Text(Stores.experimentStore.progressText).fontSize(11).fontColor('#666666')
                  .width('100%').margin({ top: 4 })
                Text(Stores.experimentStore.liveLog.length > 0 ?
                  Stores.experimentStore.liveLog[Stores.experimentStore.liveLog.length - 1] : '')
                  .fontSize(11).fontColor('#999999').width('100%').margin({ top: 4 })
                  .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            Divider().color('#EEEEEE').margin({ top: 14 })
            Text('导出内容与论文表 3-6 ~ 3-12、表 4-5、表 5-3、表 5-4 及图 3-6 ~ 3-9、4-3、4-4、5-2 ~ 5-4 一一对应，含表格数据、图表数据、结论要点与原始样本')
              .fontSize(11).fontColor('#999999').lineHeight(16).margin({ top: 14, bottom: 10 })
            Button(Stores.experimentStore.exporting ? '正在导出…' : '一键导出全部实验数据')
              .width('100%').height(40).fontSize(14)
              .backgroundColor('#007DFF').fontColor('#FFFFFF')
              .enabled(!Stores.experimentStore.exporting)
              .onClick(() => this.exportAll())
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })

          // 分布式软总线卡片
          Column() {
            Row() {
              Text('分布式软总线')
                .fontSize(16).fontWeight(FontWeight.Medium).layoutWeight(1)
              Text(DISTRIBUTED_MANAGER.isDiscovering() ? '发现中' : '就绪')
                .fontSize(12).fontColor(DISTRIBUTED_MANAGER.isDiscovering() ? '#FAAD14' : '#52C41A')
            }
            .width('100%')

            Text(`可信设备 ${Stores.linkStore.peers.length} 台 · 超级终端能力聚合`)
              .fontSize(12).fontColor('#999999')
              .alignSelf(ItemAlign.Start).margin({ top: 6 })

            Row({ space: 8 }) {
              Button('刷新设备').fontSize(12).height(34).layoutWeight(1)
                .backgroundColor('#007DFF')
                .onClick(() => {
                  Stores.linkStore.refreshPeers();
                  promptAction.showToast({ message: '已刷新' });
                })
              Button('开始发现').fontSize(12).height(34).layoutWeight(1)
                .backgroundColor('#E8F0FE').fontColor('#007DFF')
                .onClick(() => {
                  DISTRIBUTED_MANAGER.startDiscovery();
                  Stores.logStore.add('info', '已启动分布式设备发现', '分布式');
                })
              Button('停止发现').fontSize(12).height(34).layoutWeight(1)
                .backgroundColor('#F0F0F0').fontColor('#666666')
                .onClick(() => DISTRIBUTED_MANAGER.stopDiscovery())
            }
            .width('100%')
            .margin({ top: 12 })

            ForEach(Stores.linkStore.peers, (peer: PeerDevice) => {
              Row() {
                Text('📱').fontSize(18).width(26)
                Text(peer.deviceName).fontSize(14).fontColor('#333333').layoutWeight(1)
                Text(peer.typeName).fontSize(12).fontColor('#999999')
              }
              .width('100%')
              .padding({ top: 8, bottom: 8 })
            })
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })

          // 低时延调度卡片
          Column() {
            Row() {
              Text('低时延调度').fontSize(16).fontWeight(FontWeight.Medium).layoutWeight(1)
              Text(`切换 ${Stores.linkStore.switchCount} 次`).fontSize(12).fontColor('#999999')
            }
            .width('100%')
            Text('四维加权评分 · 滑动窗口 · EWMA · 阈值切换 · 冷却期')
              .fontSize(12).fontColor('#999999')
              .alignSelf(ItemAlign.Start).margin({ top: 6 })
            Button('查看链路监控')
              .width('100%').height(38).margin({ top: 12 }).fontSize(14)
              .backgroundColor('#E8F0FE').fontColor('#007DFF')
              .onClick(() => router.pushUrl({ url: 'page/monitor/LinkMonitorPage' }))
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })

          // 日志卡片
          Column() {
            Text('系统日志').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 8 })
            ForEach(Stores.logStore.logs.slice(-10), (log: LogEntry) => {
              Row() {
                Text(log.time).fontSize(11).fontColor('#BBBBBB').width(66)
                Text(log.message).fontSize(12).fontColor('#666666').layoutWeight(1)
              }
              .width('100%')
              .padding({ top: 4, bottom: 4 })
            })
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 24 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off).align(Alignment.TopStart)
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor('#F5F5F5')
  }
}
