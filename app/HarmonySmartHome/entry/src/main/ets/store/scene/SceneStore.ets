import { DatabaseManager } from '../../database/DatabaseManager';
import { DeviceInfo, SceneInfo, SceneAction, LinkageRule, NotificationType } from '../../model/Models';
import { nextId } from '../../util/IdGenerator';

import { DeviceCleanupHandler, DeviceStore } from '../device/DeviceStore';
import { LogStore } from '../system/LogStore';
import { SystemStore } from '../system/SystemStore';

/**
 * 场景仓库：场景、场景动作与联动规则的增删改查
 */
@ObservedV2
export class SceneStore implements DeviceCleanupHandler {
  @Trace scenes: SceneInfo[] = [];
  @Trace rules: LinkageRule[] = [];

  private deviceStore: DeviceStore;
  private logStore: LogStore;
  private systemStore: SystemStore;

  constructor(deviceStore: DeviceStore, logStore: LogStore, systemStore: SystemStore) {
    this.deviceStore = deviceStore;
    this.logStore = logStore;
    this.systemStore = systemStore;
    this.init();
  }

  init(): void {
    let away: SceneInfo = new SceneInfo('s1', '离家模式', '关闭全部设备并启动安防', '🏠', 3);
    away.actions.push(new SceneAction('a1', 'd1', '客厅主灯', '关闭', 0));
    away.actions.push(new SceneAction('a2', 'd2', '客厅空调', '关闭', 0));
    away.actions.push(new SceneAction('a3', 'd4', '安防摄像头', '开启', 1));
    let movie: SceneInfo = new SceneInfo('s2', '观影模式', '灯光调暗、窗帘关闭', '🎬', 2);
    movie.actions.push(new SceneAction('a4', 'd1', '客厅主灯', '调暗', 20));
    movie.actions.push(new SceneAction('a5', 'd3', '客厅窗帘', '关闭', 0));
    let sleep: SceneInfo = new SceneInfo('s3', '睡眠模式', '关闭主灯、空调进入睡眠', '🌙', 2);
    sleep.actions.push(new SceneAction('a6', 'd5', '卧室台灯', '关闭', 0));
    sleep.actions.push(new SceneAction('a7', 'd6', '卧室空调', '睡眠', 26));
    let morning: SceneInfo = new SceneInfo('s4', '晨起模式', '窗帘打开、灯光渐亮', '🌅', 1);
    morning.actions.push(new SceneAction('a8', 'd3', '客厅窗帘', '打开', 100));
    this.scenes = [away, movie, sleep, morning];

    this.rules = [
      new LinkageRule('rule1', '天黑自动开灯', '照度传感器', '低于 30 lux', '客厅主灯', '开启'),
      new LinkageRule('rule2', '离家自动布防', '智能门锁', '上锁', '安防摄像头', '开启'),
      new LinkageRule('rule3', '高温自动制冷', '温湿度传感器', '高于 28℃', '客厅空调', '制冷 24℃')
    ];
  }

  // ============================ 场景：查 ============================

  findScene(id: string): SceneInfo | null {
    for (let i: number = 0; i < this.scenes.length; i++) {
      if (this.scenes[i].sceneId === id) {
        return this.scenes[i];
      }
    }
    return null;
  }

  findAction(sceneId: string, actionId: string): SceneAction | null {
    let scene: SceneInfo | null = this.findScene(sceneId);
    if (scene === null) {
      return null;
    }
    for (let i: number = 0; i < scene.actions.length; i++) {
      if (scene.actions[i].actionId === actionId) {
        return scene.actions[i];
      }
    }
    return null;
  }

  // ============================ 场景：增 / 改 / 删 ============================

  addScene(name: string, desc: string, icon: string): SceneInfo {
    let scene: SceneInfo = new SceneInfo(nextId('s', this.sceneIds()), name, desc, icon, 0);
    let list: SceneInfo[] = this.scenes;
    list.push(scene);
    this.scenes = list.slice();
    DatabaseManager.insertScene(scene);
    this.logStore.add('success', `已创建场景 ${name}`, '场景');
    return scene;
  }

