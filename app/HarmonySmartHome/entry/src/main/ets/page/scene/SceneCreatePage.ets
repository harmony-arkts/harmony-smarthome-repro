import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { Stores } from '../../store/Stores';
import { DeviceInfo } from '../../model/Models';

/**
 * 场景创建页：创建场景或为已有场景添加动作，chip 行自动换行
 */
@Entry
@ComponentV2
struct SceneCreatePage {
  @Local sceneId: string = '';
  @Local sceneName: string = '';
  @Local description: string = '';
  @Local selectedIcon: string = '⚡';
  @Local selectedDeviceIndex: number = 0;
  @Local actionType: string = '开启';
  @Local actionValue: number = 100;

  private icons: string[] = ['⚡', '🏠', '🎬', '🌙', '🌅', '🔔'];
  private actionTypes: string[] = ['开启', '关闭', '调暗', '制冷', '打开'];

  aboutToAppear(): void {
    let params: Record<string, string> = router.getParams() as Record<string, string>;
    if (params && params.sceneId) {
      this.sceneId = params.sceneId;
    }
  }

  devices(): DeviceInfo[] {
    return Stores.deviceStore.allDevices();
  }

  save(): void {
    if (this.sceneId !== '') {
      let devices: DeviceInfo[] = this.devices();
      if (devices.length === 0) {
        promptAction.showToast({ message: '没有可添加的设备' });
        return;
      }
      let device: DeviceInfo = devices[this.selectedDeviceIndex];
      Stores.sceneStore.addAction(this.sceneId, device.deviceId, this.actionType, this.actionValue);
      promptAction.showToast({ message: `已添加动作：${device.deviceName}` });
    } else {
      if (this.sceneName.length === 0) {
        promptAction.showToast({ message: '请输入场景名称' });
        return;
      }
      Stores.sceneStore.addScene(this.sceneName, this.description, this.selectedIcon);
      promptAction.showToast({ message: '场景创建成功' });
    }
    router.back();
  }

  build() {
    Column() {
      NavigationBar({
        middleText: this.sceneId !== '' ? '添加场景动作' : '创建场景',
        leftClick: () => router.back()
      })

      Scroll() {
        Column() {
          if (this.sceneId === '') {
            Column() {
              Text('基本信息').fontSize(16).fontWeight(FontWeight.Medium)
                .alignSelf(ItemAlign.Start).margin({ bottom: 12 })
              TextInput({ placeholder: '场景名称', text: this.sceneName })
                .fontSize(14).height(44).backgroundColor('#F7F7F7')
                .borderRadius(10).padding({ left: 12 }).width('100%')
                .onChange((value: string) => { this.sceneName = value; })
              TextInput({ placeholder: '场景描述', text: this.description })
                .fontSize(14).height(44).backgroundColor('#F7F7F7')
                .borderRadius(10).padding({ left: 12 }).width('100%')
                .margin({ top: 10 })
                .onChange((value: string) => { this.description = value; })
              Text('选择图标').fontSize(14).fontColor('#666666')
                .alignSelf(ItemAlign.Start).margin({ top: 16, bottom: 8 })
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.icons, (icon: string) => {
                  Text(icon).fontSize(22)
                    .width(44).height(44).textAlign(TextAlign.Center)
                    .backgroundColor(this.selectedIcon === icon ? '#E8F0FE' : '#F7F7F7')
                    .borderRadius(10).margin({ right: 8, bottom: 8 })
                    .onClick(() => { this.selectedIcon = icon; })
                })
              }
              .width('100%')
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })
          }

          Column() {
            Text('选择设备').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
            ForEach(this.devices(), (device: DeviceInfo, index: number) => {
              Row() {
                Text(device.icon).fontSize(20).width(28)
                Text(device.deviceName).fontSize(14).layoutWeight(1)
                  .fontColor(index === this.selectedDeviceIndex ? '#007DFF' : '#333333')
                Text(DeviceInfo.typeName(device.deviceType)).fontSize(11).fontColor('#999999')
                if (index === this.selectedDeviceIndex) {
                  Text('✓').fontSize(16).fontColor('#007DFF').margin({ left: 8 })
                }
              }
              .width('100%').height(46)
              .onClick(() => { this.selectedDeviceIndex = index; })
            })
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })

          if (this.sceneId !== '') {
            Column() {
              Text('动作类型').fontSize(16).fontWeight(FontWeight.Medium)
                .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.actionTypes, (type: string) => {
                  Text(type).fontSize(13)
                    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                    .backgroundColor(this.actionType === type ? '#007DFF' : '#F0F0F0')
                    .fontColor(this.actionType === type ? '#FFFFFF' : '#666666')
                    .borderRadius(16)
                    .onClick(() => { this.actionType = type; })
                })
              }
              .width('100%')
              Text('目标值').fontSize(14).fontColor('#666666')
                .alignSelf(ItemAlign.Start).margin({ top: 16, bottom: 6 })
              Slider({ value: this.actionValue, min: 0, max: 100, style: SliderStyle.OutSet })
                .width('100%').selectedColor('#007DFF')
                .onChange((value: number) => { this.actionValue = Math.round(value); })
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })
          }

          Button('保存').width('100%').height(46).margin({ top: 8, bottom: 24 })
            .fontSize(16).backgroundColor('#007DFF')
            .onClick(() => this.save())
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
