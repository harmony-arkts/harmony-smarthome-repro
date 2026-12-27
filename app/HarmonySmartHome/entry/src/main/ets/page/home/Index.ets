import router from '@ohos.router';
import { Stores } from '../../store/Stores';
import { HomePage } from './HomePage';
import { ScenePage } from '../scene/ScenePage';
import { MinePage } from '../system/MinePage';
import { ManagePage } from '../monitor/ManagePage';

/**
 * 主页面：底部四个 Tab（设备首页、场景、我的、管理）
 */
@Entry
@ComponentV2
struct Index {
  @Local currentIndex: number = 0;

  aboutToAppear(): void {
    if (!Stores.systemStore.isLogin) {
      router.replaceUrl({ url: 'page/system/LoginPage' });
    }
  }

  @Builder
  tabBuilder(title: string, normalIcon: Resource, selectedIcon: Resource, index: number) {
    Column() {
      Image(this.currentIndex === index ? selectedIcon : normalIcon)
        .width(26)
        .height(26)
        .objectFit(ImageFit.Contain)
      Text(title)
        .fontSize(12)
        .fontColor(this.currentIndex === index ? '#007DFF' : '#999999')
        .margin({ top: 3 })
    }
    .width('100%')
    .height(56)
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Column() {
      Tabs({ barPosition: BarPosition.End, index: this.currentIndex }) {
        TabContent() { HomePage() }
          .tabBar(this.tabBuilder('设备',
            $r('app.media.tab_icon_home'), $r('app.media.tab_icon_home_sel'), 0))
        TabContent() { ScenePage() }
          .tabBar(this.tabBuilder('场景',
            $r('app.media.tab_icon_smart'), $r('app.media.tab_icon_smart_sel'), 1))
        TabContent() { MinePage() }
          .tabBar(this.tabBuilder('我的',
            $r('app.media.tab_icon_mine'), $r('app.media.tab_icon_mine_sel'), 2))
        TabContent() { ManagePage() }
          .tabBar(this.tabBuilder('管理',
            $r('app.media.tab_icon_mine'), $r('app.media.tab_icon_mine_sel'), 3))
      }
      .onChange((index: number) => {
        this.currentIndex = index;
      })
      .scrollable(false)
      .width('100%')
      .layoutWeight(1)
      .backgroundColor('#FFFFFF')
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F5F5F5')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
