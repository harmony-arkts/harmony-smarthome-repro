import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { showConfirmDialog } from '../../common/ConfirmDialog';
import { Stores } from '../../store/Stores';
import { LinkageRule } from '../../model/Models';

/**
 * 设备联动页：联动规则的增删改，chip 行自动换行
 */
@Entry
@ComponentV2
struct LinkagePage {
  @Local showCreate: boolean = false;
  @Local editingRuleId: string = '';
  @Local ruleName: string = '';
  @Local trigger: string = '照度传感器';
  @Local condition: string = '低于 30 lux';
  @Local target: string = '客厅主灯';
  @Local action: string = '开启';

  private triggers: string[] = ['照度传感器', '温湿度传感器', '智能门锁', '人体感应器'];
  private actions: string[] = ['开启', '关闭', '制冷 24℃', '调暗至 30%'];

  openCreate(): void {
    this.editingRuleId = '';
    this.ruleName = '';
    this.trigger = this.triggers[0];
    this.condition = '低于 30 lux';
    this.target = '客厅主灯';
    this.action = '开启';
    this.showCreate = true;
  }

  openEdit(rule: LinkageRule): void {
    this.editingRuleId = rule.ruleId;
    this.ruleName = rule.ruleName;
    this.trigger = rule.triggerDevice;
    this.condition = rule.triggerCondition;
    this.target = rule.targetDevice;
    this.action = rule.targetAction;
    this.showCreate = true;
  }

  save(): void {
    if (this.ruleName.length === 0) {
      promptAction.showToast({ message: '请输入规则名称' });
      return;
    }
    if (this.editingRuleId === '') {
      Stores.sceneStore.addRule(this.ruleName, this.trigger, this.condition, this.target, this.action);
      promptAction.showToast({ message: '规则已创建' });
    } else {
      Stores.sceneStore.updateRule(this.editingRuleId, this.ruleName, this.trigger, this.condition,
        this.target, this.action);
      promptAction.showToast({ message: '规则已更新' });
    }
    this.showCreate = false;
  }

  removeRule(rule: LinkageRule): void {
    showConfirmDialog(this.getUIContext(), `删除联动规则「${rule.ruleName}」？`, '删除', () => {
      Stores.sceneStore.removeRule(rule.ruleId);
    });
  }

  build() {
    Column() {
      NavigationBar({
        middleText: '设备联动', leftClick: () => router.back(),
        rightText: '新建', rightViewHide: false,
        rightClick: () => {
          if (this.showCreate && this.editingRuleId === '') {
            this.showCreate = false;
          } else {
            this.openCreate();
          }
        }
      })

      Scroll() {
        Column() {
          if (this.showCreate) {
            Column() {
              Text(this.editingRuleId === '' ? '创建联动规则' : '编辑联动规则').fontSize(16).fontWeight(FontWeight.Medium)
                .alignSelf(ItemAlign.Start).margin({ bottom: 12 })
              TextInput({ placeholder: '规则名称', text: this.ruleName })
                .fontSize(14).height(44).backgroundColor('#F7F7F7')
                .borderRadius(10).padding({ left: 12 }).width('100%')
                .onChange((value: string) => { this.ruleName = value; })

              Text('触发设备').fontSize(13).fontColor('#666666')
                .alignSelf(ItemAlign.Start).margin({ top: 14, bottom: 6 })
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.triggers, (t: string) => {
                  Text(t).fontSize(12).padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .backgroundColor(this.trigger === t ? '#007DFF' : '#F0F0F0')
                    .fontColor(this.trigger === t ? '#FFFFFF' : '#666666')
                    .borderRadius(14).margin({ right: 8, bottom: 8 }).onClick(() => { this.trigger = t; })
                }, (t: string) => t)
              }.width('100%')

              TextInput({ placeholder: '触发条件，如：低于 30 lux', text: this.condition })
                .fontSize(14).height(44).backgroundColor('#F7F7F7')
                .borderRadius(10).padding({ left: 12 }).width('100%')
                .margin({ top: 14 })
                .onChange((value: string) => { this.condition = value; })
              TextInput({ placeholder: '目标设备', text: this.target })
                .fontSize(14).height(44).backgroundColor('#F7F7F7')
                .borderRadius(10).padding({ left: 12 }).width('100%')
                .margin({ top: 10 })
                .onChange((value: string) => { this.target = value; })

              Text('执行动作').fontSize(13).fontColor('#666666')
                .alignSelf(ItemAlign.Start).margin({ top: 14, bottom: 6 })
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.actions, (a: string) => {
                  Text(a).fontSize(12).padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .backgroundColor(this.action === a ? '#007DFF' : '#F0F0F0')
                    .fontColor(this.action === a ? '#FFFFFF' : '#666666')
                    .borderRadius(14).margin({ right: 8, bottom: 8 }).onClick(() => { this.action = a; })
                }, (a: string) => a)
              }.width('100%')

              Row({ space: 8 }) {
                Button('取消').layoutWeight(1).height(42).fontSize(14)
                  .backgroundColor('#F0F0F0').fontColor('#666666')
                  .onClick(() => { this.showCreate = false; })
                Button('保存规则').layoutWeight(1).height(42).margin({ top: 16 }).fontSize(14)
                  .backgroundColor('#007DFF')
                  .onClick(() => this.save())
              }.width('100%')
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })
          }

          ForEach(Stores.sceneStore.rules, (rule: LinkageRule) => {
            Column() {
              Row() {
                Text('🔗').fontSize(22).width(32)
                Column() {
                  Text(rule.ruleName).fontSize(15).fontWeight(FontWeight.Medium)
                  Text(`${rule.triggerDevice} ${rule.triggerCondition}`)
                    .fontSize(12).fontColor('#999999').margin({ top: 4 })
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                Text('编辑').fontSize(12).fontColor('#007DFF').margin({ right: 12 })
                  .onClick(() => this.openEdit(rule))
                Text('删除').fontSize(12).fontColor('#FF3B30').margin({ right: 12 })
                  .onClick(() => this.removeRule(rule))
                Toggle({ type: ToggleType.Switch, isOn: rule.enabled })
                  .selectedColor('#007DFF')
                  .onChange(() => Stores.sceneStore.toggleRule(rule.ruleId))
              }.width('100%')
              Text(`→ ${rule.targetDevice} ${rule.targetAction}`)
                .fontSize(13).fontColor('#007DFF')
                .alignSelf(ItemAlign.Start).margin({ top: 10 })
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12).margin({ bottom: 12 })
          }, (rule: LinkageRule) => rule.ruleId)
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
