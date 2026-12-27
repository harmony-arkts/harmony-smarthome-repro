@ComponentV2
export struct NavigationBar {
  @Param leftImageSrc: Resource = $r('app.media.navigation_left_back');
  @Event leftClick?: () => void;
  @Param middleText: string = '';
  @Param rightText: string = '';
  @Param rightViewHide: boolean = true;
  @Event rightClick?: () => void;

  build() {
    Row() {
      Image(this.leftImageSrc)
        .width(28)
        .height(28)
        .objectFit(ImageFit.Contain)
        .margin({ right: 8 })
        .onClick(() => {
          if (this.leftClick) {
            this.leftClick();
          }
        })

      Text(this.middleText)
        .layoutWeight(1)
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor('#1A1A1A')
        .textAlign(TextAlign.Center)
        .maxLines(1)

      if (!this.rightViewHide) {
        Text(this.rightText)
          .fontSize(15)
          .fontColor('#007DFF')
          .onClick(() => {
            if (this.rightClick) {
              this.rightClick();
            }
          })
      } else {
        Text('').width(28).margin({ right: 8 })
      }
    }
    .width('100%')
    .height(52)
    .padding({ left: 12, right: 12 })
    .backgroundColor('#FFFFFF')
  }
}

export default NavigationBar;
