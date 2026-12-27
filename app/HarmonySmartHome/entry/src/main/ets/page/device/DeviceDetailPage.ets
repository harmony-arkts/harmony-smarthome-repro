import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { StatusCard } from '../../common/StatusCard';
import { showConfirmDialog } from '../../common/ConfirmDialog';
import { Stores } from '../../store/Stores';
import { DeviceInfo, DeviceType, ConnectType } from '../../model/Models';

/**
 * 设备详情页：控制、蓝牙/Wi-Fi、时延、分享分配、重命名与删除，严格自上而下
 */
@Entry
@ComponentV2
struct DeviceDetailPage {
  @Local deviceId: string = '';
  @Local lightLevel: number = 80;
  @Local temperature: number = 26;
  @Local renaming: boolean = false;
  @Local newName: string = '';

  aboutToAppear(): void {
    let params: Record<string, string> = router.getParams() as Record<string, string>;
    if (params && params.deviceId) {
      this.deviceId = params.deviceId;
    }
    let device: DeviceInfo | null = Stores.deviceStore.findDevice(this.deviceId);
    if (device !== null) {
      this.lightLevel = device.brightness;
      this.temperature = device.temperature;
    }
  }

  device(): DeviceInfo | null {
    return Stores.deviceStore.findDevice(this.deviceId);
  }

  confirmRename(): void {
    if (this.newName.length === 0) {
      promptAction.showToast({ message: '请输入设备名称' });
      return;
    }
    Stores.deviceStore.renameDevice(this.deviceId, this.newName);
    this.renaming = false;
    promptAction.showToast({ message: '设备已重命名' });
  }

  removeDevice(): void {
    showConfirmDialog(this.getUIContext(), '删除设备后将同时移除其分享记录与场景中的相关动作，是否继续？', '删除', () => {
      if (Stores.deviceStore.removeDevice(this.deviceId)) {
        promptAction.showToast({ message: '设备已删除' });
        router.back();
      }
    });
  }

  connectName(): string {
    let device: DeviceInfo | null = this.device();
    if (device === null) {
      return '';
    }
    if (device.connectType === ConnectType.BLUETOOTH) {
      return '蓝牙 BLE';
    }
    if (device.connectType === ConnectType.ETHERNET) {
      return '以太网';
    }
    return 'Wi-Fi';
  }

