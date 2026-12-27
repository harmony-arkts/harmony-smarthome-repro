import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { showConfirmDialog } from '../../common/ConfirmDialog';
import { Stores } from '../../store/Stores';
import { FamilyInfo } from '../../model/Models';

/**
 * 家庭管理页：家庭的增删改查
 */
@Entry
@ComponentV2
struct FamilyManagePage {
  @Local showCreate: boolean = false;
  @Local editingId: string = '';
  @Local familyName: string = '';
  @Local address: string = '';

  openCreate(): void {
    this.editingId = '';
    this.familyName = '';
    this.address = '';
    this.showCreate = true;
  }

  openEdit(family: FamilyInfo): void {
    this.editingId = family.familyId;
    this.familyName = family.familyName;
    this.address = family.address;
    this.showCreate = true;
  }

  save(): void {
    if (this.familyName.length === 0) {
      promptAction.showToast({ message: '请输入家庭名称' });
      return;
    }
    if (this.editingId === '') {
      Stores.familyStore.addFamily(this.familyName, this.address);
      promptAction.showToast({ message: '家庭创建成功' });
    } else {
      Stores.familyStore.updateFamily(this.editingId, this.familyName, this.address);
      promptAction.showToast({ message: '家庭信息已更新' });
    }
    this.showCreate = false;
  }

  removeFamily(family: FamilyInfo): void {
    showConfirmDialog(this.getUIContext(), `删除家庭「${family.familyName}」将同时删除其全部房间与设备，是否继续？`, '删除', () => {
      let message: string = Stores.familyStore.removeFamily(family.familyId);
      promptAction.showToast({ message: message === '' ? '家庭已删除' : message });
    });
  }

  build() {
    Column() {
      NavigationBar({
        middleText: '家庭管理', leftClick: () => router.back(),
        rightText: '新建', rightViewHide: false,
        rightClick: () => this.openCreate()
      })

      Scroll() {
        Column() {
          if (this.showCreate) {
            Column() {
              Text(this.editingId === '' ? '创建新家庭' : '编辑家庭').fontSize(16).fontWeight(FontWeight.Medium)
                .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
              TextInput({ placeholder: '家庭名称，如：新家', text: this.familyName })
                .fontSize(14).height(44).backgroundColor('#F7F7F7')
                .borderRadius(10).padding({ left: 12 }).width('100%')
                .onChange((value: string) => { this.familyName = value; })
              TextInput({ placeholder: '家庭地址', text: this.address })
                .fontSize(14).height(44).backgroundColor('#F7F7F7')
                .borderRadius(10).padding({ left: 12 }).width('100%')
                .margin({ top: 10 })
                .onChange((value: string) => { this.address = value; })
              Row({ space: 8 }) {
                Button('取消').layoutWeight(1).height(40).fontSize(14)
                  .backgroundColor('#F0F0F0').fontColor('#666666')
                  .onClick(() => { this.showCreate = false; })
                Button('保存').layoutWeight(1).height(40).margin({ top: 12 }).fontSize(14)
                  .backgroundColor('#007DFF')
                  .onClick(() => this.save())
              }.width('100%').margin({ top: 12 })
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })
          }

          ForEach(Stores.familyStore.families, (family: FamilyInfo) => {
            Column() {
              Row() {
                Text('🏠').fontSize(26).width(36)
                Column() {
                  Text(family.familyName).fontSize(16).fontWeight(FontWeight.Medium)
                    .fontColor(family.isCurrent ? '#007DFF' : '#1A1A1A')
                  Text(family.address).fontSize(12).fontColor('#999999').margin({ top: 4 })
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                if (family.isCurrent) {
                  Text('当前').fontSize(11).fontColor('#FFFFFF').backgroundColor('#007DFF')
                    .borderRadius(10).padding({ left: 8, right: 8, top: 2, bottom: 2 })
                }
              }.width('100%')

              Row() {
                Text(`${family.memberCount} 位成员 · ${family.deviceCount} 台设备`)
                  .fontSize(12).fontColor('#666666').layoutWeight(1)
                Text('编辑').fontSize(12).fontColor('#007DFF').margin({ right: 14 })
                  .onClick(() => this.openEdit(family))
                if (!family.isCurrent) {
                  Text('切换').fontSize(12).fontColor('#007DFF').margin({ right: 14 })
                    .onClick(() => {
                      Stores.familyStore.switchFamily(family.familyId);
                      promptAction.showToast({ message: `已切换到 ${family.familyName}` });
                    })
                  Text('删除').fontSize(12).fontColor('#FF3B30')
                    .onClick(() => this.removeFamily(family))
                }
              }.width('100%').margin({ top: 10 })
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })
          }, (family: FamilyInfo) => family.familyId)

          Column() {
            Text('房间管理').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
            Button('管理当前家庭房间').width('100%').height(42).fontSize(14)
              .backgroundColor('#E8F0FE').fontColor('#007DFF')
              .onClick(() => router.pushUrl({ url: 'page/family/RoomManagePage' }))
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 24 })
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
