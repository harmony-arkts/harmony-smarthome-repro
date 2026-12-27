@ComponentV2
export struct StatusCard {
  @Param title: string = '';
  @Param value: string = '';
  @Param unit: string = '';
  @Param color: string = '#007DFF';

  build() {
    Column() {
      Text(this.title)
        .fontSize(12)
        .fontColor('#999999')
      Row() {
        Text(this.value)
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.color)
        Text(this.unit)
          .fontSize(12)
          .fontColor('#999999')
          .margin({ left: 2 })
      }
      .margin({ top: 4 })
    }
    .layoutWeight(1)
    .padding(12)
    .backgroundColor('#FFFFFF')
    .borderRadius(12)
  }
}