  build() {
    Column() {
      NavigationBar({
        middleText: '设备详情',
        leftClick: () => router.back(),
        rightText: '分享',
        rightViewHide: false,
        rightClick: () => router.pushUrl({
          url: 'page/device/DeviceSharePage', params: { deviceId: this.deviceId }
        })
      })

      Scroll() {
        Column() {
          if (this.device() !== null) {
            // 设备信息卡
            Column() {
              Row() {
                Text(this.device()!.icon).fontSize(48).width(56)
                Column() {
                  Text(this.device()!.deviceName)
                    .fontSize(20).fontWeight(FontWeight.Bold).fontColor('#1A1A1A')
                  Text(`${this.device()!.roomName} · ${DeviceInfo.typeName(this.device()!.deviceType)}`)
                    .fontSize(13).fontColor('#999999').margin({ top: 4 })
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.device()!.isOn })
                  .selectedColor('#007DFF')
                  .onChange((isOn: boolean) => {
                    if (this.device()!.isOn !== isOn) {
                      Stores.deviceStore.toggleDevice(this.device()!);
                      promptAction.showToast({ message: '指令已下发' });
                    }
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12)

            // 状态卡
            Row() {
              StatusCard({ title: '控制时延',
                value: `${this.device()!.latencyMs}`, unit: 'ms', color: '#52C41A' })
              StatusCard({ title: '连接方式', value: this.connectName(), unit: '', color: '#007DFF' })
            }
            .width('100%').margin({ top: 12 })

            // 详细参数
            Column() {
              Row() {
                Text('信号强度').fontSize(13).fontColor('#666666')
                Blank()
                Text(`${this.device()!.signalStrength}%`).fontSize(13).fontColor('#52C41A')
              }.width('100%').padding({ top: 6, bottom: 6 })
              Row() {
                Text('固件版本').fontSize(13).fontColor('#666666')
                Blank()
                Text(this.device()!.firmwareVersion).fontSize(13).fontColor('#666666')
              }.width('100%').padding({ top: 6, bottom: 6 })
              Row() {
                Text('所属房间').fontSize(13).fontColor('#666666')
                Blank()
                Text(this.device()!.roomName).fontSize(13).fontColor('#666666')
              }.width('100%').padding({ top: 6, bottom: 6 })
              Row() {
                Text('分享状态').fontSize(13).fontColor('#666666')
                Blank()
                Text(this.device()!.shared ? '已分享' : '未分享')
                  .fontSize(13).fontColor(this.device()!.shared ? '#52C41A' : '#999999')
              }.width('100%').padding({ top: 6, bottom: 6 })
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })

            // 亮度/窗帘控制
            if (this.device()!.deviceType === DeviceType.LIGHT ||
                this.device()!.deviceType === DeviceType.CURTAIN) {
              Column() {
                Row() {
                  Text('亮度 / 开合度').fontSize(15).fontColor('#333333').layoutWeight(1)
                  Text(`${this.lightLevel}%`).fontSize(14).fontColor('#007DFF')
                }.width('100%')
                Slider({ value: this.lightLevel, min: 0, max: 100, style: SliderStyle.OutSet })
                  .width('100%').selectedColor('#007DFF')
                  .onChange((value: number, mode: SliderChangeMode) => {
                    this.lightLevel = Math.round(value);
                    if (mode === SliderChangeMode.End) {
                      Stores.deviceStore.updateBrightness(this.device()!, this.lightLevel);
                    }
                  })
              }
              .width('100%').padding(16).alignItems(HorizontalAlign.Start)
              .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })
            }

            // 空调控制
            if (this.device()!.deviceType === DeviceType.AC) {
              Column() {
                Row() {
                  Text('目标温度').fontSize(15).fontColor('#333333').layoutWeight(1)
                  Text(`${this.temperature}℃`).fontSize(14).fontColor('#007DFF')
                }.width('100%')
                Row({ space: 16 }) {
                  Button('－').width(44).height(44).fontSize(20)
                    .backgroundColor('#F0F0F0').fontColor('#333333')
                    .onClick(() => {
                      if (this.temperature > 16) {
                        this.temperature--;
                        Stores.deviceStore.updateTemperature(this.device()!, this.temperature);
                      }
                    })
                  Button('＋').width(44).height(44).fontSize(20)
                    .backgroundColor('#E8F0FE').fontColor('#007DFF')
                    .onClick(() => {
                      if (this.temperature < 30) {
                        this.temperature++;
                        Stores.deviceStore.updateTemperature(this.device()!, this.temperature);
                      }
                    })
                }.width('100%').margin({ top: 12 })
              }
              .width('100%').padding(16).alignItems(HorizontalAlign.Start)
              .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })
            }

            // 低时延指令
            Column() {
              Text('低时延指令下发').fontSize(16).fontWeight(FontWeight.Medium)
                .alignSelf(ItemAlign.Start)
              Text(`当前链路 ${Stores.linkStore.activeLink} · 平均时延 ${Stores.deviceStore.averageLatency()}ms`)
                .fontSize(12).fontColor('#999999')
                .alignSelf(ItemAlign.Start).margin({ top: 6 })
              Button('发送测试指令')
                .width('100%').height(40).margin({ top: 12 }).fontSize(14)
                .backgroundColor('#007DFF')
                .onClick(() => {
                  Stores.deviceStore.sendControl(this.device()!, '测试', 1);
                  promptAction.showToast({
                    message: `时延 ${this.device()!.latencyMs}ms · ${this.connectName()}`
                  });
                })
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })

            // 更多操作
            Column() {
              Text('更多操作').fontSize(16).fontWeight(FontWeight.Medium)
                .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
              if (this.renaming) {
                Row({ space: 8 }) {
                  TextInput({ placeholder: '新的设备名称', text: this.newName })
                    .fontSize(13).height(38).layoutWeight(1).backgroundColor('#F7F7F7').borderRadius(8)
                    .onChange((value: string) => { this.newName = value; })
                  Button('保存').height(38).fontSize(13).backgroundColor('#007DFF')
                    .onClick(() => this.confirmRename())
                  Button('取消').height(38).fontSize(13).backgroundColor('#F0F0F0').fontColor('#666666')
                    .onClick(() => { this.renaming = false; })
                }.width('100%').margin({ bottom: 10 })
              }
              Row({ space: 8 }) {
                Button('分配到房间').fontSize(13).height(38).layoutWeight(1)
                  .backgroundColor('#E8F0FE').fontColor('#007DFF')
                  .onClick(() => router.pushUrl({
                    url: 'page/device/AssignDevicePage', params: { deviceId: this.deviceId }
                  }))
                Button('分享设备').fontSize(13).height(38).layoutWeight(1)
                  .backgroundColor('#E8F0FE').fontColor('#007DFF')
                  .onClick(() => router.pushUrl({
                    url: 'page/device/DeviceSharePage', params: { deviceId: this.deviceId }
                  }))
              }.width('100%')
              Row({ space: 8 }) {
                Button('重命名').fontSize(13).height(38).layoutWeight(1)
                  .backgroundColor('#E8F0FE').fontColor('#007DFF')
                  .onClick(() => {
                    this.renaming = !this.renaming;
                    this.newName = this.device()!.deviceName;
                  })
                Button('删除设备').fontSize(13).height(38).layoutWeight(1)
                  .backgroundColor('#FFEBE9').fontColor('#FF3B30')
                  .onClick(() => this.removeDevice())
              }.width('100%').margin({ top: 10 })
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12)
            .margin({ top: 12, bottom: 24 })
          }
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
