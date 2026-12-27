import { DatabaseManager } from '../../database/DatabaseManager';
import {
  DeviceInfo, DeviceType, ConnectType, RoomInfo, NotificationType,
  ShareRecord, BindRecord, DiscoveredDevice, LatencySample
} from '../../model/Models';
import { BEHAVIOR_PREDICTOR, Prediction } from '../../util/BehaviorPredictor';
import { DEVICE_DISCOVERY } from '../../util/DeviceDiscovery';
import { DEVICE_CONTROLLER } from '../../util/DeviceController';
import { nextId } from '../../util/IdGenerator';

import { FamilyStore } from '../family/FamilyStore';
import { LogStore } from '../system/LogStore';
import { SystemStore } from '../system/SystemStore';
import { LinkStore } from '../monitor/LinkStore';

/**
 * 设备被重命名 / 删除时，由场景仓库注册的联动清理回调
 */
export interface DeviceCleanupHandler {
  onDeviceRemoved(deviceId: string): void;
  onDeviceRenamed(deviceId: string, name: string): void;
}

/**
 * 设备仓库：设备增删改查、控制、发现、绑定、分享
 */
@ObservedV2
export class DeviceStore {
  @Trace discovered: DiscoveredDevice[] = [];
  @Trace bindRecords: BindRecord[] = [];
  @Trace shares: ShareRecord[] = [];
  @Trace latencySamples: LatencySample[] = [];
  @Trace prediction: string = '样本不足';

  private familyStore: FamilyStore;
  private logStore: LogStore;
  private systemStore: SystemStore;
  private linkStore: LinkStore | null = null;
  private cleanupHandler: DeviceCleanupHandler | null = null;
  private sampleId: number = 0;

  constructor(familyStore: FamilyStore, logStore: LogStore, systemStore: SystemStore) {
    this.familyStore = familyStore;
    this.logStore = logStore;
    this.systemStore = systemStore;
    this.initDevices();
  }

  setLinkStore(linkStore: LinkStore): void {
    this.linkStore = linkStore;
  }

  setCleanupHandler(handler: DeviceCleanupHandler): void {
    this.cleanupHandler = handler;
  }

  private initDevices(): void {
    let living: RoomInfo | null = this.familyStore.findRoom('r1');
    let bedroom: RoomInfo | null = this.familyStore.findRoom('r2');
    let study: RoomInfo | null = this.familyStore.findRoom('r3');
    if (living !== null) {
      living.devices.push(new DeviceInfo('d1', '客厅主灯', '客厅', DeviceType.LIGHT));
      living.devices.push(new DeviceInfo('d2', '客厅空调', '客厅', DeviceType.AC));
      living.devices.push(new DeviceInfo('d3', '客厅窗帘', '客厅', DeviceType.CURTAIN));
      living.devices.push(new DeviceInfo('d4', '安防摄像头', '客厅', DeviceType.CAMERA));
      living.devices.push(new DeviceInfo('d10', '客厅插座', '客厅', DeviceType.SOCKET));
    }
    if (bedroom !== null) {
      bedroom.devices.push(new DeviceInfo('d5', '卧室台灯', '主卧', DeviceType.LIGHT));
      bedroom.devices.push(new DeviceInfo('d6', '卧室空调', '主卧', DeviceType.AC));
      bedroom.devices.push(new DeviceInfo('d7', '温湿度传感器', '主卧', DeviceType.SENSOR));
      bedroom.devices.push(new DeviceInfo('d11', '智能门锁', '主卧', DeviceType.LOCK));
    }
    if (study !== null) {
      study.devices.push(new DeviceInfo('d8', '书房灯带', '书房', DeviceType.LIGHT));
      study.devices.push(new DeviceInfo('d9', '书房风扇', '书房', DeviceType.FAN));
    }
    for (let i: number = 0; i < this.familyStore.rooms.length; i++) {
      let room: RoomInfo = this.familyStore.rooms[i];
      for (let j: number = 0; j < room.devices.length; j++) {
        room.devices[j].roomId = room.roomId;
        room.devices[j].familyId = room.familyId;
      }
    }
    this.familyStore.rooms = this.familyStore.rooms.slice();
  }

  // ============================ 查 ============================

  allDevices(): DeviceInfo[] {
    let result: DeviceInfo[] = [];
    let rooms: RoomInfo[] = this.familyStore.rooms;
    for (let i: number = 0; i < rooms.length; i++) {
      for (let j: number = 0; j < rooms[i].devices.length; j++) {
        result.push(rooms[i].devices[j]);
      }
    }
    return result;
  }

