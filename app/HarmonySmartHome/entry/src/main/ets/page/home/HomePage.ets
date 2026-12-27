import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import { Stores } from '../../store/Stores';
import { RoomInfo, DeviceInfo } from '../../model/Models';

/**
 * 设备首页：房间横向切换 + 设备网格 + 实时链路指标
 * 布局：严格自上而下，全部宽度 100%
 */
@ComponentV2
export struct HomePage {
  @Local selectedRoomIndex: number = 0;

  private deviceCount(): number {
    let count: number = 0;
    let rooms: RoomInfo[] = Stores.familyStore.rooms;
    for (let i: number = 0; i < rooms.length; i++) {
      count += rooms[i].devices.length;
    }
    return count;
  }

  build() {
    Column() {
      // 顶部标题区（固定，从上到下）
      Column() {
        Row() {
          Column() {
            Text(Stores.familyStore.familyName())
              .fontSize(21).fontWeight(FontWeight.Bold).fontColor('#1A1A1A')
            Text(`${Stores.familyStore.currentRooms().length} 个房间 · ${this.deviceCount()} 台设备`)
              .fontSize(12).fontColor('#999999').margin({ top: 3 })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Blank()
          Text('+ 添加')
            .fontSize(13).fontColor('#007DFF')
            .onClick(() => router.pushUrl({ url: 'page/device/AddDevicePage' }))
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 8 })

        Row() {
          Text('当前链路').fontSize(12).fontColor('#666666')
          Text(Stores.linkStore.activeLink)
            .fontSize(13).fontWeight(FontWeight.Medium).fontColor('#007DFF')
            .margin({ left: 6 })
          Text(`  时延 ${Stores.deviceStore.averageLatency()} ms`)
            .fontSize(12).fontColor('#52C41A').margin({ left: 4 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 10 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .backgroundColor('#FFFFFF')

      // 可滚动内容区
      Scroll() {
        Column() {
          // 房间横向标签
          Scroll() {
            Row({ space: 20 }) {
              ForEach(Stores.familyStore.currentRooms(), (room: RoomInfo, index: number) => {
                Text(room.roomName)
                  .fontSize(index === this.selectedRoomIndex ? 17 : 14)
                  .fontColor(index === this.selectedRoomIndex ? '#007DFF' : '#999999')
                  .fontWeight(index === this.selectedRoomIndex ? FontWeight.Medium : FontWeight.Normal)
                  .padding({ top: 10, bottom: 10, left: 2, right: 2 })
                  .onClick(() => { this.selectedRoomIndex = index; })
              })
            }
            .width('100%')
            .padding({ left: 16, right: 16 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off).align(Alignment.TopStart)
          .width('100%')

          // 设备网格
          if (Stores.familyStore.currentRooms().length > 0 &&
              this.selectedRoomIndex < Stores.familyStore.currentRooms().length) {
            Grid() {
              ForEach(Stores.familyStore.currentRooms()[this.selectedRoomIndex].devices,
                (device: DeviceInfo) => {
                  GridItem() { this.deviceItem(device) }
                }, (device: DeviceInfo): string => device.deviceId)
            }
            .columnsTemplate('1fr 1fr')
            .columnsGap(12)
            .rowsGap(12)
            .width('100%')
            .padding({ left: 16, right: 16, top: 8, bottom: 24 })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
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
  deviceItem(device: DeviceInfo) {
    Column() {
      Row() {
        Text(device.icon).fontSize(28)
        Blank()
        Circle().width(8).height(8)
          .fill(device.isOn ? '#52C41A' : '#CCCCCC')
      }
      .width('100%')

      Text(device.deviceName)
        .fontSize(15).fontWeight(FontWeight.Medium).fontColor('#1A1A1A')
        .margin({ top: 12 }).alignSelf(ItemAlign.Start)
      Text(DeviceInfo.typeName(device.deviceType))
        .fontSize(12).fontColor('#999999')
        .margin({ top: 2 }).alignSelf(ItemAlign.Start)

      Row() {
        Text(`${device.latencyMs} ms`)
          .fontSize(11).fontColor('#52C41A').layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: device.isOn })
          .width(40).height(22).selectedColor('#007DFF')
          .onChange((isOn: boolean) => {
            if (device.isOn !== isOn) {
              Stores.deviceStore.toggleDevice(device);
              promptAction.showToast({ message: '指令已下发' });
            }
          })
      }
      .width('100%')
      .margin({ top: 10 })
    }
    .width('100%')
    .padding(16)
    .alignItems(HorizontalAlign.Start)
    .backgroundColor('#FFFFFF')
    .borderRadius(12)
    .onClick(() => {
      router.pushUrl({ url: 'page/device/DeviceDetailPage', params: { deviceId: device.deviceId } });
    })
  }
}
