import router from '@ohos.router';
import NavigationBar from '../../common/NavigationBar';
import { Stores } from '../../store/Stores';

/**
 * 设置页
 */
@Entry
@ComponentV2
struct SettingsPage {
  build() {
    Column() {
      NavigationBar({ middleText: '设置', leftClick: () => router.back() })

      Scroll() {
        Column() {
          Column() {
            Text('控制设置').fontSize(14).fontColor('#999999')
              .alignSelf(ItemAlign.Start).margin({ bottom: 8 })
            this.switchItem('自动发现设备', '启动后自动扫描周边设备',
              Stores.systemStore.autoDiscovery, (v: boolean) => { Stores.systemStore.setAutoDiscovery(v); })
            this.switchItem('低时延调度模式', '启用多链路智能调度与协议自适应',
              Stores.systemStore.lowLatencyMode, (v: boolean) => {
                Stores.systemStore.setLowLatencyMode(v);
                Stores.logStore.add('info', `低时延调度模式已${v ? '开启' : '关闭'}`, '设置');
              })
            this.switchItem('隐私增强模式', '联邦学习梯度裁剪与差分隐私',
              Stores.systemStore.privacyMode, (v: boolean) => { Stores.systemStore.setPrivacyMode(v); })
            this.switchItem('消息通知', '接收设备与场景通知',
              Stores.systemStore.notificationEnabled, (v: boolean) => {
                Stores.systemStore.setNotificationEnabled(v);
              })
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })

          Column() {
            Text('管理入口').fontSize(14).fontColor('#999999')
              .alignSelf(ItemAlign.Start).margin({ bottom: 8 })
            this.navItem('🏠', '家庭管理', () => router.pushUrl({ url: 'page/family/FamilyManagePage' }))
            this.navItem('🚪', '房间管理', () => router.pushUrl({ url: 'page/family/RoomManagePage' }))
            this.navItem('🔔', '通知管理', () => router.pushUrl({ url: 'page/system/NotificationPage' }))
            this.navItem('📋', '日志管理', () => router.pushUrl({ url: 'page/system/LogPage' }))
            this.navItem('🔗', '设备联动', () => router.pushUrl({ url: 'page/scene/LinkagePage' }))
            this.navItem('📡', '链路监控', () => router.pushUrl({ url: 'page/monitor/LinkMonitorPage' }))
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })

          Column() {
            Text('其他').fontSize(14).fontColor('#999999')
              .alignSelf(ItemAlign.Start).margin({ bottom: 8 })
            this.navItem('💬', '意见反馈', () => router.pushUrl({ url: 'page/system/FeedbackPage' }))
            this.navItem('ℹ️', '关于系统', () => router.pushUrl({ url: 'page/system/AboutPage' }))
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

  @Builder
  switchItem(title: string, desc: string, value: boolean, onChange: (v: boolean) => void) {
    Row() {
      Column() {
        Text(title).fontSize(15).fontColor('#333333')
        Text(desc).fontSize(11).fontColor('#999999').margin({ top: 3 })
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: value })
        .selectedColor('#007DFF')
        .onChange((v: boolean) => onChange(v))
    }
    .width('100%').height(60)
    .border({ width: { bottom: 1 }, color: '#F5F5F5' })
  }

  @Builder
  navItem(icon: string, title: string, action: () => void) {
    Row() {
      Text(icon).fontSize(18).width(28)
      Text(title).fontSize(15).fontColor('#333333').layoutWeight(1)
      Text('›').fontSize(20).fontColor('#CCCCCC')
    }
    .width('100%').height(50).onClick(action)
    .border({ width: { bottom: 1 }, color: '#F5F5F5' })
  }
}