  updateScene(sceneId: string, name: string, desc: string, icon: string): boolean {
    let scene: SceneInfo | null = this.findScene(sceneId);
    if (scene === null) {
      return false;
    }
    scene.sceneName = name;
    scene.description = desc;
    scene.icon = icon;
    this.scenes = this.scenes.slice();
    DatabaseManager.updateScene(scene);
    this.logStore.add('info', `已修改场景 ${name}`, '场景');
    return true;
  }

  removeScene(sceneId: string): void {
    let scene: SceneInfo | null = this.findScene(sceneId);
    if (scene === null) {
      return;
    }
    this.scenes = this.scenes.filter((s: SceneInfo) => s.sceneId !== sceneId);
    DatabaseManager.deleteScene(sceneId);
    this.logStore.add('warn', `已删除场景 ${scene.sceneName}`, '场景');
  }

  toggleScene(scene: SceneInfo): void {
    scene.active = !scene.active;
    for (let i: number = 0; i < scene.actions.length; i++) {
      let action: SceneAction = scene.actions[i];
      let device: DeviceInfo | null = this.deviceStore.findDevice(action.deviceId);
      if (device !== null) {
        device.isOn = action.value > 0;
        device.brightness = action.value > 0 ? action.value : device.brightness;
        DatabaseManager.updateDevice(device);
      }
    }
    this.scenes = this.scenes.slice();
    DatabaseManager.updateScene(scene);
    this.deviceStore.refresh();
    this.logStore.add('info', `${scene.sceneName} 已${scene.active ? '启动' : '停止'}`, '场景');
    this.systemStore.addNotification('场景执行',
      `${scene.sceneName} 已${scene.active ? '启动' : '停止'}`, NotificationType.SCENE);
  }

  // ============================ 场景动作：增 / 改 / 删 ============================

  addAction(sceneId: string, deviceId: string, type: string, value: number): boolean {
    let scene: SceneInfo | null = this.findScene(sceneId);
    let device: DeviceInfo | null = this.deviceStore.findDevice(deviceId);
    if (scene === null) {
      return false;
    }
    let name: string = device !== null ? device.deviceName : '未知设备';
    let action: SceneAction = new SceneAction(nextId('a', this.actionIds()), deviceId, name, type, value);
    scene.actions.push(action);
    scene.deviceCount = scene.actions.length;
    this.scenes = this.scenes.slice();
    DatabaseManager.insertAction(sceneId, action);
    DatabaseManager.updateScene(scene);
    this.logStore.add('success', `${scene.sceneName} 添加动作：${name} ${type}`, '场景');
    return true;
  }

  updateAction(sceneId: string, actionId: string, type: string, value: number): boolean {
    let action: SceneAction | null = this.findAction(sceneId, actionId);
    if (action === null) {
      return false;
    }
    action.actionType = type;
    action.value = value;
    this.scenes = this.scenes.slice();
    DatabaseManager.insertAction(sceneId, action);
    this.logStore.add('info', `已修改动作：${action.deviceName} ${type} ${value}`, '场景');
    return true;
  }

  removeAction(sceneId: string, actionId: string): void {
    let scene: SceneInfo | null = this.findScene(sceneId);
    if (scene === null) {
      return;
    }
    scene.actions = scene.actions.filter((a: SceneAction) => a.actionId !== actionId);
    scene.deviceCount = scene.actions.length;
    this.scenes = this.scenes.slice();
    DatabaseManager.deleteAction(actionId);
    DatabaseManager.updateScene(scene);
    this.logStore.add('warn', `${scene.sceneName} 已移除一个动作`, '场景');
  }

  // ============================ 联动规则：增 / 改 / 删 ============================

  findRule(ruleId: string): LinkageRule | null {
    for (let i: number = 0; i < this.rules.length; i++) {
      if (this.rules[i].ruleId === ruleId) {
        return this.rules[i];
      }
    }
    return null;
  }

