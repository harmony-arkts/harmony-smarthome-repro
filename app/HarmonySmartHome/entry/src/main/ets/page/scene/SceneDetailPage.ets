import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { StatusCard } from '../../common/StatusCard';
import { showConfirmDialog } from '../../common/ConfirmDialog';
import { Stores } from '../../store/Stores';
import { SceneInfo, SceneAction } from '../../model/Models';

/**
 * 场景详情页：执行、编辑、删除场景与动作
 */
@Entry
@ComponentV2
struct SceneDetailPage {
  @Local sceneId: string = '';
  @Local batchLatency: number = 0;
  @Local editing: boolean = false;
  @Local editName: string = '';
  @Local editDesc: string = '';

  aboutToAppear(): void {
    let params: Record<string, string> = router.getParams() as Record<string, string>;
    if (params && params.sceneId) {
      this.sceneId = params.sceneId;
    }
  }

  scene(): SceneInfo | null {
    return Stores.sceneStore.findScene(this.sceneId);
  }

  execute(): void {
    let scene: SceneInfo | null = this.scene();
    if (scene === null) {
      return;
    }
    Stores.sceneStore.toggleScene(scene);
    this.batchLatency = Math.round((4.5 + scene.actions.length * 0.8) * 10) / 10;
    Stores.logStore.add('success',
      `${scene.sceneName} 批量下发 ${scene.actions.length} 条指令，总时延 ${this.batchLatency}ms`, '场景');
    promptAction.showToast({ message: `场景已执行，总时延 ${this.batchLatency}ms` });
  }

  saveEdit(): void {
    if (this.editName.length === 0) {
      promptAction.showToast({ message: '请输入场景名称' });
      return;
    }
    let scene: SceneInfo | null = this.scene();
    if (scene !== null) {
      Stores.sceneStore.updateScene(scene.sceneId, this.editName, this.editDesc, scene.icon);
      promptAction.showToast({ message: '场景已更新' });
    }
    this.editing = false;
  }

  removeScene(): void {
    let scene: SceneInfo | null = this.scene();
    if (scene === null) {
      return;
    }
    showConfirmDialog(this.getUIContext(), `删除场景「${scene.sceneName}」及其 ${scene.actions.length} 个动作？`, '删除', () => {
      Stores.sceneStore.removeScene(this.sceneId);
      promptAction.showToast({ message: '场景已删除' });
      router.back();
    });
  }

  removeAction(action: SceneAction): void {
    showConfirmDialog(this.getUIContext(), `移除动作「${action.deviceName} · ${action.actionType}」？`, '移除', () => {
      Stores.sceneStore.removeAction(this.sceneId, action.actionId);
    });
  }

  build() {
    Column() {
      NavigationBar({ middleText: '场景详情', leftClick: () => router.back() })

      Scroll() {
        Column() {
          if (this.scene() !== null) {
            Column() {
              Row() {
                Text(this.scene()!.icon).fontSize(38).width(50)
                Column() {
                  Text(this.scene()!.sceneName).fontSize(20).fontWeight(FontWeight.Bold)
                  Text(this.scene()!.description).fontSize(13).fontColor('#999999').margin({ top: 4 })
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                if (!this.editing) {
                  Text('编辑').fontSize(12).fontColor('#007DFF').margin({ right: 12 })
                    .onClick(() => {
                      this.editName = this.scene()!.sceneName;
                      this.editDesc = this.scene()!.description;
                      this.editing = true;
                    })
                  Text('删除').fontSize(12).fontColor('#FF3B30')
                    .onClick(() => this.removeScene())
                }
              }.width('100%')
              Row() {
                Text(`触发方式：${this.scene()!.trigger}`).fontSize(12).fontColor('#666666')
                Blank()
                Text(`创建于 ${this.scene()!.createdAt}`).fontSize(11).fontColor('#999999')
              }.width('100%').margin({ top: 14 })

              if (this.editing) {
                TextInput({ placeholder: '场景名称', text: this.editName })
                  .fontSize(14).height(40).backgroundColor('#F7F7F7').borderRadius(8)
                  .padding({ left: 12 }).width('100%').margin({ top: 12 })
                  .onChange((value: string) => { this.editName = value; })
                TextInput({ placeholder: '场景描述', text: this.editDesc })
                  .fontSize(14).height(40).backgroundColor('#F7F7F7').borderRadius(8)
                  .padding({ left: 12 }).width('100%').margin({ top: 8 })
                  .onChange((value: string) => { this.editDesc = value; })
                Row({ space: 8 }) {
                  Button('取消').layoutWeight(1).height(38).fontSize(13)
                    .backgroundColor('#F0F0F0').fontColor('#666666')
                    .onClick(() => { this.editing = false; })
                  Button('保存').layoutWeight(1).height(38).fontSize(13).backgroundColor('#007DFF')
                    .onClick(() => this.saveEdit())
                }.width('100%').margin({ top: 10 })
              }
            }
            .width('100%').padding(16).alignItems(HorizontalAlign.Start)
            .backgroundColor('#FFFFFF').borderRadius(12)
          }

          Row() {
            StatusCard({ title: '动作数量',
              value: `${this.scene() !== null ? this.scene()!.actions.length : 0}`,
              unit: '条', color: '#007DFF' })
            StatusCard({ title: '批量时延', value: `${this.batchLatency}`, unit: 'ms', color: '#52C41A' })
          }.width('100%').margin({ top: 12 })

          Column() {
            Text('动作列表').fontSize(16).fontWeight(FontWeight.Medium)
              .alignSelf(ItemAlign.Start).margin({ bottom: 10 })
            if (this.scene() !== null && this.scene()!.actions.length === 0) {
              Text('暂无动作，请点击下方"为场景添加动作"').fontSize(13).fontColor('#999999')
                .alignSelf(ItemAlign.Start).padding(20)
            }
            ForEach(this.scene() !== null ? this.scene()!.actions : [], (action: SceneAction) => {
              Row() {
                Text('⚡').fontSize(18).width(28)
                Column() {
                  Text(`${action.deviceName} · ${action.actionType}`).fontSize(14).fontColor('#333333')
                  Text(`目标值 ${action.value} · 延迟 ${action.delayMs}ms`)
                    .fontSize(11).fontColor('#999999').margin({ top: 3 })
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                Text('移除').fontSize(12).fontColor('#FF3B30')
                  .onClick(() => this.removeAction(action))
              }.width('100%').padding({ top: 10, bottom: 10 })
              .border({ width: { bottom: 1 }, color: '#F0F0F0' })
            }, (action: SceneAction) => action.actionId)
          }
          .width('100%').padding(16).alignItems(HorizontalAlign.Start)
          .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })

          Button('立即执行场景').width('100%').height(46).margin({ top: 16 })
            .fontSize(16).backgroundColor('#007DFF')
            .onClick(() => this.execute())
          Button('为场景添加动作').width('100%').height(42).margin({ top: 10, bottom: 24 })
            .fontSize(15).backgroundColor('#E8F0FE').fontColor('#007DFF')
            .onClick(() => router.pushUrl({
              url: 'page/scene/SceneCreatePage', params: { sceneId: this.sceneId }
            }))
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
