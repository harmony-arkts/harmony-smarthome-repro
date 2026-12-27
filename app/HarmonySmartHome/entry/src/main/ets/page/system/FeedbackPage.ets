import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import NavigationBar from '../../common/NavigationBar';
import { Stores } from '../../store/Stores';

/**
 * 意见反馈页
 */
@Entry
@ComponentV2
struct FeedbackPage {
  @Local content: string = '';
  @Local contact: string = '';
  @Local typeIndex: number = 0;
  private types: string[] = ['功能建议', '问题反馈', '体验优化'];

  build() {
    Column() {
      NavigationBar({ middleText: '意见反馈', leftClick: () => router.back() })

      Scroll() {
        Column() {
          Text('反馈类型').fontSize(14).fontColor('#666666')
            .alignSelf(ItemAlign.Start).margin({ bottom: 8 })
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.types, (type: string, index: number) => {
              Text(type).fontSize(13)
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .backgroundColor(this.typeIndex === index ? '#007DFF' : '#F0F0F0')
                .fontColor(this.typeIndex === index ? '#FFFFFF' : '#666666')
                .borderRadius(16).margin({ right: 8, bottom: 8 })
                .onClick(() => { this.typeIndex = index; })
            })
          }.width('100%')

          Text('反馈内容').fontSize(14).fontColor('#666666')
            .alignSelf(ItemAlign.Start).margin({ top: 20, bottom: 8 })
          TextArea({ placeholder: '请描述您的问题或建议...', text: this.content })
            .fontSize(14).width('100%').height(140)
            .backgroundColor('#FFFFFF').borderRadius(12)
            .padding(12).onChange((value: string) => { this.content = value; })

          Text('联系方式（选填）').fontSize(14).fontColor('#666666')
            .alignSelf(ItemAlign.Start).margin({ top: 20, bottom: 8 })
          TextInput({ placeholder: '手机号或邮箱', text: this.contact })
            .fontSize(14).height(44).backgroundColor('#FFFFFF')
            .borderRadius(10).padding({ left: 12 }).width('100%')
            .onChange((value: string) => { this.contact = value; })

          Button('提交反馈').width('100%').height(46).margin({ top: 24, bottom: 24 })
            .fontSize(16).backgroundColor('#007DFF')
            .onClick(() => {
              if (this.content.length === 0) {
                promptAction.showToast({ message: '请输入反馈内容' });
                return;
              }
              Stores.logStore.add('success', `已提交${this.types[this.typeIndex]}反馈`, '系统');
              promptAction.showToast({ message: '感谢您的反馈' });
              router.back();
            })
        }
        .width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 16 })
      }
      .width('100%').layoutWeight(1).scrollBar(BarState.Off).align(Alignment.TopStart)
    }
    .width('100%').height('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor('#F5F5F5')
  }
}
