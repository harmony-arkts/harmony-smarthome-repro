import router from '@ohos.router';
import NavigationBar from '../../common/NavigationBar';
import { StatusCard } from '../../common/StatusCard';
import { Stores } from '../../store/Stores';
import { LinkQuality, LogEntry } from '../../model/Models';
import { LINK_SCHEDULER, DataType } from '../../util/LinkScheduler';

/**
 * 链路监控页：多链路评分、协议选择、调度日志，严格自上而下
 */
@Entry
@ComponentV2
struct LinkMonitorPage {
  build() {
    Column() {
      NavigationBar({ middleText: '链路监控中心', leftClick: () => router.back() })

      Scroll() {
        Column() {
          Row() {
            StatusCard({ title: '当前链路', value: Stores.linkStore.activeLink, unit: '', color: '#007DFF' })
            StatusCard({ title: '平均时延', value: `${Stores.linkStore.avgLatency}`, unit: 'ms', color: '#52C41A' })
          }
          .width('100%').margin({ bottom: 12 })

          Column() {
            Text('多链路质量评估').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start)
            Text('评分 = 0.4×带宽 + 0.3×时延 + 0.2×丢包率 + 0.1×功耗，经滑动窗口与 EWMA 平滑')
              .fontSize(11).fontColor('#999999')
              .alignSelf(ItemAlign.Start).margin({ top: 4 })

            ForEach(Stores.linkStore.links, (link: LinkQuality) => {
              Column() {
                Row() {
                  Text(link.linkName).fontSize(15).fontWeight(FontWeight.Medium)
                    .fontColor(link.active ? '#007DFF' : '#333333').layoutWeight(1)
                  if (link.active) {
                    Text('使用中').fontSize(10).fontColor('#FFFFFF')
                      .backgroundColor('#007DFF').borderRadius(10)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  }
                }.width('100%')
                Text(`带宽 ${link.bandwidth.toFixed(0)} · 时延 ${link.latency.toFixed(1)}ms · 丢包 ${(link.lossRate * 100).toFixed(1)}%`)
                  .fontSize(12).fontColor('#666666')
                  .alignSelf(ItemAlign.Start).margin({ top: 8 })
                Row() {
                  Text('综合评分').fontSize(12).fontColor('#999999')
                  Blank()
                  Text(link.score.toFixed(3)).fontSize(13).fontWeight(FontWeight.Bold)
                    .fontColor('#007DFF')
                }.width('100%').margin({ top: 8 })
                Progress({ value: Math.round(link.score * 100), total: 100, type: ProgressType.Linear })
                  .width('100%').color('#007DFF').margin({ top: 4 })
              }
              .width('100%').padding(14).alignItems(HorizontalAlign.Start)
              .margin({ top: 10 })
              .backgroundColor(link.active ? '#F0F7FF' : '#F9F9F9')
              .borderRadius(10)
            })
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })

          Column() {
            Text('协议选择').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start)
            Text(`控制指令 → ${LINK_SCHEDULER.protocolName(LINK_SCHEDULER.selectProtocol(DataType.COMMAND))}`)
              .fontSize(12).fontColor('#666666')
              .alignSelf(ItemAlign.Start).margin({ top: 8 })
            Text(`媒体流 → ${LINK_SCHEDULER.protocolName(LINK_SCHEDULER.selectProtocol(DataType.MEDIA))}`)
              .fontSize(12).fontColor('#666666')
              .alignSelf(ItemAlign.Start).margin({ top: 4 })
            Text('状态上报 → 遥测传输协议')
              .fontSize(12).fontColor('#666666')
              .alignSelf(ItemAlign.Start).margin({ top: 4 })
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })

          Column() {
            Text('调度日志').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 8 })
            ForEach(Stores.logStore.logs.slice(-15), (log: LogEntry) => {
              Row() {
                Text(log.time).fontSize(11).fontColor('#BBBBBB').width(66)
                Text(log.message).fontSize(12).fontColor('#666666').layoutWeight(1)
              }.width('100%').padding({ top: 4, bottom: 4 })
            })
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 24 })
        }
        .width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 12 })
      }
      .width('100%').layoutWeight(1).scrollBar(BarState.Off).align(Alignment.TopStart)
    }
    .width('100%').height('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor('#F5F5F5')
  }
}
