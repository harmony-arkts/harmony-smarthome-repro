import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { Stores } from '../../store/Stores';
import { RoomInfo, DeviceInfo } from '../../model/Models';

/**
 * 房间管理页
 */
@Entry
@ComponentV2
struct RoomManagePage {
  @Local roomName: string = '';
  @Local expandedRoomId: string = '';
  @Local renamingRoomId: string = '';
  @Local renameText: string = '';

  confirmRename(): void {
    if (this.renameText.length === 0) {
      promptAction.showToast({ message: '请输入房间名称' });
      return;
    }
    if (Stores.familyStore.updateRoom(this.renamingRoomId, this.renameText)) {
      promptAction.showToast({ message: '房间已重命名' });
    }
    this.renamingRoomId = '';
  }

  build() {
    Column() {
      NavigationBar({ middleText: '房间管理', leftClick: () => router.back() })

      Scroll() {
        Column() {
          Column() {
            Text('新增房间').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
            Row() {
              TextInput({ placeholder: '输入房间名称，如：阳台', text: this.roomName })
                .fontSize(14).height(44).backgroundColor('#F7F7F7')
                .borderRadius(10).padding({ left: 12 }).layoutWeight(1)
                .onChange((value: string) => { this.roomName = value; })
              Button('添加').width(80).height(44).margin({ left: 8 })
                .fontSize(14).backgroundColor('#007DFF')
                .onClick(() => {
                  if (this.roomName.length === 0) {
                    promptAction.showToast({ message: '请输入房间名称' });
                    return;
                  }
                  Stores.familyStore.addRoom(this.roomName);
                  this.roomName = '';
                })
            }.width('100%')
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })

          ForEach(Stores.familyStore.currentRooms(), (room: RoomInfo) => {
            Column() {
              Row() {
                Text('🚪').fontSize(24).width(34)
                Column() {
                  Text(room.roomName).fontSize(16).fontWeight(FontWeight.Medium)
                  Text(`${room.devices.length} 台设备`).fontSize(12).fontColor('#999999').margin({ top: 3 })
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                Text(this.expandedRoomId === room.roomId ? '收起' : '展开')
                  .fontSize(13).fontColor('#007DFF')
                  .onClick(() => {
                    this.expandedRoomId = this.expandedRoomId === room.roomId ? '' : room.roomId;
                  })
              }.width('100%')

              if (this.expandedRoomId === room.roomId) {
                Column() {
                  if (this.renamingRoomId === room.roomId) {
                    Row({ space: 8 }) {
                      TextInput({ placeholder: '新的房间名称', text: this.renameText })
                        .fontSize(13).height(36).layoutWeight(1).backgroundColor('#F7F7F7').borderRadius(8)
                        .onChange((value: string) => { this.renameText = value; })
                      Button('保存').height(36).fontSize(13).backgroundColor('#007DFF')
                        .onClick(() => this.confirmRename())
                      Button('取消').height(36).fontSize(13).backgroundColor('#F0F0F0').fontColor('#666666')
                        .onClick(() => { this.renamingRoomId = ''; })
                    }.width('100%').margin({ bottom: 6 })
                  } else {
                    Text('重命名房间').fontSize(13).fontColor('#007DFF')
                      .onClick(() => {
                        this.renamingRoomId = room.roomId;
                        this.renameText = room.roomName;
                      })
                  }
                  ForEach(room.devices, (device: DeviceInfo) => {
                    Row() {
                      Text(device.icon).fontSize(18).width(28)
                      Text(device.deviceName).fontSize(13).fontColor('#333333').layoutWeight(1)
                      Button('分配').fontSize(11).height(28)
                        .backgroundColor('#E8F0FE').fontColor('#007DFF')
                        .onClick(() => router.pushUrl({
                          url: 'page/device/AssignDevicePage', params: { deviceId: device.deviceId }
                        }))
                    }.width('100%').padding({ top: 6, bottom: 6 })
                  })
                  Button('删除房间').width('100%').height(34).margin({ top: 10 })
                    .fontSize(13).backgroundColor('#FFEBE9').fontColor('#FF3B30')
                    .onClick(() => {
                      Stores.familyStore.removeRoom(room.roomId);
                      promptAction.showToast({ message: '房间已删除' });
                    })
                }
                .width('100%').alignItems(HorizontalAlign.Start).margin({ top: 10 })
              }
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })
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