  /**
   * 当前家庭下的全部设备
   */
  currentDevices(): DeviceInfo[] {
    let result: DeviceInfo[] = [];
    let rooms: RoomInfo[] = this.familyStore.currentRooms();
    for (let i: number = 0; i < rooms.length; i++) {
      for (let j: number = 0; j < rooms[i].devices.length; j++) {
        result.push(rooms[i].devices[j]);
      }
    }
    return result;
  }

  findDevice(id: string): DeviceInfo | null {
    let rooms: RoomInfo[] = this.familyStore.rooms;
    for (let i: number = 0; i < rooms.length; i++) {
      let devices: DeviceInfo[] = rooms[i].devices;
      for (let j: number = 0; j < devices.length; j++) {
        if (devices[j].deviceId === id) {
          return devices[j];
        }
      }
    }
    return null;
  }

  findDiscovered(id: string): DiscoveredDevice | null {
    for (let i: number = 0; i < this.discovered.length; i++) {
      if (this.discovered[i].deviceId === id) {
        return this.discovered[i];
      }
    }
    return null;
  }

  findShare(shareId: string): ShareRecord | null {
    for (let i: number = 0; i < this.shares.length; i++) {
      if (this.shares[i].shareId === shareId) {
        return this.shares[i];
      }
    }
    return null;
  }

  sharesOf(deviceId: string): ShareRecord[] {
    let result: ShareRecord[] = [];
    for (let i: number = 0; i < this.shares.length; i++) {
      if (this.shares[i].deviceId === deviceId) {
        result.push(this.shares[i]);
      }
    }
    return result;
  }

  // ============================ 设备：增 / 改 / 删 ============================

  /**
   * 手动添加设备到指定房间
   */
  addDevice(name: string, type: DeviceType, connectType: ConnectType, roomId: string): DeviceInfo | null {
    let room: RoomInfo | null = this.familyStore.findRoom(roomId);
    if (room === null) {
      return null;
    }
    let device: DeviceInfo = new DeviceInfo(nextId('d', this.deviceIds()), name, room.roomName, type);
    device.roomId = room.roomId;
    device.familyId = room.familyId;
    device.connectType = connectType;
    device.linkType = connectType === ConnectType.BLUETOOTH ? '蓝牙备用' : '5GHz Wi-Fi';
    room.devices.push(device);
    DatabaseManager.insertDevice(device);
    this.logStore.add('success', `已添加设备 ${name} 至 ${room.roomName}`, '设备');
    this.systemStore.addNotification('设备添加成功', `${name} 已添加至 ${room.roomName}`, NotificationType.DEVICE);
    this.refresh();
    return device;
  }

  /**
   * 重命名设备，并同步场景动作中的设备名
   */
  renameDevice(deviceId: string, name: string): boolean {
    let device: DeviceInfo | null = this.findDevice(deviceId);
    if (device === null || name.length === 0) {
      return false;
    }
    device.deviceName = name;
    DatabaseManager.updateDevice(device);
    if (this.cleanupHandler !== null) {
      this.cleanupHandler.onDeviceRenamed(deviceId, name);
    }
    this.logStore.add('info', `设备已重命名为 ${name}`, '设备');
    this.refresh();
    return true;
  }

  updateFirmware(deviceId: string, version: string): boolean {
    let device: DeviceInfo | null = this.findDevice(deviceId);
    if (device === null) {
      return false;
    }
    device.firmwareVersion = version;
    DatabaseManager.updateDevice(device);
    this.logStore.add('info', `${device.deviceName} 固件升级至 ${version}`, '设备');
    this.refresh();
    return true;
  }

  /**
   * 删除设备：同时移除其分享记录与场景中引用它的动作
   */
  removeDevice(deviceId: string): boolean {
    let rooms: RoomInfo[] = this.familyStore.rooms;
    for (let i: number = 0; i < rooms.length; i++) {
      let devices: DeviceInfo[] = rooms[i].devices;
      for (let j: number = 0; j < devices.length; j++) {
        if (devices[j].deviceId === deviceId) {
          let name: string = devices[j].deviceName;
          devices.splice(j, 1);
          DatabaseManager.deleteDevice(deviceId);
          DatabaseManager.deleteSharesByDevice(deviceId);
          this.shares = this.shares.filter((s: ShareRecord) => s.deviceId !== deviceId);
          if (this.cleanupHandler !== null) {
            this.cleanupHandler.onDeviceRemoved(deviceId);
          }
          this.logStore.add('warn', `已删除设备 ${name}`, '设备');
          this.refresh();
          return true;
        }
      }
    }
    return false;
  }

