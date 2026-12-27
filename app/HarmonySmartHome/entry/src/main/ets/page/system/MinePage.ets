import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import { Stores } from '../../store/Stores';

/**
 * 我的页面：用户信息与管理入口，严格自上而下
 */
@ComponentV2
export struct MinePage {
  build() {
    Column() {
      Row() {
        Column() {
          Text('智').fontSize(26).fontColor('#FFFFFF').fontWeight(FontWeight.Bold)
        }
        .width(56).height(56).borderRadius(28).backgroundColor('#007DFF')
        .justifyContent(FlexAlign.Center)

        Column() {
          Text(Stores.systemStore.phone !== '' ?
            `用户 ${Stores.systemStore.phone}` : '未登录用户')
            .fontSize(17).fontWeight(FontWeight.Medium).fontColor('#1A1A1A')
          Text('个人智能家居账号')
            .fontSize(12).fontColor('#999999').margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .margin({ left: 14 })
      }
      .width('100%')
      .padding(16)
      .alignItems(VerticalAlign.Center)
      .backgroundColor('#FFFFFF')

      Scroll() {
        Column() {
          // 家庭与设备
          Column() {
            Text('家庭与设备').fontSize(13).fontColor('#999999')
              .alignSelf(ItemAlign.Start).padding({ left: 16, top: 10, bottom: 4 })
            this.menuItem('🏠', '家庭管理', () => router.pushUrl({ url: 'page/family/FamilyManagePage' }));
            this.menuItem('🚪', '房间管理', () => router.pushUrl({ url: 'page/family/RoomManagePage' }));
            this.menuItem('🔗', '设备联动', () => router.pushUrl({ url: 'page/scene/LinkagePage' }));
          }
          .width('100%').alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ left: 16, right: 16, bottom: 12 })

          // 信息与监控
          Column() {
            Text('信息与监控').fontSize(13).fontColor('#999999')
              .alignSelf(ItemAlign.Start).padding({ left: 16, top: 10, bottom: 4 })
            this.menuItem('🔔', `通知管理${Stores.systemStore.unreadCount() > 0 ?
              ' (' + Stores.systemStore.unreadCount() + ')' : ''}`,
              () => router.pushUrl({ url: 'page/system/NotificationPage' }));
            this.menuItem('📋', '日志管理', () => router.pushUrl({ url: 'page/system/LogPage' }));
            this.menuItem('📡', '链路监控', () => router.pushUrl({ url: 'page/monitor/LinkMonitorPage' }));
            this.menuItem('⚙️', '系统设置', () => router.pushUrl({ url: 'page/system/SettingsPage' }));
          }
          .width('100%').alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ left: 16, right: 16, bottom: 12 })

          // 预测与账号
          Column() {
            Text('预测与账号').fontSize(13).fontColor('#999999')
              .alignSelf(ItemAlign.Start).padding({ left: 16, top: 10, bottom: 4 })
            this.menuItem('📊', '行为预测', () =>
              promptAction.showToast({ message: Stores.deviceStore.prediction }));
            this.menuItem('🚪', '退出登录', () => {
              Stores.systemStore.logout();
              router.replaceUrl({ url: 'page/system/LoginPage' });
            });
          }
          .width('100%').alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12)
          .margin({ left: 16, right: 16, bottom: 24 })
        }
        .width('100%').alignItems(HorizontalAlign.Start)
      }
      .width('100%').layoutWeight(1).scrollBar(BarState.Off).align(Alignment.TopStart)
    }
    .width('100%').height('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor('#F5F5F5')
  }

  @Builder
  menuItem(icon: string, title: string, action: () => void) {
    Row() {
      Text(icon).fontSize(18).width(28)
      Text(title).fontSize(15).fontColor('#333333').layoutWeight(1)
      Text('›').fontSize(20).fontColor('#CCCCCC')
    }
    .width('100%')
    .height(52)
    .padding({ left: 16, right: 16 })
    .onClick(action)
    .border({ width: { bottom: 1 }, color: '#F5F5F5' })
  }
}