  addRule(name: string, trigger: string, condition: string, target: string, action: string): LinkageRule {
    let rule: LinkageRule = new LinkageRule(nextId('rule', this.ruleIds()), name, trigger, condition, target, action);
    let list: LinkageRule[] = this.rules;
    list.push(rule);
    this.rules = list.slice();
    DatabaseManager.insertRule(rule);
    this.logStore.add('success', `已创建联动规则 ${name}`, '联动');
    return rule;
  }

  updateRule(ruleId: string, name: string, trigger: string, condition: string, target: string,
    action: string): boolean {
    let rule: LinkageRule | null = this.findRule(ruleId);
    if (rule === null) {
      return false;
    }
    rule.ruleName = name;
    rule.triggerDevice = trigger;
    rule.triggerCondition = condition;
    rule.targetDevice = target;
    rule.targetAction = action;
    this.rules = this.rules.slice();
    DatabaseManager.updateRule(rule);
    this.logStore.add('info', `已修改联动规则 ${name}`, '联动');
    return true;
  }

  toggleRule(ruleId: string): void {
    let rule: LinkageRule | null = this.findRule(ruleId);
    if (rule === null) {
      return;
    }
    rule.enabled = !rule.enabled;
    this.rules = this.rules.slice();
    DatabaseManager.updateRule(rule);
  }

  removeRule(ruleId: string): void {
    let rule: LinkageRule | null = this.findRule(ruleId);
    if (rule === null) {
      return;
    }
    this.rules = this.rules.filter((r: LinkageRule) => r.ruleId !== ruleId);
    DatabaseManager.deleteRule(ruleId);
    this.logStore.add('warn', `已删除联动规则 ${rule.ruleName}`, '联动');
  }

  // ============================ 设备联动清理 ============================

  onDeviceRemoved(deviceId: string): void {
    for (let i: number = 0; i < this.scenes.length; i++) {
      let scene: SceneInfo = this.scenes[i];
      let before: number = scene.actions.length;
      let kept: SceneAction[] = [];
      for (let j: number = 0; j < scene.actions.length; j++) {
        if (scene.actions[j].deviceId === deviceId) {
          DatabaseManager.deleteAction(scene.actions[j].actionId);
        } else {
          kept.push(scene.actions[j]);
        }
      }
      if (kept.length !== before) {
        scene.actions = kept;
        scene.deviceCount = kept.length;
        DatabaseManager.updateScene(scene);
      }
    }
    this.scenes = this.scenes.slice();
  }

  onDeviceRenamed(deviceId: string, name: string): void {
    for (let i: number = 0; i < this.scenes.length; i++) {
      let scene: SceneInfo = this.scenes[i];
      for (let j: number = 0; j < scene.actions.length; j++) {
        if (scene.actions[j].deviceId === deviceId) {
          scene.actions[j].deviceName = name;
          DatabaseManager.insertAction(scene.sceneId, scene.actions[j]);
        }
      }
    }
    this.scenes = this.scenes.slice();
  }

  // ============================ 内部 ============================

  private sceneIds(): string[] {
    let ids: string[] = [];
    for (let i: number = 0; i < this.scenes.length; i++) {
      ids.push(this.scenes[i].sceneId);
    }
    return ids;
  }

  private actionIds(): string[] {
    let ids: string[] = [];
    for (let i: number = 0; i < this.scenes.length; i++) {
      for (let j: number = 0; j < this.scenes[i].actions.length; j++) {
        ids.push(this.scenes[i].actions[j].actionId);
      }
    }
    return ids;
  }

  private ruleIds(): string[] {
    let ids: string[] = [];
    for (let i: number = 0; i < this.rules.length; i++) {
      ids.push(this.rules[i].ruleId);
    }
    return ids;
  }

  applySnapshot(scenes: SceneInfo[], rules: LinkageRule[]): void {
    this.scenes = scenes;
    this.rules = rules;
  }
}
