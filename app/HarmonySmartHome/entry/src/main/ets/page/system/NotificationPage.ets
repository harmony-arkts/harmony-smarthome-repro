import router from '@ohos.router';
import NavigationBar from '../../common/NavigationBar';
import { Stores } from '../../store/Stores';
import { NotificationInfo, NotificationType } from '../../model/Models';

/**
 * 通知管理页
 */
@Entry
@ComponentV2
struct NotificationPage {
  @Local filterIndex: number = 0;
  private filters: string[] = ['全部', '设备', '场景', '安防', '系统'];

  typeName(type: NotificationType): string {
    if (type === NotificationType.DEVICE) return '设备';
    if (type === NotificationType.SCENE) return '场景';
    if (type === NotificationType.SECURITY) return '安防';
    return '系统';
  }

  removeNotification(notification: NotificationInfo): void {
    Stores.systemStore.removeNotification(notification.notificationId);
  }

  build() {
    Column() {
      NavigationBar({
        middleText: '通知管理', leftClick: () => router.back(),
        rightText: '清空', rightViewHide: false,
        rightClick: () => Stores.systemStore.clearNotifications()
      })

      Scroll() {
        Column() {
          Row() {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.filters, (filter: string, index: number) => {
                Text(filter).fontSize(13)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .backgroundColor(this.filterIndex === index ? '#007DFF' : '#FFFFFF')
                  .fontColor(this.filterIndex === index ? '#FFFFFF' : '#666666')
                  .borderRadius(16).margin({ right: 8, bottom: 8 })
                  .onClick(() => { this.filterIndex = index; })
              }, (filter: string) => filter)
            }.layoutWeight(1)
            if (Stores.systemStore.unreadCount() > 0) {
              Text(`全部已读 (${Stores.systemStore.unreadCount()})`).fontSize(12).fontColor('#007DFF')
                .margin({ bottom: 8 })
                .onClick(() => Stores.systemStore.readAllNotifications())
            }
          }.width('100%').alignItems(VerticalAlign.Top).margin({ bottom: 4 })

          ForEach(Stores.systemStore.filterNotifications(this.filterIndex), (notification: NotificationInfo) => {
            Column() {
              Row() {
                Text(this.typeName(notification.type)).fontSize(11)
                  .fontColor(notification.isRead ? '#999999' : '#FFFFFF')
                  .backgroundColor(notification.isRead ? '#F0F0F0' : '#007DFF')
                  .borderRadius(10).padding({ left: 8, right: 8, top: 2, bottom: 2 })
                Blank()
                Text(notification.time).fontSize(11).fontColor('#BBBBBB')
                Text('×').fontSize(16).fontColor('#CCCCCC').margin({ left: 8 })
                  .onClick(() => this.removeNotification(notification))
              }.width('100%')
              Text(notification.title).fontSize(15).fontWeight(FontWeight.Medium)
                .fontColor('#1A1A1A').alignSelf(ItemAlign.Start).margin({ top: 10 })
              Text(notification.content).fontSize(13).fontColor('#666666')
                .alignSelf(ItemAlign.Start).margin({ top: 4 })
            }
            .width('100%').padding(14).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 10 })
            .onClick(() => Stores.systemStore.readNotification(notification.notificationId))
          }, (notification: NotificationInfo) => notification.notificationId)
        }
        .width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 12, bottom: 24 })
      }
      .width('100%').layoutWeight(1).scrollBar(BarState.Off).align(Alignment.TopStart)
    }
    .width('100%').height('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor('#F5F5F5')
  }
}
