import { promptAction } from '@kit.ArkUI';
import router from '@ohos.router';
import { Stores } from '../../store/Stores';

/**
 * 登录页：手机号 + 验证码本地模拟登录，严格从上到下
 */
@Entry
@ComponentV2
struct LoginPage {
  @Local phoneNumber: string = '';
  @Local verificationCode: string = '';
  @Local isCountingDown: boolean = false;
  @Local countdownSeconds: number = 60;
  @Local isAgreeProtocol: boolean = false;
  private timer: number = -1;

  aboutToDisappear(): void {
    if (this.timer !== -1) {
      clearInterval(this.timer);
    }
  }

  getVerificationCode(): void {
    if (this.phoneNumber.length !== 11) {
      promptAction.showToast({ message: '请输入正确的手机号' });
      return;
    }
    this.isCountingDown = true;
    this.countdownSeconds = 60;
    promptAction.showToast({ message: '验证码已发送（演示码：1234）' });
    this.timer = setInterval(() => {
      if (this.countdownSeconds <= 1) {
        clearInterval(this.timer);
        this.isCountingDown = false;
        this.countdownSeconds = 60;
      } else {
        this.countdownSeconds--;
      }
    }, 1000);
  }

  handleLogin(): void {
    if (this.phoneNumber.length !== 11) {
      promptAction.showToast({ message: '请输入正确的手机号' });
      return;
    }
    if (this.verificationCode.length === 0) {
      promptAction.showToast({ message: '请输入验证码' });
      return;
    }
    if (!this.isAgreeProtocol) {
      promptAction.showToast({ message: '请先同意用户协议和隐私政策' });
      return;
    }
    Stores.systemStore.login(this.phoneNumber);
    Stores.logStore.add('info', '用户登录成功', '系统');
    promptAction.showToast({ message: '登录成功' });
    router.replaceUrl({ url: 'page/home/Index' });
  }

  build() {
    Column() {
      // Logo 区（从上到下）
      Column() {
        Column() {
          Text('智').fontSize(34).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
        }
        .width(84).height(84).borderRadius(20).backgroundColor('#007DFF')
        .justifyContent(FlexAlign.Center)
        .shadow({ radius: 20, color: 'rgba(0,125,255,0.3)', offsetY: 8 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 40, top: 72, bottom: 20 })

      Text('欢迎登录').fontSize(28).fontWeight(FontWeight.Bold).fontColor('#1A1A1A')
        .alignSelf(ItemAlign.Start).margin({ left: 40, bottom: 8 })
      Text('基于鸿蒙分布式软总线的智能家居低时延协同控制系统')
        .fontSize(12).fontColor('#999999')
        .alignSelf(ItemAlign.Start).margin({ left: 40, right: 40, bottom: 36 })

      // 手机号
      TextInput({ placeholder: '请输入手机号', text: this.phoneNumber })
        .type(InputType.PhoneNumber).maxLength(11).fontSize(16)
        .placeholderColor('#CCCCCC').caretColor('#007DFF')
        .backgroundColor('#F7F7F7').height(50).borderRadius(12)
        .padding({ left: 16 }).width('100%')
        .onChange((value: string) => { this.phoneNumber = value; })

      // 验证码行
      Row() {
        TextInput({ placeholder: '请输入验证码', text: this.verificationCode })
          .type(InputType.Number).maxLength(4).fontSize(16)
          .placeholderColor('#CCCCCC').caretColor('#007DFF')
          .backgroundColor('#F7F7F7').height(48)
          .borderRadius({ topLeft: 24, bottomLeft: 24 })
          .padding({ left: 16 }).layoutWeight(1)
          .onChange((value: string) => { this.verificationCode = value; })
        Button(this.isCountingDown ? `${this.countdownSeconds}s` : '获取验证码')
          .width(110).height(48).fontSize(14)
          .fontColor(this.isCountingDown ? '#999999' : '#FFFFFF')
          .backgroundColor(this.isCountingDown ? '#E8E8E8' : '#007DFF')
          .borderRadius({ topRight: 24, bottomRight: 24 })
          .enabled(!this.isCountingDown)
          .onClick(() => this.getVerificationCode())
      }
      .width('100%')
      .margin({ top: 16 })

      // 协议勾选
      Row() {
        Checkbox()
          .select(this.isAgreeProtocol).selectedColor('#007DFF')
          .shape(CheckBoxShape.CIRCLE).size({ width: 18, height: 18 })
          .onChange((value: boolean) => { this.isAgreeProtocol = value; })
        Text('我已阅读并同意用户协议和隐私政策')
          .fontSize(13).fontColor('#666666').margin({ left: 8 }).layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .margin({ top: 24 })

      Button('登 录')
        .width('100%').height(50).fontSize(18).fontColor('#FFFFFF')
        .backgroundColor('#007DFF').borderRadius(25)
        .margin({ top: 28 })
        .onClick(() => this.handleLogin())

      Text('演示：任意 11 位手机号，验证码 1234')
        .fontSize(11).fontColor('#CCCCCC')
        .alignSelf(ItemAlign.Start).margin({ top: 20 })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 32, right: 32 })
    .alignItems(HorizontalAlign.Start)
    .backgroundColor('#FFFFFF')
  }
}
