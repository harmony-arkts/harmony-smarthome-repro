import router from '@ohos.router';
import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import NavigationBar from '../../common/NavigationBar';
import { showConfirmDialog } from '../../common/ConfirmDialog';
import { Stores } from '../../store/Stores';
import { ExperimentStore } from '../../store/experiment/ExperimentStore';
import {
  DeviceInfo, ExperimentConfig, ExperimentInfo, ExperimentParam, ExperimentResult, ExperimentMetric,
  ExperimentRecord, ExperimentSample, ExperimentStatus
} from '../../model/Models';

/**
 * 实验详情页：实验信息、实验配置（参与设备 / 对比选项 / 论文参数）、开始实验、实验数据查看、导出实验日志
 */
@Entry
@ComponentV2
struct ExperimentDetailPage {
  @Local experimentId: string = '';
  @Local modeIndex: number = 0;
  @Local repeats: number = 100;
  @Local selectedOptions: string[] = [];
  @Local selectedDeviceIds: string[] = [];
  @Local paramValues: number[] = [];
  @Local seed: number = 22;
  @Local showMethod: boolean = false;
  @Local showParams: boolean = false;
  @Local showRaw: boolean = false;
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    let params: Record<string, string> = router.getParams() as Record<string, string>;
    if (params && params.experimentId) {
      this.experimentId = params.experimentId;
    }
    let info: ExperimentInfo | null = this.info();
    if (info === null) {
      return;
    }
    let config: ExperimentConfig = ExperimentStore.defaultConfig(info);
    this.repeats = config.repeats;
    this.selectedOptions = config.options.slice();
    this.paramValues = config.paramValues.slice();
    this.seed = config.seed;
    let ids: string[] = [];
    let devices: DeviceInfo[] = this.devices();
    for (let i: number = 0; i < devices.length; i++) {
      ids.push(devices[i].deviceId);
    }
    this.selectedDeviceIds = ids;
    let latest: ExperimentRecord | null = Stores.experimentStore.latestRecord(info.experimentId);
    if (latest !== null) {
      Stores.experimentStore.viewRecord(latest.recordId);
    }
  }

  // ============================ 派生数据 ============================

  info(): ExperimentInfo | null {
    return ExperimentStore.findDefinition(this.experimentId);
  }

  devices(): DeviceInfo[] {
    return Stores.deviceStore.currentDevices();
  }

  mode(): string {
    let info: ExperimentInfo | null = this.info();
    return info !== null && info.modes.length > 0 ? info.modes[this.modeIndex] : '';
  }

  options(): string[] {
    let info: ExperimentInfo | null = this.info();
    return info !== null ? info.optionsFor(this.mode()) : [];
  }

  /**
   * 当前子实验的论文参数规格
   */
  params(): ExperimentParam[] {
    let info: ExperimentInfo | null = this.info();
    return info !== null ? info.paramsFor(this.mode()) : [];
  }

  paramValue(index: number): number {
    if (index < this.paramValues.length) {
      return this.paramValues[index];
    }
    let list: ExperimentParam[] = this.params();
    return index < list.length ? list[index].defaultValue : 0;
  }

  setParam(index: number, value: number): void {
    let list: ExperimentParam[] = this.params();
    if (index >= list.length) {
      return;
    }
    let values: number[] = this.paramValues.slice();
    while (values.length < list.length) {
      values.push(list[values.length].defaultValue);
    }
    let spec: ExperimentParam = list[index];
    values[index] = Math.min(spec.max, Math.max(spec.min, value));
    this.paramValues = values;
  }

  /**
   * 恢复当前子实验的论文默认参数
   */
  resetParams(): void {
    let info: ExperimentInfo | null = this.info();
    if (info === null) {
      return;
    }
    this.paramValues = info.defaultParamValues(this.mode());
    this.repeats = info.defaultRepeatsFor(this.mode());
    this.selectedOptions = info.optionsFor(this.mode()).slice();
    this.seed = 22;
  }

  modifiedParamCount(): number {
    let list: ExperimentParam[] = this.params();
    let count: number = 0;
    for (let i: number = 0; i < list.length; i++) {
      if (i < this.paramValues.length && Math.abs(this.paramValues[i] - list[i].defaultValue) > 1e-9) {
        count++;
      }
    }
    return count;
  }

  rawCount(result: ExperimentResult): number {
    let total: number = 0;
    for (let i: number = 0; i < result.rawSamples.length; i++) {
      total += result.rawSamples[i].length;
    }
    return total;
  }

  rawHead(values: number[], count: number): string {
    let parts: string[] = [];
    for (let i: number = 0; i < Math.min(count, values.length); i++) {
      let v: number = values[i];
      parts.push(Number.isInteger(v) ? `${v}` : v.toFixed(2));
    }
    return parts.join(', ');
  }

  /**
   * 重复次数的取值范围：[最小值, 最大值, 步长]
   */
  repeatRange(): number[] {
    let info: ExperimentInfo | null = this.info();
    if (info === null) {
      return [1, 100, 1];
    }
    if (info.experimentId === 'exp1') {
      return [10, 500, 10];
    }
    if (info.experimentId === 'exp2') {
      return this.modeIndex === 0 ? [20, 500, 20] : [3, 30, 1];
    }
    if (info.experimentId === 'exp3') {
      return [5, 200, 5];
    }
    if (info.experimentId === 'exp4') {
      return this.modeIndex === 0 ? [5, 100, 5] : [5, 40, 5];
    }
    return [24, 720, 24];
  }

  isRunningHere(): boolean {
    return Stores.experimentStore.running && Stores.experimentStore.currentExperimentId === this.experimentId;
  }

  isRunningElsewhere(): boolean {
    return Stores.experimentStore.running && Stores.experimentStore.currentExperimentId !== this.experimentId;
  }

  shownResult(): ExperimentResult | null {
    let result: ExperimentResult | null = Stores.experimentStore.lastResult;
    if (result === null) {
      return null;
    }
    let id: string = Stores.experimentStore.lastRecordId;
    if (id === '') {
      return result;
    }
    let record: ExperimentRecord | null = Stores.experimentStore.findRecord(id);
    return record !== null && record.experimentId === this.experimentId ? result : null;
  }

  history(): ExperimentRecord[] {
    return Stores.experimentStore.recordsOf(this.experimentId);
  }

  groupsOf(samples: ExperimentSample[]): string[] {
    let groups: string[] = [];
    for (let i: number = 0; i < samples.length; i++) {
      if (!groups.includes(samples[i].group)) {
        groups.push(samples[i].group);
      }
    }
    return groups;
  }

  samplesOf(samples: ExperimentSample[], group: string): ExperimentSample[] {
    let result: ExperimentSample[] = [];
    for (let i: number = 0; i < samples.length; i++) {
      if (samples[i].group === group) {
        result.push(samples[i]);
      }
    }
    return result;
  }

  maxOf(samples: ExperimentSample[]): number {
    let max: number = 0;
    for (let i: number = 0; i < samples.length; i++) {
      max = Math.max(max, samples[i].value);
    }
    return max;
  }

  minOf(samples: ExperimentSample[]): number {
    let min: number = Number.MAX_VALUE;
    for (let i: number = 0; i < samples.length; i++) {
      min = Math.min(min, samples[i].value);
    }
    return min === Number.MAX_VALUE ? 0 : min;
  }

  barWidth(s: ExperimentSample, group: string): string {
    let values: ExperimentSample[] = this.samplesOf(this.resultSamples(), group);
    let max: number = this.maxOf(values);
    let pct: number = max > 0 ? Math.max(3, Math.round(s.value / max * 100)) : 3;
    return `${pct}%`;
  }

  sparkHeight(s: ExperimentSample, group: string): string {
    let values: ExperimentSample[] = this.samplesOf(this.resultSamples(), group);
    let max: number = this.maxOf(values);
    let min: number = this.minOf(values);
    let span: number = Math.max(1e-6, max - min);
    let pct: number = 4 + 96 * (s.value - min) / span;
    return `${Math.round(Math.min(100, Math.max(4, pct)))}%`;
  }

  resultSamples(): ExperimentSample[] {
    let result: ExperimentResult | null = this.shownResult();
    return result !== null ? result.samples : [];
  }

  valueText(s: ExperimentSample): string {
    if (Number.isInteger(s.value)) {
      return `${s.value}`;
    }
    return s.value.toFixed(Math.abs(s.value) < 1 ? 3 : 1);
  }

  barColor(s: ExperimentSample): string {
    let text: string = `${s.group} ${s.extra}`;
    if (text.includes('传统') || text.includes('消融') || text.includes('固定') || text.includes('轮询') ||
      text.includes('贪心') || text.includes('无保护') || text.includes('仅联邦')) {
      return '#FAAD14';
    }
    if (text.includes('本文') || text.includes('LSTM-DQN') || text.includes('DSoftBus')) {
      return '#007DFF';
    }
    return '#52C41A';
  }

  statusText(status: ExperimentStatus): string {
    if (status === ExperimentStatus.RUNNING) {
      return '运行中';
    }
    return status === ExperimentStatus.STOPPED ? '已停止' : '已完成';
  }

  durationText(ms: number): string {
    return ms >= 1000 ? `${(ms / 1000).toFixed(1)} s` : `${ms} ms`;
  }

  // ============================ 交互 ============================

  buildConfig(): ExperimentConfig {
    let config: ExperimentConfig = new ExperimentConfig();
    config.deviceIds = this.selectedDeviceIds.slice();
    config.repeats = this.repeats;
    config.mode = this.mode();
    config.options = this.selectedOptions.slice();
    config.seed = this.seed;
    // 以论文默认值补齐缺失的参数，保证与规格顺序一一对应
    let list: ExperimentParam[] = this.params();
    let values: number[] = [];
    for (let i: number = 0; i < list.length; i++) {
      let v: number = this.paramValue(i);
      values.push(Math.min(list[i].max, Math.max(list[i].min, v)));
    }
    config.paramValues = values;
    return config;
  }

  start(): void {
    let info: ExperimentInfo | null = this.info();
    if (info === null) {
      return;
    }
    if (info.experimentId !== 'exp5' && this.selectedOptions.length === 0) {
      promptAction.showToast({ message: '请至少选择一个对比选项' });
      return;
    }
    Stores.experimentStore.lastResult = null;
    let message: string = Stores.experimentStore.start(this.experimentId, this.buildConfig());
    if (message !== '') {
      promptAction.showToast({ message: message });
    } else {
      promptAction.showToast({ message: `开始运行：${this.params().length} 项参数已生效` });
    }
  }

  toggleOption(option: string): void {
    let list: string[] = this.selectedOptions.slice();
    let idx: number = list.indexOf(option);
    if (idx >= 0) {
      list.splice(idx, 1);
    } else {
      list.push(option);
    }
    this.selectedOptions = list;
  }

  toggleDevice(deviceId: string): void {
    let list: string[] = this.selectedDeviceIds.slice();
    let idx: number = list.indexOf(deviceId);
    if (idx >= 0) {
      list.splice(idx, 1);
    } else {
      list.push(deviceId);
    }
    this.selectedDeviceIds = list;
  }

  selectAllDevices(select: boolean): void {
    let ids: string[] = [];
    if (select) {
      let devices: DeviceInfo[] = this.devices();
      for (let i: number = 0; i < devices.length; i++) {
        ids.push(devices[i].deviceId);
      }
    }
    this.selectedDeviceIds = ids;
  }

  switchMode(index: number): void {
    this.modeIndex = index;
    let info: ExperimentInfo | null = this.info();
    if (info === null) {
      return;
    }
    let mode: string = info.modes.length > 0 ? info.modes[index] : '';
    this.repeats = info.defaultRepeatsFor(mode);
    this.selectedOptions = info.optionsFor(mode).slice();
    this.paramValues = info.defaultParamValues(mode);
  }

  /**
   * 查看一条历史记录：把该记录的结果载入上方"实验数据"卡片，并滚动到该卡片
   */
  viewHistory(record: ExperimentRecord): void {
    Stores.experimentStore.viewRecord(record.recordId);
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0, animation: true });
    promptAction.showToast({ message: `已载入 ${record.startedAt} 的实验数据` });
  }

  confirmClear(): void {
    showConfirmDialog(this.getUIContext(), '将删除该实验的全部历史记录，是否继续？', '删除', () => {
      Stores.experimentStore.clearRecords(this.experimentId);
      promptAction.showToast({ message: '历史记录已清空' });
    });
  }

  // ============================ 界面 ============================

  build() {
    Column() {
      NavigationBar({
        middleText: this.info() !== null ? this.info()!.title : '实验详情',
        leftClick: () => router.back(),
        rightText: '', rightViewHide: true,
        rightClick: () => {
        }
      })

      Scroll(this.scroller) {
        Column() {
          if (this.info() !== null) {
            this.headerCard(this.info()!)
          }
          if (this.isRunningHere()) {
            this.progressCard()
          }
          if (this.info() !== null) {
            this.configCard(this.info()!)
          }
          if (this.isRunningElsewhere()) {
            Text('另一项实验正在运行，完成或停止后再开始本实验')
              .fontSize(12).fontColor('#FAAD14').width('100%').padding({ left: 16, right: 16 })
          }
          if (this.shownResult() !== null) {
            this.resultCard(this.shownResult()!)
          }
          this.historyCard()
        }
        .width('100%').alignItems(HorizontalAlign.Start)
        .padding({ left: 16, right: 16, top: 12, bottom: 24 })
      }
      .width('100%').layoutWeight(1).scrollBar(BarState.Off).align(Alignment.TopStart)
    }
    .width('100%').height('100%')
    .alignItems(HorizontalAlign.Start)
    .backgroundColor('#F5F5F5')
  }

  @Builder
  headerCard(info: ExperimentInfo) {
    Column() {
      Row() {
        Text(info.icon).fontSize(28).width(40)
        Column() {
          Text(info.title).fontSize(19).fontWeight(FontWeight.Bold).fontColor('#1A1A1A')
          Text(info.chapter).fontSize(12).fontColor('#007DFF').margin({ top: 4 })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }.width('100%')

      Text('实验目的').fontSize(14).fontWeight(FontWeight.Medium).fontColor('#333333')
        .alignSelf(ItemAlign.Start).margin({ top: 14, bottom: 4 })
      Text(info.objective).fontSize(13).fontColor('#666666').lineHeight(20).alignSelf(ItemAlign.Start)

      Row() {
        Text('实验方法').fontSize(14).fontWeight(FontWeight.Medium).fontColor('#333333')
        Blank()
        Text(this.showMethod ? '收起' : '展开').fontSize(12).fontColor('#007DFF')
      }.width('100%').margin({ top: 12, bottom: 4 })
        .onClick(() => { this.showMethod = !this.showMethod; })
      Text(info.method).fontSize(13).fontColor('#666666').lineHeight(20).alignSelf(ItemAlign.Start)
        .maxLines(this.showMethod ? 20 : 2).textOverflow({ overflow: TextOverflow.Ellipsis })

      Column() {
        Text('评估指标').fontSize(12).fontColor('#999999').alignSelf(ItemAlign.Start)
        Text(info.metricNames.join(' · ')).fontSize(13).fontColor('#333333').alignSelf(ItemAlign.Start).margin({ top: 4 })
        Text('论文参考').fontSize(12).fontColor('#999999').alignSelf(ItemAlign.Start).margin({ top: 10 })
        Text(info.reference).fontSize(12).fontColor('#666666').lineHeight(18).alignSelf(ItemAlign.Start).margin({ top: 4 })
      }
      .width('100%').padding(12).alignItems(HorizontalAlign.Start)
      .backgroundColor('#F7F9FC').borderRadius(10).margin({ top: 14 })
    }
    .width('100%').padding(16).alignItems(HorizontalAlign.Start)
    .backgroundColor('#FFFFFF').borderRadius(12)
  }

  @Builder
  progressCard() {
    Column() {
      Row() {
        Text('实验运行中').fontSize(15).fontWeight(FontWeight.Medium).fontColor('#007DFF')
        Blank()
        Text(`${Math.round(Stores.experimentStore.progress * 100)}%`).fontSize(14).fontWeight(FontWeight.Bold).fontColor('#007DFF')
      }.width('100%')
      Progress({ value: Stores.experimentStore.progress * 100, total: 100, type: ProgressType.Linear })
        .width('100%').color('#007DFF').margin({ top: 10 })
      Text(Stores.experimentStore.progressText).fontSize(12).fontColor('#666666').alignSelf(ItemAlign.Start).margin({ top: 6 })
      Column() {
        ForEach(Stores.experimentStore.liveLog, (line: string, index: number) => {
          Text(line).fontSize(11).fontColor('#999999').fontFamily('monospace')
            .alignSelf(ItemAlign.Start).margin({ top: 2 })
        }, (line: string, index: number) => `${index}-${line}`)
      }.width('100%').alignItems(HorizontalAlign.Start).margin({ top: 8 })
    }
    .width('100%').padding(16).alignItems(HorizontalAlign.Start)
    .backgroundColor('#F0F7FF').borderRadius(12).margin({ top: 12 })
  }

  @Builder
  configCard(info: ExperimentInfo) {
    Column() {
      Text('实验配置').fontSize(16).fontWeight(FontWeight.Medium).fontColor('#1A1A1A')
        .alignSelf(ItemAlign.Start)

      // 参与设备（多选）
      Row() {
        Text(`参与设备（已选 ${this.selectedDeviceIds.length} 台）`).fontSize(13).fontColor('#666666').layoutWeight(1)
        Text('全选').fontSize(12).fontColor('#007DFF').margin({ right: 12 }).onClick(() => this.selectAllDevices(true))
        Text('清空').fontSize(12).fontColor('#999999').onClick(() => this.selectAllDevices(false))
      }.width('100%').margin({ top: 14, bottom: 8 })
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.devices(), (device: DeviceInfo) => {
          this.chip(`${device.icon} ${device.deviceName}`, this.selectedDeviceIds.includes(device.deviceId),
            () => this.toggleDevice(device.deviceId))
        }, (device: DeviceInfo) => device.deviceId)
      }.width('100%')
      if (this.devices().length === 0 || this.selectedDeviceIds.length === 0) {
        Text('未选择设备时，终端数量按下方"实验参数"中的默认值运行').fontSize(12).fontColor('#999999')
          .alignSelf(ItemAlign.Start).margin({ bottom: 8 })
      }

      // 子模式
      if (info.modes.length > 0) {
        Text('子实验').fontSize(13).fontColor('#666666').alignSelf(ItemAlign.Start).margin({ top: 8, bottom: 8 })
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(info.modes, (mode: string, index: number) => {
            this.chip(mode, this.modeIndex === index, () => this.switchMode(index))
          }, (mode: string) => mode)
        }.width('100%')
      }

      // 对比选项（多选）
      if (this.options().length > 0) {
        Text(info.experimentId === 'exp5' ? '对照方案' : '对比选项（可多选）').fontSize(13).fontColor('#666666')
          .alignSelf(ItemAlign.Start).margin({ top: 8, bottom: 8 })
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.options(), (option: string) => {
            this.chip(option, this.selectedOptions.includes(option), () => this.toggleOption(option))
          }, (option: string) => option)
        }.width('100%')
      }

      // 论文实验参数（默认值即论文设置，可修改）
      if (this.params().length > 0) {
        Row() {
          Text(`实验参数（${this.params().length} 项，默认值为论文设置${this.modifiedParamCount() > 0 ? `，已修改 ${this.modifiedParamCount()} 项` : ''}）`)
            .fontSize(13).fontColor('#666666').layoutWeight(1)
          Text('恢复默认').fontSize(12).fontColor('#007DFF').margin({ right: 12 })
            .onClick(() => this.resetParams())
          Text(this.showParams ? '收起' : '展开').fontSize(12).fontColor('#007DFF')
            .onClick(() => { this.showParams = !this.showParams; })
        }.width('100%').margin({ top: 12, bottom: 4 })
        if (this.showParams) {
          Column() {
            ForEach(this.params(), (p: ExperimentParam, index: number) => {
              this.paramRow(p, index)
            }, (p: ExperimentParam) => p.key)
          }.width('100%').padding({ left: 8, right: 8 }).backgroundColor('#FAFBFD').borderRadius(8)
        }
      }

      // 重复次数
      Column() {
        Row() {
          Text(info.repeatLabelFor(this.mode())).fontSize(13).fontColor('#666666')
          Blank()
          Text(`${this.repeats}`).fontSize(15).fontWeight(FontWeight.Bold).fontColor('#007DFF')
        }.width('100%')
        Slider({ value: this.repeats, min: this.repeatRange()[0], max: this.repeatRange()[1], step: this.repeatRange()[2] })
          .width('100%').selectedColor('#007DFF')
          .onChange((value: number) => { this.repeats = Math.round(value); })
      }.width('100%').margin({ top: 16 })

      // 随机种子
      Row() {
        Text('随机种子').fontSize(13).fontColor('#666666')
        Blank()
        TextInput({ text: `${this.seed}` }).type(InputType.Number).fontSize(13).width(100).height(36)
          .backgroundColor('#F7F7F7').borderRadius(8).textAlign(TextAlign.Center)
          .onChange((value: string) => {
            let n: number = Number.parseInt(value);
            this.seed = Number.isNaN(n) ? 0 : n;
          })
      }.width('100%').margin({ top: 8 })

      // 开始 / 停止
      if (this.isRunningHere()) {
        Button('停止实验').width('100%').height(44).margin({ top: 18 })
          .fontSize(15).backgroundColor('#FF3B30').fontColor('#FFFFFF')
          .onClick(() => Stores.experimentStore.stop())
      } else {
        Button(this.isRunningElsewhere() ? '开始实验（其他实验运行中）' : '开始实验')
          .width('100%').height(44).margin({ top: 18 })
          .fontSize(15).backgroundColor('#007DFF').fontColor('#FFFFFF')
          .enabled(!this.isRunningElsewhere())
          .onClick(() => this.start())
      }
    }
    .width('100%').padding(16).alignItems(HorizontalAlign.Start)
    .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })
  }

  @Builder
  chip(text: string, selected: boolean, onTap: () => void) {
    Text(text).fontSize(12)
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .backgroundColor(selected ? '#007DFF' : '#F0F0F0')
      .fontColor(selected ? '#FFFFFF' : '#666666')
      .borderRadius(14).margin({ right: 8, bottom: 8 })
      .onClick(() => onTap())
  }

  /**
   * 单个实验参数：名称 + 当前值 + 论文依据 + 滑块（或枚举 chips）
   */
  @Builder
  paramRow(p: ExperimentParam, index: number) {
    Column() {
      Row() {
        Text(p.label).fontSize(13).fontColor('#333333').layoutWeight(1)
        Text(p.display(this.paramValue(index))).fontSize(13).fontWeight(FontWeight.Medium).fontColor('#007DFF')
      }.width('100%')
      Text(p.description).fontSize(11).fontColor('#999999').lineHeight(16)
        .alignSelf(ItemAlign.Start).margin({ top: 2 })
      if (p.choices.length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(p.choices, (choice: string, choiceIndex: number) => {
            this.chip(choice, Math.round(this.paramValue(index)) === choiceIndex,
              () => this.setParam(index, choiceIndex))
          }, (choice: string) => `${index}-${choice}`)
        }.width('100%').margin({ top: 4 })
      } else {
        Slider({ value: this.paramValue(index), min: p.min, max: p.max, step: p.step })
          .width('100%').selectedColor('#007DFF').margin({ top: 4 })
          .onChange((value: number) => { this.setParam(index, value); })
        Row() {
          Text(p.display(p.min)).fontSize(10).fontColor('#BBBBBB')
          Blank()
          Text(`论文默认 ${p.display(p.defaultValue)}`).fontSize(10).fontColor('#BBBBBB')
          Blank()
          Text(p.display(p.max)).fontSize(10).fontColor('#BBBBBB')
        }.width('100%')
      }
    }
    .width('100%').alignItems(HorizontalAlign.Start)
    .padding({ top: 10, bottom: 8 }).border({ width: { bottom: 1 }, color: '#F0F0F0' })
  }

  @Builder
  resultCard(result: ExperimentResult) {
    Column() {
      Row() {
        Text('实验数据').fontSize(16).fontWeight(FontWeight.Medium).fontColor('#1A1A1A')
        Blank()
        Text(result.status === 'completed' ? '已完成' : '已停止').fontSize(11)
          .fontColor(result.status === 'completed' ? '#52C41A' : '#FAAD14')
          .backgroundColor(result.status === 'completed' ? '#F0FFF0' : '#FFF7E6')
          .borderRadius(10).padding({ left: 8, right: 8, top: 2, bottom: 2 })
      }.width('100%')
      Text(this.recordCaption())
        .fontSize(11).fontColor('#999999').alignSelf(ItemAlign.Start).margin({ top: 4 })

      if (result.metrics.length > 0) {
        Text('结果汇总').fontSize(13).fontColor('#666666').alignSelf(ItemAlign.Start).margin({ top: 14, bottom: 8 })
        this.resultTable(result)
      } else {
        Text('暂无结果数据').fontSize(13).fontColor('#999999').alignSelf(ItemAlign.Start).margin({ top: 12 })
      }

      // 本次运行实际生效的配置
      if (result.configLines.length > 0) {
        Row() {
          Text(`本次运行配置（${result.configLines.length} 项参数，实际生效值）`).fontSize(13).fontColor('#666666').layoutWeight(1)
          Text(this.showRaw ? '收起' : '展开').fontSize(12).fontColor('#007DFF')
            .onClick(() => { this.showRaw = !this.showRaw; })
        }.width('100%').margin({ top: 16 })
        if (this.showRaw) {
          Column() {
            ForEach(result.configLines, (line: string, index: number) => {
              Text(`${index + 1}. ${line}`).fontSize(12).fontColor('#333333').lineHeight(18)
                .alignSelf(ItemAlign.Start).margin({ top: 2 })
            }, (line: string, index: number) => `${index}-${line}`)
          }.width('100%').padding(10).backgroundColor('#FAFBFD').borderRadius(8).margin({ top: 6 })
        }
      }

      // 原始样本明细：证明结果由逐次真实计算得出
      if (result.rawSamples.length > 0) {
        Text(`原始样本明细（${result.rawSamples.length} 个序列，共 ${this.rawCount(result)} 个样本，每个序列展示前 20 个）`)
          .fontSize(13).fontColor('#666666').alignSelf(ItemAlign.Start).margin({ top: 16, bottom: 6 })
        ForEach(result.rawLabels, (label: string, index: number) => {
          Column() {
            Text(label).fontSize(12).fontWeight(FontWeight.Medium).fontColor('#333333')
              .alignSelf(ItemAlign.Start)
            Text(`共 ${result.rawSamples[index].length} 个：${this.rawHead(result.rawSamples[index], 20)}${result.rawSamples[index].length > 20 ? ' …' : ''}`)
              .fontSize(11).fontColor('#666666').fontFamily('monospace').lineHeight(16)
              .alignSelf(ItemAlign.Start).margin({ top: 2 })
          }.width('100%').alignItems(HorizontalAlign.Start).margin({ top: 6 })
        }, (label: string, index: number) => `${index}-${label}`)
      }

      if (result.samples.length > 0 && result.samples.length <= 40) {
        Text('对比图').fontSize(13).fontColor('#666666').alignSelf(ItemAlign.Start).margin({ top: 16, bottom: 4 })
        this.barChart(result.samples)
      } else if (result.samples.length > 40) {
        Text('逐小时可用性趋势').fontSize(13).fontColor('#666666').alignSelf(ItemAlign.Start).margin({ top: 16, bottom: 4 })
        this.sparkline(result.samples)
      }

      if (result.summary.length > 0) {
        Text('结论与说明').fontSize(13).fontColor('#666666').alignSelf(ItemAlign.Start).margin({ top: 16, bottom: 6 })
        ForEach(result.summary, (line: string, index: number) => {
          Text(`• ${line}`).fontSize(12).fontColor('#333333').lineHeight(18)
            .alignSelf(ItemAlign.Start).margin({ top: 3 })
        }, (line: string, index: number) => `${index}-${line}`)
      }

      Row({ space: 8 }) {
        Button('导出本实验报告 (.md)').fontSize(12).height(36).layoutWeight(1)
          .backgroundColor('#007DFF').fontColor('#FFFFFF')
          .onClick(() => this.exportReportOf())
        Button('导出全部实验数据包').fontSize(12).height(36).layoutWeight(1)
          .backgroundColor('#E8F0FE').fontColor('#007DFF')
          .onClick(() => this.exportAll())
      }.width('100%').margin({ top: 16 })
      Text('报告含实验配置、结果表格、原始数据与运行日志，与论文的表和图一一对应')
        .fontSize(11).fontColor('#999999').alignSelf(ItemAlign.Start).margin({ top: 8 })
    }
    .width('100%').padding(16).alignItems(HorizontalAlign.Start)
    .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })
  }

  @Builder
  resultTable(result: ExperimentResult) {
    Scroll() {
      Column() {
        Row() {
          ForEach(result.columns, (column: string, index: number) => {
            this.tableCell(column, index === 0 ? 112 : 96, true, '#666666', '#F5F5F5')
          }, (column: string, index: number) => `h-${index}`)
        }
        ForEach(result.metrics, (row: ExperimentMetric, rowIndex: number) => {
          Row() {
            ForEach(row.cells, (cell: string, index: number) => {
              this.tableCell(cell, index === 0 ? 112 : 96, index === 0,
                index === 0 ? '#1A1A1A' : '#333333', rowIndex % 2 === 0 ? '#FFFFFF' : '#FAFAFA')
            }, (cell: string, index: number) => `${rowIndex}-${index}`)
          }
        }, (row: ExperimentMetric) => `${row.group}-${row.cells.join(',')}`)
      }.alignItems(HorizontalAlign.Start)
    }
    .scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Auto).width('100%')
    .border({ width: 1, color: '#EEEEEE' }).borderRadius(8)
  }

  @Builder
  tableCell(text: string, width: number, bold: boolean, color: string, background: string) {
    Text(text).fontSize(11).fontColor(color)
      .fontWeight(bold ? FontWeight.Medium : FontWeight.Normal)
      .width(width).padding(8).backgroundColor(background)
      .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      .border({ width: { right: 1, bottom: 1 }, color: '#EEEEEE' })
  }

  @Builder
  barChart(samples: ExperimentSample[]) {
    Column() {
      ForEach(this.groupsOf(samples), (group: string) => {
        Column() {
          Text(group).fontSize(12).fontColor('#666666').alignSelf(ItemAlign.Start).margin({ top: 8, bottom: 4 })
          ForEach(this.samplesOf(samples, group), (s: ExperimentSample) => {
            Row() {
              Text(s.extra === '' ? `#${s.index + 1}` : s.extra).fontSize(11).fontColor('#666666').width(104)
              Stack({ alignContent: Alignment.Start }) {
                Row().width('100%').height(14).backgroundColor('#F0F0F0').borderRadius(7)
                Row().width(this.barWidth(s, group)).height(14).backgroundColor(this.barColor(s)).borderRadius(7)
              }.layoutWeight(1).height(14)
              Text(this.valueText(s)).fontSize(11).fontColor('#333333').width(76).textAlign(TextAlign.End).margin({ left: 6 })
            }.width('100%').margin({ top: 4 })
          }, (s: ExperimentSample) => `${group}-${s.index}`)
        }.width('100%').alignItems(HorizontalAlign.Start)
      }, (group: string) => group)
    }.width('100%')
  }

  @Builder
  sparkline(samples: ExperimentSample[]) {
    Column() {
      ForEach(this.groupsOf(samples), (group: string) => {
        Column() {
          Text(group).fontSize(12).fontColor('#666666').alignSelf(ItemAlign.Start).margin({ top: 8, bottom: 4 })
          Row() {
            ForEach(this.samplesOf(samples, group), (s: ExperimentSample) => {
              Column().layoutWeight(1).height(this.sparkHeight(s, group))
                .backgroundColor(this.barColor(s)).margin({ left: 0.5, right: 0.5 })
            }, (s: ExperimentSample) => `${group}-${s.index}`)
          }.width('100%').height(56).alignItems(VerticalAlign.Bottom)
          .backgroundColor('#F7F7F7').borderRadius(6).padding(4)
          Row() {
            Text('0 h').fontSize(10).fontColor('#999999')
            Blank()
            Text(`${this.samplesOf(samples, group).length} h`).fontSize(10).fontColor('#999999')
          }.width('100%').margin({ top: 4 })
        }.width('100%').alignItems(HorizontalAlign.Start)
      }, (group: string) => group)
    }.width('100%')
  }

  @Builder
  historyCard() {
    Column() {
      Row() {
        Text(`历史记录（${this.history().length}）`).fontSize(16).fontWeight(FontWeight.Medium).fontColor('#1A1A1A')
        Blank()
        if (this.history().length > 0) {
          Text('清空').fontSize(12).fontColor('#FF3B30').onClick(() => this.confirmClear())
        }
      }.width('100%')

      if (this.history().length === 0) {
        Text('暂无运行记录，点击上方"开始实验"运行后自动保存').fontSize(12).fontColor('#999999')
          .alignSelf(ItemAlign.Start).margin({ top: 10 })
      }
      ForEach(this.history(), (record: ExperimentRecord) => {
        Column() {
          Row() {
            Text(this.statusText(record.status)).fontSize(10)
              .fontColor(record.status === ExperimentStatus.COMPLETED ? '#52C41A' : '#FAAD14')
              .backgroundColor(record.status === ExperimentStatus.COMPLETED ? '#F0FFF0' : '#FFF7E6')
              .borderRadius(8).padding({ left: 6, right: 6, top: 2, bottom: 2 })
            Text(record.startedAt).fontSize(12).fontColor('#333333').margin({ left: 8 }).layoutWeight(1)
            Text(this.durationText(record.durationMs)).fontSize(11).fontColor('#999999')
          }.width('100%')
          Text(this.recordSummary(record)).fontSize(11).fontColor('#666666')
            .alignSelf(ItemAlign.Start).margin({ top: 6 }).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          Row({ space: 12 }) {
            Blank()
            Text('查看').fontSize(12).fontColor('#007DFF')
              .onClick(() => this.viewHistory(record))
            Text('导出').fontSize(12).fontColor('#007DFF')
              .onClick(() => this.exportReportOf(record.recordId))
            Text('删除').fontSize(12).fontColor('#FF3B30')
              .onClick(() => showConfirmDialog(this.getUIContext(), '删除这条实验记录？', '删除', () => {
                Stores.experimentStore.removeRecord(record.recordId);
              }))
          }.width('100%').margin({ top: 6 })
        }
        .width('100%').padding(12).alignItems(HorizontalAlign.Start)
        .backgroundColor('#FAFAFA').borderRadius(10).margin({ top: 10 })
      }, (record: ExperimentRecord) => record.recordId)
    }
    .width('100%').padding(16).alignItems(HorizontalAlign.Start)
    .backgroundColor('#FFFFFF').borderRadius(12).margin({ top: 12 })
  }

  recordSummary(record: ExperimentRecord): string {
    let result: ExperimentResult = record.result();
    if (result.metrics.length === 0) {
      return '无结果数据';
    }
    let first: ExperimentMetric = result.metrics[0];
    let parts: string[] = [];
    for (let i: number = 0; i < Math.min(result.columns.length, 4); i++) {
      parts.push(`${result.columns[i]}：${first.cells[i]}`);
    }
    return `${parts.join('，')}${result.metrics.length > 1 ? `（共 ${result.metrics.length} 行）` : ''}`;
  }

  /**
   * 当前展示结果对应的运行信息
   */
  recordCaption(): string {
    let id: string = Stores.experimentStore.lastRecordId;
    if (id === '') {
      return '';
    }
    let record: ExperimentRecord | null = Stores.experimentStore.findRecord(id);
    if (record === null) {
      return '';
    }
    let config: ExperimentConfig = record.config();
    return `${record.startedAt} · 耗时 ${this.durationText(record.durationMs)} · ${config.repeats} 次/轮 · 种子 ${config.seed}`;
  }

  /**
   * 导出本实验的一条记录为报告（Markdown：实验配置、结果表格、原始数据、运行日志，与论文表格 / 图一一对应）
   * 不传 recordId 时导出当前"实验数据"卡片正在显示的记录
   */
  exportReportOf(recordId: string = ''): void {
    if (Stores.experimentStore.exporting) {
      return;
    }
    let id: string = recordId;
    if (id === '') {
      id = Stores.experimentStore.lastRecordId;
    }
    if (id === '' || this.shownResult() === null) {
      let info: ExperimentInfo | null = this.info();
      let mode: string = info !== null && info.modes.length > 0 ? info.modes[this.modeIndex] : '';
      let latest: ExperimentRecord | null = Stores.experimentStore.latestRecordForMode(this.experimentId, mode);
      id = latest !== null ? latest.recordId : '';
    }
    if (id === '') {
      promptAction.showToast({ message: '暂无实验记录，请先运行实验' });
      return;
    }
    let host = this.getUIContext().getHostContext();
    if (host === undefined) {
      promptAction.showToast({ message: '无法获取应用上下文' });
      return;
    }
    promptAction.showToast({ message: '正在生成报告…' });
    Stores.experimentStore.exportReport(host as common.Context, id).then((message: string) => {
      promptAction.showToast({ message: message, duration: 4000 });
    }).catch((e: Error) => {
      promptAction.showToast({ message: `导出失败：${e.message}` });
    });
  }

  /**
   * 一键导出全部实验的论文数据包
   */
  exportAll(): void {
    if (Stores.experimentStore.exporting) {
      return;
    }
    let host = this.getUIContext().getHostContext();
    if (host === undefined) {
      promptAction.showToast({ message: '无法获取应用上下文' });
      return;
    }
    promptAction.showToast({ message: '正在生成数据包…' });
    Stores.experimentStore.exportAll(host as common.Context).then((message: string) => {
      promptAction.showToast({ message: message, duration: 4000 });
    }).catch((e: Error) => {
      promptAction.showToast({ message: `导出失败：${e.message}` });
    });
  }
}