  // ============================ 控制 ============================

  toggleDevice(device: DeviceInfo): void {
    device.isOn = !device.isOn;
    BEHAVIOR_PREDICTOR.record(device.deviceType);
    let p: Prediction = BEHAVIOR_PREDICTOR.predict();
    this.prediction = p.canPreExecute ?
      `已预测下一步操作，置信度 ${(p.confidence * 100).toFixed(0)}%` :
      (p.confidence > 0 ? `预测置信度 ${(p.confidence * 100).toFixed(0)}%，暂不预执行` : '样本不足');
    let link: string = this.activeLink();
    this.sendControl(device, device.isOn ? '开启' : '关闭', device.isOn ? 1 : 0);
    DatabaseManager.updateDevice(device);
    this.logStore.add('info', `${device.deviceName} 已${device.isOn ? '开启' : '关闭'}，经 ${link} 下发`, '设备');
    this.refresh();
  }

  updateBrightness(device: DeviceInfo, value: number): void {
    device.brightness = value;
    this.sendControl(device, '调节', value);
    DatabaseManager.updateDevice(device);
    this.logStore.add('info', `${device.deviceName} 亮度调至 ${value}%`, '设备');
    this.refresh();
  }

  updateTemperature(device: DeviceInfo, value: number): void {
    device.temperature = value;
    this.sendControl(device, '温控', value);
    DatabaseManager.updateDevice(device);
    this.logStore.add('info', `${device.deviceName} 温度设为 ${value}℃`, '设备');
    this.refresh();
  }

  sendControl(device: DeviceInfo, command: string, value: number): void {
    let link: string = this.activeLink();
    let result = DEVICE_CONTROLLER.send(device, command, value, link);
    this.sampleId++;
    let sample: LatencySample = new LatencySample(this.sampleId, device.deviceName,
      result.latencyMs, link, result.protocol);
    let list: LatencySample[] = this.latencySamples;
    list.push(sample);
    if (list.length > 100) {
      list.shift();
    }
    this.latencySamples = list.slice();
    device.latencyMs = result.latencyMs;
    this.logStore.add('success', `${device.deviceName} ${result.command}，时延 ${result.latencyMs}ms`, '设备');
  }

  activeLink(): string {
    if (this.linkStore !== null) {
      return (this.linkStore as LinkStore).activeLink;
    }
    return '5GHz Wi-Fi';
  }

  averageLatency(): number {
    if (this.latencySamples.length === 0) {
      return 4.5;
    }
    let total: number = 0;
    for (let i: number = 0; i < this.latencySamples.length; i++) {
      total += this.latencySamples[i].latencyMs;
    }
    return Math.round(total / this.latencySamples.length * 10) / 10;
  }

  clearLatencySamples(): void {
    this.latencySamples = [];
  }

  // ============================ 分配 ============================

  assignDevice(deviceId: string, roomId: string): boolean {
    let target: RoomInfo | null = this.familyStore.findRoom(roomId);
    let device: DeviceInfo | null = this.findDevice(deviceId);
    if (target === null || device === null) {
      return false;
    }
    let source: RoomInfo | null = this.familyStore.findRoom(device.roomId);
    if (source !== null && source.roomId !== roomId) {
      source.devices = source.devices.filter((d: DeviceInfo) => d.deviceId !== deviceId);
      target.devices.push(device);
    }
    device.roomId = roomId;
    device.roomName = target.roomName;
    device.familyId = target.familyId;
    DatabaseManager.updateDevice(device);
    this.logStore.add('success', `${device.deviceName} 已分配至 ${target.roomName}`, '设备');
    this.refresh();
    return true;
  }

  // ============================ 发现与绑定 ============================

  scan(mode: ConnectType): number {
    let result = DEVICE_DISCOVERY.scan(mode);
    this.discovered = result.devices;
    this.logStore.add('success',
      `扫描完成：发现 ${result.devices.length} 台，耗时 ${result.scanDurationMs}ms`, '添加设备');
    return result.scanDurationMs;
  }

  clearDiscovered(): void {
    this.discovered = [];
  }

