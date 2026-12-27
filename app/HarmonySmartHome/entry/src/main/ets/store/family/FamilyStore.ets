import { DatabaseManager } from '../../database/DatabaseManager';
import { FamilyInfo, RoomInfo, DeviceInfo } from '../../model/Models';
import { nextId } from '../../util/IdGenerator';
import { LogStore } from '../system/LogStore';

/**
 * 家庭仓库：家庭与房间的增删改查
 */
@ObservedV2
export class FamilyStore {
  @Trace families: FamilyInfo[] = [];
  @Trace currentFamilyId: string = 'f1';
  @Trace rooms: RoomInfo[] = [];

  private logStore: LogStore;

  constructor(logStore: LogStore) {
    this.logStore = logStore;
    this.init();
  }

  init(): void {
    let home: FamilyInfo = new FamilyInfo('f1', '我的家', '上海市浦东新区');
    home.isCurrent = true;
    home.memberCount = 4;
    let parents: FamilyInfo = new FamilyInfo('f2', '父母家', '上海市徐汇区');
    parents.memberCount = 2;
    this.families = [home, parents];

    let living: RoomInfo = new RoomInfo('r1', '客厅');
    living.familyId = 'f1';
    let bedroom: RoomInfo = new RoomInfo('r2', '主卧');
    bedroom.familyId = 'f1';
    let study: RoomInfo = new RoomInfo('r3', '书房');
    study.familyId = 'f1';
    let parentsLiving: RoomInfo = new RoomInfo('r4', '父母客厅');
    parentsLiving.familyId = 'f2';
    this.rooms = [living, bedroom, study, parentsLiving];
  }

  // ============================ 查 ============================

  familyName(): string {
    let f: FamilyInfo | null = this.findFamily(this.currentFamilyId);
    return f !== null ? f.familyName : '我的家';
  }

  findFamily(familyId: string): FamilyInfo | null {
    for (let i: number = 0; i < this.families.length; i++) {
      if (this.families[i].familyId === familyId) {
        return this.families[i];
      }
    }
    return null;
  }

  findRoom(roomId: string): RoomInfo | null {
    for (let i: number = 0; i < this.rooms.length; i++) {
      if (this.rooms[i].roomId === roomId) {
        return this.rooms[i];
      }
    }
    return null;
  }

  currentRooms(): RoomInfo[] {
    let result: RoomInfo[] = [];
    for (let i: number = 0; i < this.rooms.length; i++) {
      if (this.rooms[i].familyId === this.currentFamilyId) {
        result.push(this.rooms[i]);
      }
    }
    return result;
  }

  roomName(roomId: string): string {
    let room: RoomInfo | null = this.findRoom(roomId);
    return room !== null ? room.roomName : '';
  }

  /**
   * 统计某家庭下的设备数量
   */
  deviceCountOf(familyId: string): number {
    let count: number = 0;
    for (let i: number = 0; i < this.rooms.length; i++) {
      if (this.rooms[i].familyId === familyId) {
        count += this.rooms[i].devices.length;
      }
    }
    return count;
  }

  // ============================ 家庭：增 / 改 / 删 ============================

  addFamily(name: string, address: string): FamilyInfo {
    let ids: string[] = this.familyIds();
    let family: FamilyInfo = new FamilyInfo(nextId('f', ids), name, address);
    let list: FamilyInfo[] = this.families;
    list.push(family);
    this.families = list.slice();
    DatabaseManager.insertFamily(family);
    this.logStore.add('success', `已创建家庭 ${name}`, '家庭');
    DatabaseManager.markDirty();
    return family;
  }

  updateFamily(familyId: string, name: string, address: string): boolean {
    let family: FamilyInfo | null = this.findFamily(familyId);
    if (family === null) {
      return false;
    }
    family.familyName = name;
    family.address = address;
    this.families = this.families.slice();
    DatabaseManager.updateFamily(family);
    this.logStore.add('info', `已修改家庭信息：${name}`, '家庭');
    return true;
  }

