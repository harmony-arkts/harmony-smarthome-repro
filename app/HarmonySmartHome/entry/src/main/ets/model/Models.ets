/**
 * 数据模型定义
 * 覆盖家庭、房间、设备、场景、联动规则、通知、日志、分享与绑定记录
 */

export enum DeviceType {
  LIGHT = 0,
  CURTAIN = 1,
  AC = 2,
  CAMERA = 3,
  SENSOR = 4,
  SOCKET = 5,
  FAN = 6,
  LOCK = 7
}

export enum ConnectType {
  WIFI = 0,
  BLUETOOTH = 1,
  ETHERNET = 2
}

export enum NotificationType {
  DEVICE = 0,
  SCENE = 1,
  SECURITY = 2,
  SYSTEM = 3
}

export class DeviceInfo {
  deviceId: string = '';
  deviceName: string = '';
  roomId: string = '';
  roomName: string = '';
  familyId: string = '';
  deviceType: DeviceType = DeviceType.LIGHT;
  connectType: ConnectType = ConnectType.WIFI;
  isOn: boolean = false;
  isOnline: boolean = true;
  brightness: number = 80;
  temperature: number = 26;
  power: number = 0;
  speed: number = 2;
  linkType: string = '5GHz Wi-Fi';
  latencyMs: number = 4.5;
  signalStrength: number = 85;
  firmwareVersion: string = '1.0.0';
  shared: boolean = false;
  icon: string = '💡';

  constructor(id: string, name: string, room: string, type: DeviceType) {
    this.deviceId = id;
    this.deviceName = name;
    this.roomName = room;
    this.deviceType = type;
    this.icon = DeviceInfo.iconOf(type);
  }

  static iconOf(type: DeviceType): string {
    switch (type) {
      case DeviceType.LIGHT:
        return '💡';
      case DeviceType.CURTAIN:
        return '🪟';
      case DeviceType.AC:
        return '❄️';
      case DeviceType.CAMERA:
        return '📷';
      case DeviceType.SENSOR:
        return '📡';
      case DeviceType.SOCKET:
        return '🔌';
      case DeviceType.FAN:
        return '🌀';
      case DeviceType.LOCK:
        return '🔐';
      default:
        return '📦';
    }
  }

  static typeName(type: DeviceType): string {
    switch (type) {
      case DeviceType.LIGHT:
        return '照明';
      case DeviceType.CURTAIN:
        return '窗帘';
      case DeviceType.AC:
        return '空调';
      case DeviceType.CAMERA:
        return '安防';
      case DeviceType.SENSOR:
        return '传感';
      case DeviceType.SOCKET:
        return '插座';
      case DeviceType.FAN:
        return '风扇';
      case DeviceType.LOCK:
        return '门锁';
      default:
        return '设备';
    }
  }
}

export class RoomInfo {
  roomId: string = '';
  roomName: string = '';
  familyId: string = '';
  deviceCount: number = 0;
  devices: DeviceInfo[] = [];

  constructor(id: string, name: string) {
    this.roomId = id;
    this.roomName = name;
  }
}

export class FamilyInfo {
  familyId: string = '';
  familyName: string = '';
  address: string = '';
  memberCount: number = 1;
  deviceCount: number = 0;
  isCurrent: boolean = false;

  constructor(id: string, name: string, address: string) {
    this.familyId = id;
    this.familyName = name;
    this.address = address;
  }
}

export class SceneAction {
  actionId: string = '';
  deviceId: string = '';
  deviceName: string = '';
  actionType: string = '';
  value: number = 0;
  delayMs: number = 0;

  constructor(id: string, deviceId: string, name: string, type: string, value: number) {
    this.actionId = id;
    this.deviceId = deviceId;
    this.deviceName = name;
    this.actionType = type;
    this.value = value;
  }
}

export class SceneInfo {
  sceneId: string = '';
  sceneName: string = '';
  description: string = '';
  icon: string = '⚡';
  active: boolean = false;
  deviceCount: number = 0;
  actions: SceneAction[] = [];
  trigger: string = '手动触发';
  createdAt: string = '';

  constructor(id: string, name: string, desc: string, icon: string, count: number) {
    this.sceneId = id;
    this.sceneName = name;
    this.description = desc;
    this.icon = icon;
    this.deviceCount = count;
    this.createdAt = new Date().toLocaleDateString();
  }
}

export class LinkageRule {
  ruleId: string = '';
  ruleName: string = '';
  triggerDevice: string = '';
  triggerCondition: string = '';
  targetDevice: string = '';
  targetAction: string = '';
  enabled: boolean = true;

