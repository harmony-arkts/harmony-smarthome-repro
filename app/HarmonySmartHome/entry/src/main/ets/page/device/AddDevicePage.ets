import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { Stores } from '../../store/Stores';
import { DeviceInfo, DeviceType, ConnectType, RoomInfo } from '../../model/Models';

/**
 * 添加设备入口页：扫描添加 / 手动录入
 */
@Entry
@ComponentV2
struct AddDevicePage {
  @Local selectedMode: number = 0;
  @Local showManual: boolean = false;
  @Local manualName: string = '';
  @Local manualType: DeviceType = DeviceType.LIGHT;
  @Local manualConnect: ConnectType = ConnectType.WIFI;
  @Local manualRoomIndex: number = 0;
  private types: DeviceType[] = [DeviceType.LIGHT, DeviceType.CURTAIN, DeviceType.AC, DeviceType.CAMERA,
    DeviceType.SENSOR, DeviceType.SOCKET, DeviceType.FAN, DeviceType.LOCK];

  saveManual(): void {
    if (this.manualName.length === 0) {
      promptAction.showToast({ message: '请输入设备名称' });
      return;
    }
    let rooms: RoomInfo[] = Stores.familyStore.currentRooms();
    if (rooms.length === 0) {
      promptAction.showToast({ message: '当前家庭没有房间，请先创建房间' });
      return;
    }
    let room: RoomInfo = rooms[Math.min(this.manualRoomIndex, rooms.length - 1)];
    let device: DeviceInfo | null = Stores.deviceStore.addDevice(this.manualName, this.manualType,
      this.manualConnect, room.roomId);
    if (device === null) {
      promptAction.showToast({ message: '添加失败' });
      return;
    }
    promptAction.showToast({ message: `已添加 ${device.deviceName} 至 ${room.roomName}` });
    router.back();
  }