  /**
   * 删除家庭及其全部房间；当前家庭不可删除，需先切换到其他家庭
   */
  removeFamily(familyId: string): string {
    if (familyId === this.currentFamilyId) {
      return '不能删除当前家庭，请先切换到其他家庭';
    }
    let family: FamilyInfo | null = this.findFamily(familyId);
    if (family === null) {
      return '家庭不存在';
    }
    let keptRooms: RoomInfo[] = [];
    let removedRooms: RoomInfo[] = [];
    for (let i: number = 0; i < this.rooms.length; i++) {
      if (this.rooms[i].familyId === familyId) {
        removedRooms.push(this.rooms[i]);
      } else {
        keptRooms.push(this.rooms[i]);
      }
    }
    for (let i: number = 0; i < removedRooms.length; i++) {
      let devices: DeviceInfo[] = removedRooms[i].devices;
      for (let j: number = 0; j < devices.length; j++) {
        DatabaseManager.deleteDevice(devices[j].deviceId);
      }
      DatabaseManager.deleteRoom(removedRooms[i].roomId);
    }
    this.rooms = keptRooms;
    this.families = this.families.filter((f: FamilyInfo) => f.familyId !== familyId);
    DatabaseManager.deleteFamily(familyId);
    this.logStore.add('warn', `已删除家庭 ${family.familyName} 及其 ${removedRooms.length} 个房间`, '家庭');
    DatabaseManager.markDirty();
    return '';
  }

  switchFamily(familyId: string): void {
    this.currentFamilyId = familyId;
    let list: FamilyInfo[] = this.families;
    for (let i: number = 0; i < list.length; i++) {
      list[i].isCurrent = list[i].familyId === familyId;
    }
    this.families = list.slice();
    this.logStore.add('info', `已切换到家庭 ${this.familyName()}`, '家庭');
    DatabaseManager.markDirty();
  }

  // ============================ 房间：增 / 改 / 删 ============================

  addRoom(name: string): RoomInfo {
    let ids: string[] = this.roomIds();
    let room: RoomInfo = new RoomInfo(nextId('r', ids), name);
    room.familyId = this.currentFamilyId;
    let list: RoomInfo[] = this.rooms;
    list.push(room);
    this.rooms = list.slice();
    DatabaseManager.insertRoom(room);
    this.logStore.add('success', `已创建房间 ${name}`, '房间');
    DatabaseManager.markDirty();
    return room;
  }

  updateRoom(roomId: string, name: string): boolean {
    let room: RoomInfo | null = this.findRoom(roomId);
    if (room === null) {
      return false;
    }
    room.roomName = name;
    for (let i: number = 0; i < room.devices.length; i++) {
      room.devices[i].roomName = name;
      DatabaseManager.updateDevice(room.devices[i]);
    }
    this.rooms = this.rooms.slice();
    DatabaseManager.updateRoom(room);
    this.logStore.add('info', `已重命名房间为 ${name}`, '房间');
    DatabaseManager.markDirty();
    return true;
  }

  removeRoom(roomId: string): void {
    let room: RoomInfo | null = this.findRoom(roomId);
    if (room === null) {
      return;
    }
    for (let i: number = 0; i < room.devices.length; i++) {
      DatabaseManager.deleteDevice(room.devices[i].deviceId);
    }
    DatabaseManager.deleteRoom(roomId);
    this.rooms = this.rooms.filter((r: RoomInfo) => r.roomId !== roomId);
    this.logStore.add('warn', `已删除房间 ${room.roomName} 及其 ${room.devices.length} 台设备`, '房间');
    DatabaseManager.markDirty();
  }

  // ============================ 内部 ============================

  private familyIds(): string[] {
    let ids: string[] = [];
    for (let i: number = 0; i < this.families.length; i++) {
      ids.push(this.families[i].familyId);
    }
    return ids;
  }

  private roomIds(): string[] {
    let ids: string[] = [];
    for (let i: number = 0; i < this.rooms.length; i++) {
      ids.push(this.rooms[i].roomId);
    }
    return ids;
  }

  /**
   * 校准各家庭的设备计数（设备增删、分配后由设备仓库调用）
   */
  syncDeviceCounts(): void {
    for (let i: number = 0; i < this.families.length; i++) {
      this.families[i].deviceCount = this.deviceCountOf(this.families[i].familyId);
    }
    this.families = this.families.slice();
  }

  applySnapshot(families: FamilyInfo[], rooms: RoomInfo[]): void {
    this.families = families;
    this.rooms = rooms;
    for (let i: number = 0; i < families.length; i++) {
      if (families[i].isCurrent) {
        this.currentFamilyId = families[i].familyId;
      }
    }
    this.syncDeviceCounts();
  }
}