  constructor(id: string, name: string, trigger: string, condition: string, target: string, action: string) {
    this.ruleId = id;
    this.ruleName = name;
    this.triggerDevice = trigger;
    this.triggerCondition = condition;
    this.targetDevice = target;
    this.targetAction = action;
  }
}

export class LinkQuality {
  linkName: string = '';
  bandwidth: number = 0;
  latency: number = 0;
  lossRate: number = 0;
  power: number = 0;
  score: number = 0;
  active: boolean = false;

  constructor(name: string) {
    this.linkName = name;
  }
}

export class LogEntry {
  logId: number = 0;
  time: string = '';
  level: string = '';
  message: string = '';
  category: string = '';

  constructor(logId: number, level: string, message: string, category: string = '系统') {
    this.logId = logId;
    this.time = new Date().toLocaleTimeString();
    this.level = level;
    this.message = message;
    this.category = category;
  }
}

export class NotificationInfo {
  notificationId: string = '';
  title: string = '';
  content: string = '';
  type: NotificationType = NotificationType.SYSTEM;
  isRead: boolean = false;
  time: string = '';

  constructor(id: string, title: string, content: string, type: NotificationType) {
    this.notificationId = id;
    this.title = title;
    this.content = content;
    this.type = type;
    this.time = new Date().toLocaleString();
  }
}

export class ShareRecord {
  shareId: string = '';
  deviceId: string = '';
  deviceName: string = '';
  friendName: string = '';
  friendPhone: string = '';
  permission: string = '控制';
  time: string = '';

  constructor(id: string, deviceId: string, deviceName: string, friend: string, phone: string) {
    this.shareId = id;
    this.deviceId = deviceId;
    this.deviceName = deviceName;
    this.friendName = friend;
    this.friendPhone = phone;
    this.time = new Date().toLocaleDateString();
  }
}

export class BindRecord {
  bindId: string = '';
  deviceName: string = '';
  connectType: ConnectType = ConnectType.WIFI;
  scanMs: number = 0;
  bindMs: number = 0;
  totalMs: number = 0;
  success: boolean = true;
  time: string = '';

  constructor(id: string, name: string, type: ConnectType) {
    this.bindId = id;
    this.deviceName = name;
    this.connectType = type;
    this.time = new Date().toLocaleString();
  }
}

export class DiscoveredDevice {
  deviceId: string = '';
  deviceName: string = '';
  deviceType: DeviceType = DeviceType.LIGHT;
  connectType: ConnectType = ConnectType.WIFI;
  rssi: number = -60;
  mac: string = '';
  bindable: boolean = true;

  constructor(id: string, name: string, type: DeviceType, connect: ConnectType, rssi: number) {
    this.deviceId = id;
    this.deviceName = name;
    this.deviceType = type;
    this.connectType = connect;
    this.rssi = rssi;
    this.mac = 'AC:1F:6D:' + id.slice(-5).toUpperCase();
  }
}

export class LatencySample {
  sampleId: number = 0;
  deviceName: string = '';
  latencyMs: number = 0;
  linkType: string = '';
  protocol: string = '';
  time: string = '';

  constructor(id: number, name: string, latency: number, link: string, protocol: string) {
    this.sampleId = id;
    this.deviceName = name;
    this.latencyMs = latency;
    this.linkType = link;
    this.protocol = protocol;
    this.time = new Date().toLocaleTimeString();
  }
}

/**
 * ===================== 实验模块数据模型 =====================
 * 对应论文 3.3 / 4.3 / 5.3 节的五个实验
 */

export enum ExperimentStatus {
  IDLE = 0,
  RUNNING = 1,
  COMPLETED = 2,
  STOPPED = 3
}

/** 实验配置：参与设备、重复次数、子模式、多选项与随机种子 */
export class ExperimentConfig {
  deviceIds: string[] = [];
  repeats: number = 100;
  mode: string = '';
  options: string[] = [];
  seed: number = 22;
  /** 实验参数取值，与 ExperimentInfo.paramsFor(mode) 的顺序一一对应 */
  paramValues: number[] = [];

  copy(): ExperimentConfig {
    let c: ExperimentConfig = new ExperimentConfig();
    c.deviceIds = this.deviceIds.slice();
    c.repeats = this.repeats;
    c.mode = this.mode;
    c.options = this.options.slice();
    c.seed = this.seed;
    c.paramValues = this.paramValues.slice();
    return c;
  }

  /** 从 JSON 还原（用于把配置传给实验子线程） */
  static fromJson(text: string): ExperimentConfig {
    try {
      let c: ExperimentConfig = JSON.parse(text) as ExperimentConfig;
      if (c === null || c === undefined) {
        return new ExperimentConfig();
      }
      if (c.options === undefined || c.options === null) {
        c.options = [];
      }
      if (c.deviceIds === undefined || c.deviceIds === null) {
        c.deviceIds = [];
      }
      if (c.paramValues === undefined || c.paramValues === null) {
        c.paramValues = [];
      }
      return c;
    } catch (e) {
      return new ExperimentConfig();
    }
  }
}

