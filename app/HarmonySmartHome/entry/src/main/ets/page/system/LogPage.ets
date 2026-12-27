import router from '@ohos.router';
import NavigationBar from '../../common/NavigationBar';
import { Stores } from '../../store/Stores';
import { LogEntry } from '../../model/Models';

/**
 * 日志管理页
 */
@Entry
@ComponentV2
struct LogPage {
  @Local filterIndex: number = 0;
  private filters: string[] = ['全部', '系统', '设备', '场景', '家庭', '房间', '联动', '分享', '添加设备', '分布式', '实验'];

  levelColor(level: string): string {
    if (level === 'success') return '#52C41A';
    if (level === 'warn') return '#FAAD14';
    if (level === 'error') return '#FF3B30';
    return '#007DFF';
  }

  build() {
    Column() {
      NavigationBar({
        middleText: '日志管理', leftClick: () => router.back(),
        rightText: '清空', rightViewHide: false,
        rightClick: () => Stores.logStore.clear()
      })

      Column() {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.filters, (filter: string, index: number) => {
            Text(filter).fontSize(12)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .backgroundColor(this.filterIndex === index ? '#007DFF' : '#FFFFFF')
              .fontColor(this.filterIndex === index ? '#FFFFFF' : '#666666')
              .borderRadius(14)
              .onClick(() => { this.filterIndex = index; })
          })
        }.width('100%')
      }
      .width('100%').padding({ left: 16, right: 16, top: 12 })

      Scroll() {
        Column() {
          ForEach(Stores.logStore.filter(this.filters[this.filterIndex]), (log: LogEntry) => {
            Row() {
              Circle().width(6).height(6).fill(this.levelColor(log.level)).margin({ right: 8 })
              Column() {
                Row() {
                  Text(log.category).fontSize(12).fontColor(this.levelColor(log.level))
                  Blank()
                  Text(log.time).fontSize(10).fontColor('#BBBBBB')
                }.width('100%')
                Text(log.message).fontSize(12).fontColor('#666666').margin({ top: 4 })
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Text('×').fontSize(16).fontColor('#CCCCCC').margin({ left: 6 })
                .onClick(() => Stores.logStore.removeLog(log.logId))
            }
            .width('100%').padding({ top: 8, bottom: 8 })
            .border({ width: { bottom: 1 }, color: '#F0F0F0' })
          }, (log: LogEntry) => `${log.logId}`)
        }
        .width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, bottom: 24 })
      }
      .width('100%').layoutWeight(1).scrollBar(BarState.Off).align(Alignment.TopStart)
    }
    .width('100%').height('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor('#F5F5F5')
  }
}
