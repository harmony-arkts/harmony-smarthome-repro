import router from '@ohos.router';
import { Stores } from '../../store/Stores';
import { SceneInfo } from '../../model/Models';

/**
 * 场景列表页：严格自上而下排列
 */
@ComponentV2
export struct ScenePage {
  build() {
    Column() {
      Row() {
        Text('智能场景')
          .fontSize(22).fontWeight(FontWeight.Bold).fontColor('#1A1A1A')
        Blank()
        Text('+ 新建')
          .fontSize(13).fontColor('#007DFF')
          .onClick(() => router.pushUrl({ url: 'page/scene/SceneCreatePage' }))
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 16, bottom: 12 })

      Scroll() {
        Grid() {
          ForEach(Stores.sceneStore.scenes, (scene: SceneInfo) => {
            GridItem() { this.sceneItem(scene) }
          }, (scene: SceneInfo): string => scene.sceneId)
        }
        .columnsTemplate('1fr 1fr')
        .columnsGap(12)
        .rowsGap(12)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 24 })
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

  @Builder
  sceneItem(scene: SceneInfo) {
    Column() {
      Row() {
        Text(scene.icon).fontSize(30)
        Blank()
        if (scene.active) {
          Text('运行中')
            .fontSize(10).fontColor('#FFFFFF').backgroundColor('#52C41A')
            .borderRadius(10).padding({ left: 6, right: 6, top: 2, bottom: 2 })
        }
      }
      .width('100%')

      Text(scene.sceneName)
        .fontSize(16).fontWeight(FontWeight.Medium).fontColor('#1A1A1A')
        .margin({ top: 14 }).alignSelf(ItemAlign.Start)
      Text(scene.description)
        .fontSize(12).fontColor('#999999')
        .margin({ top: 4 }).alignSelf(ItemAlign.Start)
      Text(`关联 ${scene.deviceCount} 台设备`)
        .fontSize(11).fontColor('#007DFF')
        .margin({ top: 10 }).alignSelf(ItemAlign.Start)
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor('#FFFFFF')
    .borderRadius(12)
    .onClick(() => {
      router.pushUrl({ url: 'page/scene/SceneDetailPage', params: { sceneId: scene.sceneId } });
    })
  }
}