/**
 * 实验参数规格：来自论文实验设置的可配置项，默认值即论文取值（模拟数据）
 */
export class ExperimentParam {
  key: string = '';
  label: string = '';
  unit: string = '';
  min: number = 0;
  max: number = 100;
  step: number = 1;
  defaultValue: number = 0;
  /** 非空表示枚举选项，参数值为选项下标 */
  choices: string[] = [];
  /** 论文依据或含义说明 */
  description: string = '';

  constructor(key: string, label: string, unit: string, min: number, max: number, step: number,
    defaultValue: number, description: string, choices: string[] = []) {
    this.key = key;
    this.label = label;
    this.unit = unit;
    this.min = min;
    this.max = max;
    this.step = step;
    this.defaultValue = defaultValue;
    this.description = description;
    this.choices = choices;
  }

  /** 参数值的显示文本 */
  display(value: number): string {
    if (this.choices.length > 0) {
      let idx: number = Math.round(value);
      return idx >= 0 && idx < this.choices.length ? this.choices[idx] : '';
    }
    let digits: number = this.step >= 1 ? 0 : (this.step >= 0.1 ? 1 : (this.step >= 0.01 ? 2 : 3));
    let v: number = Math.round(value * Math.pow(10, digits)) / Math.pow(10, digits);
    return `${v}${this.unit === '' ? '' : ' ' + this.unit}`;
  }
}

/** 实验定义（静态，来源于论文） */
export class ExperimentInfo {
  experimentId: string = '';
  title: string = '';
  chapter: string = '';
  icon: string = '';
  objective: string = '';
  method: string = '';
  reference: string = '';
  metricNames: string[] = [];
  modes: string[] = [];
  /** 每种模式对应的可多选项（无模式时仅一组） */
  optionGroups: string[][] = [];
  /** 每种模式下重复次数的默认值与含义（无模式时仅一项） */
  defaultRepeats: number[] = [];
  repeatLabels: string[] = [];
  /** 每种模式对应的实验参数规格（无模式时仅一组） */
  paramGroups: ExperimentParam[][] = [];
  /** 本实验在论文中对应的表格与图（用于数据报告的总览与任务说明） */
  paperTables: string[] = [];
  paperFigures: string[] = [];
  /** 论文中与实验结果对应的结论所在章节 */
  paperSections: string[] = [];
  /** 按子实验区分的论文对应表 / 图 / 章节（与 modes 顺序一致；为空时使用上面的整体清单） */
  paperTablesByMode: string[][] = [];
  paperFiguresByMode: string[][] = [];
  paperSectionsByMode: string[][] = [];
  hasSeed: boolean = true;

  constructor(id: string, title: string, chapter: string, icon: string) {
    this.experimentId = id;
    this.title = title;
    this.chapter = chapter;
    this.icon = icon;
  }

  modeIndex(mode: string): number {
    let idx: number = this.modes.indexOf(mode);
    return idx < 0 ? 0 : idx;
  }

  optionsFor(mode: string): string[] {
    return this.optionGroups.length === 0 ? [] : this.optionGroups[this.modeIndex(mode)];
  }

  paramsFor(mode: string): ExperimentParam[] {
    return this.paramGroups.length === 0 ? [] : this.paramGroups[this.modeIndex(mode)];
  }

  /** 论文默认参数值 */
  defaultParamValues(mode: string): number[] {
    let values: number[] = [];
    let params: ExperimentParam[] = this.paramsFor(mode);
    for (let i: number = 0; i < params.length; i++) {
      values.push(params[i].defaultValue);
    }
    return values;
  }

  defaultRepeatsFor(mode: string): number {
    return this.defaultRepeats.length === 0 ? 100 : this.defaultRepeats[this.modeIndex(mode)];
  }

  repeatLabelFor(mode: string): string {
    return this.repeatLabels.length === 0 ? '重复次数' : this.repeatLabels[this.modeIndex(mode)];
  }
}

/** 单条实验样本（用于绘图与导出） */
export class ExperimentSample {
  group: string = '';
  index: number = 0;
  value: number = 0;
  extra: string = '';

  constructor(group: string, index: number, value: number, extra: string = '') {
    this.group = group;
    this.index = index;
    this.value = value;
    this.extra = extra;
  }
}

/** 结果表格中的一行 */
export class ExperimentMetric {
  group: string = '';
  cells: string[] = [];