  build() {
    Column() {
      NavigationBar({ middleText: '添加设备', leftClick: () => router.back() })

      Scroll() {
        Column() {
          Text('选择添加方式').fontSize(18).fontWeight(FontWeight.Bold)
            .alignSelf(ItemAlign.Start).margin({ top: 8, bottom: 12 })

          this.modeCard(0, '📶', 'Wi-Fi 配网添加', '适用于插座、摄像头、空调伴侣等 Wi-Fi 设备', '发现时延约 455ms')
          this.modeCard(1, '🔵', '蓝牙添加', '适用于传感器、窗帘电机等低功耗蓝牙设备', '发现时延约 320ms')
          this.modeCard(2, '🔍', '自动发现', '同时扫描 Wi-Fi 与蓝牙链路，自动择优', '基于分布式软总线')

          Column() {
            Text('添加流程说明').fontSize(15).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 8 })
            Text('1. 选择添加方式并扫描附近设备').fontSize(13).fontColor('#666666')
              .alignSelf(ItemAlign.Start).margin({ bottom: 4 })
            Text('2. 选择目标设备并完成配网/绑定').fontSize(13).fontColor('#666666')
              .alignSelf(ItemAlign.Start).margin({ bottom: 4 })
            Text('3. 将设备分配至家庭与房间').fontSize(13).fontColor('#666666')
              .alignSelf(ItemAlign.Start).margin({ bottom: 4 })
            Text('4. 系统统计扫描与绑定耗时，写入日志').fontSize(13).fontColor('#666666')
              .alignSelf(ItemAlign.Start)
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 16 })

          Button('开始扫描')
            .width('100%').height(46).margin({ top: 20 })
            .fontSize(16).backgroundColor('#007DFF')
            .onClick(() => router.pushUrl({
              url: 'page/device/ScanDevicePage', params: { mode: this.selectedMode.toString() }
            }))

          // 手动录入
          Column() {
            Row() {
              Text('手动录入').fontSize(15).fontWeight(FontWeight.Medium).layoutWeight(1)
              Text(this.showManual ? '收起' : '展开').fontSize(12).fontColor('#007DFF')
            }.width('100%')
            .onClick(() => { this.showManual = !this.showManual; })

            if (this.showManual) {
              TextInput({ placeholder: '设备名称，如：走廊灯', text: this.manualName })
                .fontSize(14).height(40).backgroundColor('#F7F7F7').borderRadius(8)
                .padding({ left: 12 }).width('100%').margin({ top: 12 })
                .onChange((value: string) => { this.manualName = value; })
              Text('设备类型').fontSize(12).fontColor('#999999')
                .alignSelf(ItemAlign.Start).margin({ top: 12, bottom: 6 })
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.types, (type: DeviceType) => {
                  Text(DeviceInfo.typeName(type)).fontSize(12)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .backgroundColor(this.manualType === type ? '#007DFF' : '#F0F0F0')
                    .fontColor(this.manualType === type ? '#FFFFFF' : '#666666')
                    .borderRadius(14).margin({ right: 8, bottom: 8 })
                    .onClick(() => { this.manualType = type; })
                }, (type: DeviceType) => `${type}`)
              }.width('100%')
              Text('连接方式').fontSize(12).fontColor('#999999')
                .alignSelf(ItemAlign.Start).margin({ top: 4, bottom: 6 })
              Row({ space: 8 }) {
                this.connectChip('Wi-Fi', ConnectType.WIFI)
                this.connectChip('蓝牙', ConnectType.BLUETOOTH)
              }
              Text('所属房间').fontSize(12).fontColor('#999999')
                .alignSelf(ItemAlign.Start).margin({ top: 12, bottom: 6 })
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(Stores.familyStore.currentRooms(), (room: RoomInfo, index: number) => {
                  Text(room.roomName).fontSize(12)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .backgroundColor(this.manualRoomIndex === index ? '#007DFF' : '#F0F0F0')
                    .fontColor(this.manualRoomIndex === index ? '#FFFFFF' : '#666666')
                    .borderRadius(14).margin({ right: 8, bottom: 8 })
                    .onClick(() => { this.manualRoomIndex = index; })
                }, (room: RoomInfo) => room.roomId)
              }.width('100%')
              Button('保存设备').width('100%').height(40).margin({ top: 8 })
                .fontSize(14).backgroundColor('#007DFF')
                .onClick(() => this.saveManual())
            }
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12, bottom: 24 })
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

  @Builder
  connectChip(label: string, type: ConnectType) {
    Text(label).fontSize(12)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .backgroundColor(this.manualConnect === type ? '#007DFF' : '#F0F0F0')
      .fontColor(this.manualConnect === type ? '#FFFFFF' : '#666666')
      .borderRadius(14).margin({ right: 8 })
      .onClick(() => { this.manualConnect = type; })
  }

  @Builder
  modeCard(index: number, icon: string, title: string, desc: string, hint: string) {
    Column() {
      Row() {
        Text(icon).fontSize(28).width(40)
        Column() {
          Text(title).fontSize(16).fontWeight(FontWeight.Medium).fontColor('#1A1A1A')
          Text(desc).fontSize(12).fontColor('#999999').margin({ top: 4 })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (this.selectedMode === index) {
          Text('✓').fontSize(18).fontColor('#007DFF').width(24)
        }
      }
      .width('100%')
      Text(hint).fontSize(11).fontColor('#007DFF')
        .alignSelf(ItemAlign.Start).margin({ top: 10 })
    }
    .width('100%').padding(16).alignItems(HorizontalAlign.Start)
    .margin({ bottom: 12 })
    .backgroundColor(this.selectedMode === index ? '#F0F7FF' : '#FFFFFF')
    .borderRadius(12)
    .border({ width: this.selectedMode === index ? 2 : 0, color: '#007DFF' })
    .onClick(() => { this.selectedMode = index; })
  }
}
