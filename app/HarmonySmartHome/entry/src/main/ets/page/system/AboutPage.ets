import router from '@ohos.router';
import NavigationBar from '../../common/NavigationBar';

/**
 * 关于页
 */
@Entry
@ComponentV2
struct AboutPage {
  build() {
    Column() {
      NavigationBar({ middleText: '关于系统', leftClick: () => router.back() })

      Scroll() {
        Column() {
          Column() {
            Text('智').fontSize(36).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
          }
          .width(80).height(80).borderRadius(20).backgroundColor('#007DFF')
          .justifyContent(FlexAlign.Center).alignSelf(ItemAlign.Start)
          .margin({ top: 24, bottom: 16 })

          Text('智能家居低时延协同控制系统')
            .fontSize(20).fontWeight(FontWeight.Bold).fontColor('#1A1A1A')
            .alignSelf(ItemAlign.Start)
          Text('版本 V1.0.0 · 基于鸿蒙分布式软总线')
            .fontSize(13).fontColor('#999999')
            .alignSelf(ItemAlign.Start).margin({ top: 8 })

          Column() {
            Text('系统简介').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
            Text('本系统面向鸿蒙生态，基于分布式软总线能力实现智能家居设备的低时延协同控制。'
              + '系统采用多链路智能调度、端侧行为预测与隐私保护协同训练三项核心技术，'
              + '在局域网内实现毫秒级跨设备控制，断网时可通过蓝牙备用通道维持基本控制能力。')
              .fontSize(13).fontColor('#666666').lineHeight(22).alignSelf(ItemAlign.Start)
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 24 })

          Column() {
            Text('核心技术创新').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
            Text('1. 多链路智能调度：带宽/时延/丢包率/功耗四维加权评分，滑动窗口与 EWMA 平滑，阈值切换与冷却期机制')
              .fontSize(13).fontColor('#666666').lineHeight(20)
              .alignSelf(ItemAlign.Start).margin({ bottom: 8 })
            Text('2. 端侧行为预测：基于最近操作序列的轻量预测，置信度超阈值时触发可确认、可回退的预执行')
              .fontSize(13).fontColor('#666666').lineHeight(20)
              .alignSelf(ItemAlign.Start).margin({ bottom: 8 })
            Text('3. 隐私协同训练：联邦学习共享模型更新，梯度裁剪加噪，原始家庭行为数据不上云')
              .fontSize(13).fontColor('#666666').lineHeight(20).alignSelf(ItemAlign.Start)
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })

          Column() {
            Text('技术信息').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
            Row() {
              Text('开发框架').fontSize(13).fontColor('#999999')
              Blank()
              Text('HarmonyOS ArkTS / ArkUI').fontSize(13).fontColor('#666666')
            }.width('100%').padding({ top: 6, bottom: 6 })
            Row() {
              Text('设备发现').fontSize(13).fontColor('#999999')
              Blank()
              Text('分布式软总线').fontSize(13).fontColor('#666666')
            }.width('100%').padding({ top: 6, bottom: 6 })
            Row() {
              Text('传输协议').fontSize(13).fontColor('#999999')
              Blank()
              Text('消息/字节流/遥测').fontSize(13).fontColor('#666666')
            }.width('100%').padding({ top: 6, bottom: 6 })
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12)
          .margin({ top: 12, bottom: 24 })
        }
        .width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16 })
      }
      .width('100%').layoutWeight(1).scrollBar(BarState.Off).align(Alignment.TopStart)
    }
    .width('100%').height('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor('#F5F5F5')
  }
}
