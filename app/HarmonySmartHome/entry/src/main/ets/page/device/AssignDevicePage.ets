import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { Stores } from '../../store/Stores';
import { RoomInfo, DeviceInfo } from '../../model/Models';

/**
 * 设备分配页
 */
@Entry
@ComponentV2
struct AssignDevicePage {
  @Local deviceId: string = '';
  @Local selectedRoomIndex: number = 0;

  aboutToAppear(): void {
    let params: Record<string, string> = router.getParams() as Record<string, string>;
    if (params && params.deviceId) {
      this.deviceId = params.deviceId;
    }
  }

  device(): DeviceInfo | null {
    return Stores.deviceStore.findDevice(this.deviceId);
  }

  build() {
    Column() {
      NavigationBar({ middleText: '分配设备', leftClick: () => router.back() })

      Scroll() {
        Column() {
          if (this.device() !== null) {
            Column() {
              Text(this.device()!.icon).fontSize(32)
              Text(this.device()!.deviceName)
                .fontSize(17).fontWeight(FontWeight.Medium).margin({ top: 8 })
              Text(`当前房间：${this.device()!.roomName}`)
                .fontSize(13).fontColor('#999999').margin({ top: 4 })
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12)
          }

          Text('选择目标房间').fontSize(16).fontWeight(FontWeight.Medium)
            .alignSelf(ItemAlign.Start).margin({ top: 16, bottom: 10 })

          ForEach(Stores.familyStore.currentRooms(), (room: RoomInfo, index: number) => {
            Row() {
              Text('🚪').fontSize(20).width(28)
              Text(room.roomName).fontSize(15).layoutWeight(1)
                .fontColor(index === this.selectedRoomIndex ? '#007DFF' : '#333333')
              Text(`${room.devices.length} 台`).fontSize(12).fontColor('#999999')
              if (index === this.selectedRoomIndex) {
                Text('✓').fontSize(16).fontColor('#007DFF').margin({ left: 10 })
              }
            }
            .width('100%').height(52).padding({ left: 16, right: 16 })
            .backgroundColor(index === this.selectedRoomIndex ? '#F0F7FF' : '#FFFFFF')
            .borderRadius(10).margin({ bottom: 8 })
            .onClick(() => { this.selectedRoomIndex = index; })
          })

          Button('确认分配').width('100%').height(46).margin({ top: 16, bottom: 24 })
            .fontSize(16).backgroundColor('#007DFF')
            .onClick(() => {
              let rooms: RoomInfo[] = Stores.familyStore.currentRooms();
              if (rooms.length > 0) {
                Stores.deviceStore.assignDevice(this.deviceId, rooms[this.selectedRoomIndex].roomId);
                promptAction.showToast({ message: `已分配至 ${rooms[this.selectedRoomIndex].roomName}` });
                router.back();
              }
            })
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