  constructor(group: string, cells: string[]) {
    this.group = group;
    this.cells = cells.slice();
  }
}

/** 论文表格复现：与论文中某张表行列一致的结果表 */
export class ReportTable {
  title: string = '';
  columns: string[] = [];
  rows: string[][] = [];
  note: string = '';
}

/** 图表中的一个数据系列 */
export class ReportSeries {
  name: string = '';
  xs: number[] = [];
  ys: number[] = [];
  /** 可选的误差 / 第二组数值（如标准差） */
  errors: number[] = [];
}

/** 论文图复现：图表类型、坐标轴与数据系列 */
export class ReportFigure {
  title: string = '';
  chartType: string = '';
  xLabel: string = '';
  yLabel: string = '';
  /** 类别轴（柱状图）：非空时各系列的 ys 与类别一一对应，xs 不使用 */
  categories: string[] = [];
  series: ReportSeries[] = [];
  note: string = '';
}

/** 带数字的结论要点，ref 为论文中的位置 */
export class ReportItem {
  text: string = '';
  ref: string = '';

  constructor(ref: string, text: string) {
    this.ref = ref;
    this.text = text;
  }
}

/** 本次结果与论文原值的对照 */
export class ReportCompare {
  item: string = '';
  paper: string = '';
  measured: string = '';

  constructor(item: string, paper: string, measured: string) {
    this.item = item;
    this.paper = paper;
    this.measured = measured;
  }
}

/** 实验运行结果 */
export class ExperimentResult {
  status: string = 'completed';
  durationMs: number = 0;
  columns: string[] = [];
  metrics: ExperimentMetric[] = [];
  samples: ExperimentSample[] = [];
  summary: string[] = [];
  /** 原始样本：每个序列的标签与逐次测量值（用于明细查看与 CSV 导出） */
  rawLabels: string[] = [];
  rawSamples: number[][] = [];
  /** 本次运行实际生效的配置（逐行文本） */
  configLines: string[] = [];
  /** 论文数据报告所需的 结构化内容 */
  tables: ReportTable[] = [];
  figures: ReportFigure[] = [];
  conclusions: ReportItem[] = [];
  comparisons: ReportCompare[] = [];
  /** 需要在论文中说明的口径差异 / 注意事项 */
  notes: string[] = [];

  static fromJson(text: string): ExperimentResult {
    if (text === '') {
      return new ExperimentResult();
    }
    try {
      let r: ExperimentResult = JSON.parse(text) as ExperimentResult;
      if (r === null || r === undefined) {
        return new ExperimentResult();
      }
      if (r.columns === undefined || r.columns === null) {
        r.columns = [];
      }
      if (r.metrics === undefined || r.metrics === null) {
        r.metrics = [];
      }
      if (r.samples === undefined || r.samples === null) {
        r.samples = [];
      }
      if (r.summary === undefined || r.summary === null) {
        r.summary = [];
      }
      if (r.rawLabels === undefined || r.rawLabels === null) {
        r.rawLabels = [];
      }
      if (r.rawSamples === undefined || r.rawSamples === null) {
        r.rawSamples = [];
      }
      if (r.configLines === undefined || r.configLines === null) {
        r.configLines = [];
      }
      if (r.tables === undefined || r.tables === null) {
        r.tables = [];
      }
      if (r.figures === undefined || r.figures === null) {
        r.figures = [];
      }
      if (r.conclusions === undefined || r.conclusions === null) {
        r.conclusions = [];
      }
      if (r.comparisons === undefined || r.comparisons === null) {
        r.comparisons = [];
      }
      if (r.notes === undefined || r.notes === null) {
        r.notes = [];
      }
      return r;
    } catch (e) {
      return new ExperimentResult();
    }
  }
}

/** 实验运行记录（持久化到数据库） */
export class ExperimentRecord {
  recordId: string = '';
  experimentId: string = '';
  title: string = '';
  status: ExperimentStatus = ExperimentStatus.COMPLETED;
  startedAt: string = '';
  durationMs: number = 0;
  configJson: string = '';
  resultJson: string = '';
  logText: string = '';

  config(): ExperimentConfig {
    if (this.configJson === '') {
      return new ExperimentConfig();
    }
    try {
      let c: ExperimentConfig = JSON.parse(this.configJson) as ExperimentConfig;
      if (c === null || c === undefined) {
        return new ExperimentConfig();
      }
      if (c.deviceIds === undefined || c.deviceIds === null) {
        c.deviceIds = [];
      }
      if (c.options === undefined || c.options === null) {
        c.options = [];
      }
      return c;
    } catch (e) {
      return new ExperimentConfig();
    }
  }

  result(): ExperimentResult {
    return ExperimentResult.fromJson(this.resultJson);
  }
}