  bind(device: DiscoveredDevice, roomId: string, scanMs: number, bindMs: number): DeviceInfo | null {
    let room: RoomInfo | null = this.familyStore.findRoom(roomId);
    if (room === null) {
      return null;
    }
    let record: BindRecord = new BindRecord(nextId('b', this.bindIds()), device.deviceName, device.connectType);
    record.scanMs = scanMs;
    record.bindMs = bindMs;
    record.totalMs = scanMs + bindMs;
    let records: BindRecord[] = this.bindRecords;
    records.push(record);
    this.bindRecords = records.slice();
    DatabaseManager.insertBindRecord(record);

    let newDevice: DeviceInfo = new DeviceInfo(nextId('d', this.deviceIds()), device.deviceName,
      room.roomName, device.deviceType);
    newDevice.connectType = device.connectType;
    newDevice.roomId = room.roomId;
    newDevice.familyId = room.familyId;
    newDevice.linkType = device.connectType === ConnectType.BLUETOOTH ? '蓝牙备用' : '5GHz Wi-Fi';
    newDevice.signalStrength = Math.max(0, 100 + device.rssi);
    room.devices.push(newDevice);
    DatabaseManager.insertDevice(newDevice);
    this.logStore.add('success', `${device.deviceName} 绑定成功，耗时 ${record.totalMs}ms`, '添加设备');
    this.systemStore.addNotification('设备添加成功',
      `${device.deviceName} 已添加，总耗时 ${record.totalMs}ms`, NotificationType.DEVICE);
    this.refresh();
    return newDevice;
  }

  removeBindRecord(bindId: string): void {
    this.bindRecords = this.bindRecords.filter((r: BindRecord) => r.bindId !== bindId);
    DatabaseManager.deleteBindRecord(bindId);
  }

  clearBindRecords(): void {
    for (let i: number = 0; i < this.bindRecords.length; i++) {
      DatabaseManager.deleteBindRecord(this.bindRecords[i].bindId);
    }
    this.bindRecords = [];
  }

  // ============================ 分享 ============================

  shareDevice(device: DeviceInfo, friendName: string, friendPhone: string): ShareRecord {
    let record: ShareRecord = new ShareRecord(nextId('sh', this.shareIds()), device.deviceId,
      device.deviceName, friendName, friendPhone);
    let list: ShareRecord[] = this.shares;
    list.push(record);
    this.shares = list.slice();
    DatabaseManager.insertShare(record);
    device.shared = true;
    DatabaseManager.updateDevice(device);
    this.logStore.add('success', `${device.deviceName} 已分享给 ${friendName}`, '分享');
    this.refresh();
    return record;
  }

  updateSharePermission(shareId: string, permission: string): boolean {
    let record: ShareRecord | null = this.findShare(shareId);
    if (record === null) {
      return false;
    }
    record.permission = permission;
    DatabaseManager.insertShare(record);
    this.shares = this.shares.slice();
    this.logStore.add('info', `${record.deviceName} 对 ${record.friendName} 的权限改为 ${permission}`, '分享');
    return true;
  }

  removeShare(shareId: string): void {
    let record: ShareRecord | null = this.findShare(shareId);
    if (record === null) {
      return;
    }
    this.shares = this.shares.filter((s: ShareRecord) => s.shareId !== shareId);
    DatabaseManager.deleteShare(shareId);
    if (this.sharesOf(record.deviceId).length === 0) {
      let device: DeviceInfo | null = this.findDevice(record.deviceId);
      if (device !== null) {
        device.shared = false;
        DatabaseManager.updateDevice(device);
      }
    }
    this.logStore.add('info', `已取消 ${record.deviceName} 对 ${record.friendName} 的分享`, '分享');
    this.refresh();
  }

  // ============================ 内部 ============================

  private deviceIds(): string[] {
    let ids: string[] = [];
    let devices: DeviceInfo[] = this.allDevices();
    for (let i: number = 0; i < devices.length; i++) {
      ids.push(devices[i].deviceId);
    }
    return ids;
  }

  private bindIds(): string[] {
    let ids: string[] = [];
    for (let i: number = 0; i < this.bindRecords.length; i++) {
      ids.push(this.bindRecords[i].bindId);
    }
    return ids;
  }

  private shareIds(): string[] {
    let ids: string[] = [];
    for (let i: number = 0; i < this.shares.length; i++) {
      ids.push(this.shares[i].shareId);
    }
    return ids;
  }

  /**
   * 刷新派生计数并触发界面更新与持久化
   */
  refresh(): void {
    this.familyStore.syncDeviceCounts();
    this.familyStore.rooms = this.familyStore.rooms.slice();
    DatabaseManager.markDirty();
  }

  applySnapshot(shares: ShareRecord[], bindRecords: BindRecord[]): void {
    this.shares = shares;
    this.bindRecords = bindRecords;
  }
}
