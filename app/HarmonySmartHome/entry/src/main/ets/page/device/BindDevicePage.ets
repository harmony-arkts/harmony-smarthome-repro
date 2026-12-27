import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { StatusCard } from '../../common/StatusCard';
import { Stores } from '../../store/Stores';
import { DEVICE_DISCOVERY } from '../../util/DeviceDiscovery';
import { DiscoveredDevice, RoomInfo, ConnectType, DeviceInfo } from '../../model/Models';

/**
 * 绑定设备页
 */
@Entry
@ComponentV2
struct BindDevicePage {
  @Local deviceId: string = '';
  @Local scanMs: number = 0;
  @Local bindMs: number = 0;
  @Local selectedRoomIndex: number = 0;
  @Local binding: boolean = false;
  @Local bound: boolean = false;
  @Local ssid: string = 'HomeNetwork_5G';
  @Local password: string = '';

  aboutToAppear(): void {
    let params: Record<string, string> = router.getParams() as Record<string, string>;
    if (params) {
      this.deviceId = params.deviceId !== undefined ? params.deviceId : '';
      this.scanMs = params.scanMs !== undefined ? Number(params.scanMs) : 0;
    }
  }

  foundDevice(): DiscoveredDevice | null {
    for (let i: number = 0; i < Stores.deviceStore.discovered.length; i++) {
      if (Stores.deviceStore.discovered[i].deviceId === this.deviceId) {
        return Stores.deviceStore.discovered[i];
      }
    }
    return null;
  }

  startBind(): void {
    let device: DiscoveredDevice | null = this.foundDevice();
    if (device === null) {
      promptAction.showToast({ message: '设备不存在' });
      return;
    }
    if (device.connectType === ConnectType.WIFI && this.password.length === 0) {
      promptAction.showToast({ message: '请输入 Wi-Fi 密码' });
      return;
    }
    this.binding = true;
    let target: DiscoveredDevice = device as DiscoveredDevice;
    setTimeout(() => {
      this.bindMs = DEVICE_DISCOVERY.bind(target);
      let rooms: RoomInfo[] = Stores.familyStore.currentRooms();
      let roomId: string = rooms.length > 0 ? rooms[this.selectedRoomIndex].roomId : 'r1';
      Stores.deviceStore.bind(target, roomId, this.scanMs, this.bindMs);
      this.binding = false;
      this.bound = true;
      promptAction.showToast({ message: `绑定成功，总耗时 ${this.scanMs + this.bindMs}ms` });
    }, 500);
  }

  build() {
    Column() {
      NavigationBar({ middleText: '绑定设备', leftClick: () => router.back() })

      Scroll() {
        Column() {
          if (this.foundDevice() !== null) {
            Row() {
              Text(DeviceInfo.iconOf(this.foundDevice()!.deviceType)).fontSize(32).width(48)
              Column() {
                Text(this.foundDevice()!.deviceName).fontSize(17).fontWeight(FontWeight.Medium)
                Text(this.foundDevice()!.mac).fontSize(12).fontColor('#999999').margin({ top: 4 })
              }
              .alignItems(HorizontalAlign.Start).layoutWeight(1)
            }
            .width('100%').padding(16).alignItems(VerticalAlign.Center)
            .backgroundColor('#FFFFFF').borderRadius(12)
          }

          Row() {
            StatusCard({ title: '扫描耗时', value: `${this.scanMs}`, unit: 'ms', color: '#007DFF' })
            StatusCard({ title: '绑定耗时', value: `${this.bindMs}`, unit: 'ms', color: '#FAAD14' })
          }.width('100%').margin({ top: 12 })

          if (this.foundDevice() !== null && this.foundDevice()!.connectType === ConnectType.WIFI) {
            Column() {
              Text('Wi-Fi 配网').fontSize(16).fontWeight(FontWeight.Medium)
                .alignSelf(ItemAlign.Start).margin({ bottom: 12 })
              TextInput({ placeholder: 'Wi-Fi 名称', text: this.ssid })
                .fontSize(14).height(44).backgroundColor('#F7F7F7')
                .borderRadius(10).padding({ left: 12 }).width('100%')
                .onChange((value: string) => { this.ssid = value; })
              TextInput({ placeholder: 'Wi-Fi 密码', text: this.password })
                .fontSize(14).height(44).backgroundColor('#F7F7F7')
                .borderRadius(10).padding({ left: 12 }).width('100%')
                .margin({ top: 10 }).type(InputType.Password)
                .onChange((value: string) => { this.password = value; })
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })
          }

          Column() {
            Text('分配到房间').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
            ForEach(Stores.familyStore.currentRooms(), (room: RoomInfo, index: number) => {
              Row() {
                Text('🚪').fontSize(18).width(28)
                Text(room.roomName).fontSize(14).layoutWeight(1)
                  .fontColor(index === this.selectedRoomIndex ? '#007DFF' : '#333333')
                if (index === this.selectedRoomIndex) {
                  Text('✓').fontSize(16).fontColor('#007DFF')
                }
              }
              .width('100%').height(44)
              .onClick(() => { this.selectedRoomIndex = index; })
            })
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })

          if (this.bound) {
            Column() {
              Text('✓ 绑定成功').fontSize(18).fontWeight(FontWeight.Bold).fontColor('#52C41A')
                .alignSelf(ItemAlign.Start)
              Text(`扫描 ${this.scanMs}ms + 绑定 ${this.bindMs}ms = 总计 ${this.scanMs + this.bindMs}ms`)
                .fontSize(13).fontColor('#666666').alignSelf(ItemAlign.Start).margin({ top: 8 })
              Button('返回设备列表').width('100%').height(42).margin({ top: 16 })
                .fontSize(15).backgroundColor('#007DFF')
                .onClick(() => router.back())
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })
          } else {
            Button(this.binding ? '绑定中...' : '确认绑定')
              .width('100%').height(46).margin({ top: 20, bottom: 24 })
              .fontSize(16).backgroundColor('#007DFF')
              .enabled(!this.binding)
              .onClick(() => this.startBind())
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
