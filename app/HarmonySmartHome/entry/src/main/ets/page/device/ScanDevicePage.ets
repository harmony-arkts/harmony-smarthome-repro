import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { StatusCard } from '../../common/StatusCard';
import { Stores } from '../../store/Stores';
import { ConnectType, DiscoveredDevice, DeviceInfo } from '../../model/Models';

/**
 * 扫描设备页
 */
@Entry
@ComponentV2
struct ScanDevicePage {
  @Local scanning: boolean = false;
  @Local scanDuration: number = 0;
  @Local mode: number = 0;
  @Local progress: number = 0;
  private scanTimer: number = -1;

  aboutToAppear(): void {
    let params: Record<string, string> = router.getParams() as Record<string, string>;
    if (params && params.mode) {
      this.mode = Number(params.mode);
    }
    this.startScan();
  }

  aboutToDisappear(): void {
    if (this.scanTimer !== -1) {
      clearInterval(this.scanTimer);
    }
  }

  startScan(): void {
    this.scanning = true;
    this.progress = 0;
    this.scanTimer = setInterval(() => {
      this.progress += 10;
      if (this.progress >= 100) {
        clearInterval(this.scanTimer);
        let connectType: ConnectType = this.mode === 0 ? ConnectType.WIFI :
          (this.mode === 1 ? ConnectType.BLUETOOTH : ConnectType.ETHERNET);
        this.scanDuration = Stores.deviceStore.scan(connectType);
        this.scanning = false;
        promptAction.showToast({ message: `发现 ${Stores.deviceStore.discovered.length} 台设备` });
      }
    }, 60);
  }

  build() {
    Column() {
      NavigationBar({ middleText: '扫描设备', leftClick: () => router.back() })

      Scroll() {
        Column() {
          Row() {
            StatusCard({ title: '发现时延', value: `${this.scanDuration}`, unit: 'ms', color: '#52C41A' })
            StatusCard({ title: '发现设备', value: `${Stores.deviceStore.discovered.length}`, unit: '台', color: '#007DFF' })
          }.width('100%')

          if (this.scanning) {
            Column() {
              Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
                .width('100%').color('#007DFF')
              Text(`正在扫描 ${this.progress}%`).fontSize(13).fontColor('#007DFF')
                .alignSelf(ItemAlign.Start).margin({ top: 8 })
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })
          }

          ForEach(Stores.deviceStore.discovered, (device: DiscoveredDevice) => {
            Column() {
              Row() {
                Text(DeviceInfo.iconOf(device.deviceType)).fontSize(26).width(40)
                Column() {
                  Text(device.deviceName).fontSize(15).fontWeight(FontWeight.Medium)
                  Text(`${device.connectType === ConnectType.BLUETOOTH ? '蓝牙' : 'Wi-Fi'} · ${device.mac}`)
                    .fontSize(12).fontColor('#999999').margin({ top: 3 })
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                Text(`${device.rssi}dBm`).fontSize(11).fontColor('#52C41A')
              }.width('100%')

              Row() {
                Text('信号强度').fontSize(12).fontColor('#999999')
                Blank()
                Text(`${Math.max(0, 100 + device.rssi)}%`).fontSize(12).fontColor('#666666')
              }.width('100%').margin({ top: 10 })

              Button('绑定此设备').width('100%').height(36).margin({ top: 10 })
                .fontSize(14).backgroundColor('#E8F0FE').fontColor('#007DFF')
                .onClick(() => router.pushUrl({
                  url: 'page/device/BindDevicePage',
                  params: { deviceId: device.deviceId, scanMs: this.scanDuration.toString() }
                }))
            }
            .width('100%').padding(14).alignItems(HorizontalAlign.Start)
            .margin({ top: 10 }).backgroundColor('#FFFFFF').borderRadius(12)
          })

          Button('重新扫描').width('100%').height(42).margin({ top: 16, bottom: 24 })
            .fontSize(15).backgroundColor('#007DFF')
            .onClick(() => this.startScan())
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
