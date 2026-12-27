import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { showConfirmDialog } from '../../common/ConfirmDialog';
import { Stores } from '../../store/Stores';
import { ShareRecord, DeviceInfo } from '../../model/Models';

/**
 * 设备分享页：分享、权限修改与取消分享
 */
@Entry
@ComponentV2
struct DeviceSharePage {
  @Local deviceId: string = '';
  @Local friendName: string = '';
  @Local friendPhone: string = '';

  aboutToAppear(): void {
    let params: Record<string, string> = router.getParams() as Record<string, string>;
    if (params && params.deviceId) {
      this.deviceId = params.deviceId;
    }
  }

  device(): DeviceInfo | null {
    return Stores.deviceStore.findDevice(this.deviceId);
  }

  togglePermission(record: ShareRecord): void {
    let next: string = record.permission === '控制' ? '仅查看' : '控制';
    Stores.deviceStore.updateSharePermission(record.shareId, next);
  }

  removeShare(record: ShareRecord): void {
    showConfirmDialog(this.getUIContext(), `取消 ${record.friendName} 对「${record.deviceName}」的分享？`, '取消分享', () => {
      Stores.deviceStore.removeShare(record.shareId);
      promptAction.showToast({ message: '已取消分享' });
    });
  }

  build() {
    Column() {
      NavigationBar({ middleText: '设备分享', leftClick: () => router.back() })

      Scroll() {
        Column() {
          if (this.device() !== null) {
            Row() {
              Text(this.device()!.icon).fontSize(28).width(40)
              Column() {
                Text(this.device()!.deviceName).fontSize(16).fontWeight(FontWeight.Medium)
                Text(this.device()!.roomName).fontSize(12).fontColor('#999999').margin({ top: 3 })
              }
              .alignItems(HorizontalAlign.Start).layoutWeight(1)
            }
            .width('100%').padding(16).alignItems(VerticalAlign.Center)
            .backgroundColor('#FFFFFF').borderRadius(12)
          }

          Column() {
            Text('分享给亲友').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 12 })
            TextInput({ placeholder: '亲友姓名', text: this.friendName })
              .fontSize(14).height(44).backgroundColor('#F7F7F7')
              .borderRadius(10).padding({ left: 12 }).width('100%')
              .onChange((value: string) => { this.friendName = value; })
            TextInput({ placeholder: '手机号', text: this.friendPhone })
              .fontSize(14).height(44).backgroundColor('#F7F7F7')
              .borderRadius(10).padding({ left: 12 }).width('100%')
              .margin({ top: 10 }).type(InputType.PhoneNumber)
              .onChange((value: string) => { this.friendPhone = value; })
            Button('确认分享').width('100%').height(42).margin({ top: 14 })
              .fontSize(15).backgroundColor('#007DFF')
              .onClick(() => {
                if (this.friendName.length === 0 || this.friendPhone.length !== 11) {
                  promptAction.showToast({ message: '请填写正确的姓名和手机号' });
                  return;
                }
                let device: DeviceInfo | null = this.device();
                if (device !== null) {
                  Stores.deviceStore.shareDevice(device, this.friendName, this.friendPhone);
                  this.friendName = '';
                  this.friendPhone = '';
                  promptAction.showToast({ message: '分享成功' });
                }
              })
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })

          Column() {
            Text(`分享记录（${Stores.deviceStore.shares.length}）`)
              .fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
            ForEach(Stores.deviceStore.shares, (record: ShareRecord) => {
              Row() {
                Column() {
                  Text(`${record.deviceName} → ${record.friendName}`).fontSize(14).fontColor('#333333')
                  Text(`${record.friendPhone} · ${record.time}`)
                    .fontSize(11).fontColor('#999999').margin({ top: 3 })
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                Text(record.permission).fontSize(11).fontColor('#007DFF')
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .backgroundColor('#E8F0FE').borderRadius(10)
                  .onClick(() => this.togglePermission(record))
                Text('取消').fontSize(11).fontColor('#FF3B30').margin({ left: 10 })
                  .onClick(() => this.removeShare(record))
              }.width('100%').padding({ top: 10, bottom: 10 })
              .border({ width: { bottom: 1 }, color: '#F0F0F0' })
            }, (record: ShareRecord) => record.shareId)
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12)
          .margin({ top: 12, bottom: 24 })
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
