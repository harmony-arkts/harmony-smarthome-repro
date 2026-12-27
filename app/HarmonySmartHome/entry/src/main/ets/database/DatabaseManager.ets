import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  FamilyInfo, RoomInfo, DeviceInfo, SceneInfo, SceneAction, LinkageRule, NotificationInfo,
  ShareRecord, BindRecord, LogEntry, ExperimentRecord, DeviceType, ConnectType, NotificationType,
  ExperimentStatus
} from '../model/Models';

const TAG: string = 'DatabaseManager';
const DB_NAME: string = 'SmartHome.db';
const TABLES: string[] = ['families', 'rooms', 'devices', 'scenes', 'scene_actions', 'rules',
  'notifications', 'shares', 'bind_records', 'settings', 'logs', 'experiment_records'];

/**
 * 应用数据快照：纯数据，不含 Store 逻辑，用于启动加载与退出时的整体落盘
 */
export interface AppSnapshot {
  families: FamilyInfo[];
  rooms: RoomInfo[];
  scenes: SceneInfo[];
  rules: LinkageRule[];
  notifications: NotificationInfo[];
  shares: ShareRecord[];
  bindRecords: BindRecord[];
  logs: LogEntry[];
  experimentRecords: ExperimentRecord[];
  settings: Map<string, string>;
}

let dbStore: relationalStore.RdbStore | null = null;
let snapshotProvider: (() => AppSnapshot) | null = null;
let saveTimer: number = -1;
let taskQueue: Promise<void> = Promise.resolve();
let loadFailed: boolean = false;

/**
 * 所有数据库操作串行执行：保证整体快照写入不会与单条记录的增删改交叉
 */
function enqueue(task: () => Promise<void>): Promise<void> {
  taskQueue = taskQueue.then(task).catch((e: Error) => {
    hilog.error(0x0000, TAG, 'db task failed: %{public}s', e.message);
  });
  return taskQueue;
}

/**
 * 注册快照提供者（由 Stores 聚合类注入，避免循环依赖）
 */
function setSnapshotProviderInternal(provider: () => AppSnapshot): void {
  snapshotProvider = provider;
}

/**
 * 标记数据已变更：防抖 300ms 后整体落盘一次，用于校准派生字段（如 deviceCount）
 */
function markDirtyInternal(): void {
  if (saveTimer !== -1) {
    clearTimeout(saveTimer);
  }
  saveTimer = setTimeout(() => {
    saveTimer = -1;
    if (snapshotProvider !== null) {
      enqueue(async () => {
        await saveSnapshotInternal(snapshotProvider!());
      });
    }
  }, 300);
}

async function initDatabaseInternal(context: common.Context): Promise<void> {
  const config: relationalStore.StoreConfig = {
    name: DB_NAME,
    securityLevel: relationalStore.SecurityLevel.S1
  };
  return new Promise<void>((resolve: () => void, reject: (e: Error) => void) => {
    relationalStore.getRdbStore(context, config, (err: Error, rdbStore: relationalStore.RdbStore) => {
      if (err) {
        hilog.error(0x0000, TAG, 'getRdbStore failed: %{public}s', JSON.stringify(err));
        reject(err);
        return;
      }
      dbStore = rdbStore;
      createTables().then(resolve).catch(reject);
    });
  });
}

async function createTables(): Promise<void> {
  if (dbStore === null) {
    return;
  }
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS families (
    familyId TEXT PRIMARY KEY, familyName TEXT, address TEXT,
    memberCount INTEGER, deviceCount INTEGER, isCurrent INTEGER)`);
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS rooms (
    roomId TEXT PRIMARY KEY, roomName TEXT, familyId TEXT, deviceCount INTEGER)`);
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS devices (
    deviceId TEXT PRIMARY KEY, deviceName TEXT, roomId TEXT, roomName TEXT, familyId TEXT,
    deviceType INTEGER, connectType INTEGER, isOn INTEGER, isOnline INTEGER,
    brightness REAL, temperature REAL, power REAL, speed INTEGER,
    linkType TEXT, latencyMs REAL, signalStrength INTEGER, firmwareVersion TEXT,
    shared INTEGER, icon TEXT)`);
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS scenes (
    sceneId TEXT PRIMARY KEY, sceneName TEXT, description TEXT, icon TEXT,
    active INTEGER, deviceCount INTEGER, trigger TEXT, createdAt TEXT)`);
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS scene_actions (
    actionId TEXT PRIMARY KEY, sceneId TEXT, deviceId TEXT, deviceName TEXT,
    actionType TEXT, value REAL, delayMs INTEGER)`);
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS rules (
    ruleId TEXT PRIMARY KEY, ruleName TEXT, triggerDevice TEXT, triggerCondition TEXT,
    targetDevice TEXT, targetAction TEXT, enabled INTEGER)`);
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS notifications (
    notificationId TEXT PRIMARY KEY, title TEXT, content TEXT, type INTEGER,
    isRead INTEGER, time TEXT)`);
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS shares (
    shareId TEXT PRIMARY KEY, deviceId TEXT, deviceName TEXT, friendName TEXT,
    friendPhone TEXT, permission TEXT, time TEXT)`);
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS bind_records (
    bindId TEXT PRIMARY KEY, deviceName TEXT, connectType INTEGER, scanMs INTEGER,
    bindMs INTEGER, totalMs INTEGER, success INTEGER, time TEXT)`);
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS settings (
    key TEXT PRIMARY KEY, value TEXT)`);
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS logs (
    logId INTEGER PRIMARY KEY, time TEXT, level TEXT, message TEXT, category TEXT)`);
  await dbStore.executeSql(`CREATE TABLE IF NOT EXISTS experiment_records (
    recordId TEXT PRIMARY KEY, experimentId TEXT, title TEXT, status INTEGER,
    startedAt TEXT, durationMs INTEGER, configJson TEXT, resultJson TEXT, logText TEXT)`);
  hilog.info(0x0000, TAG, 'tables created');
}

function boolToInt(v: boolean): number {
  return v ? 1 : 0;
}

function intToBool(v: number): boolean {
  return v === 1;
}

// ============================ 行对象 → ValuesBucket ============================

function familyBucket(f: FamilyInfo): relationalStore.ValuesBucket {
  return {
    'familyId': f.familyId, 'familyName': f.familyName, 'address': f.address,
    'memberCount': f.memberCount, 'deviceCount': f.deviceCount, 'isCurrent': boolToInt(f.isCurrent)
  };
}

function roomBucket(r: RoomInfo): relationalStore.ValuesBucket {
  return {
    'roomId': r.roomId, 'roomName': r.roomName, 'familyId': r.familyId, 'deviceCount': r.devices.length
  };
}

function deviceBucket(d: DeviceInfo): relationalStore.ValuesBucket {
  return {
    'deviceId': d.deviceId, 'deviceName': d.deviceName, 'roomId': d.roomId,
    'roomName': d.roomName, 'familyId': d.familyId, 'deviceType': d.deviceType,
    'connectType': d.connectType, 'isOn': boolToInt(d.isOn),
    'isOnline': boolToInt(d.isOnline), 'brightness': d.brightness,
    'temperature': d.temperature, 'power': d.power, 'speed': d.speed,
    'linkType': d.linkType, 'latencyMs': d.latencyMs,
    'signalStrength': d.signalStrength, 'firmwareVersion': d.firmwareVersion,
    'shared': boolToInt(d.shared), 'icon': d.icon
  };
}

function sceneBucket(s: SceneInfo): relationalStore.ValuesBucket {
  return {
    'sceneId': s.sceneId, 'sceneName': s.sceneName, 'description': s.description,
    'icon': s.icon, 'active': boolToInt(s.active), 'deviceCount': s.actions.length,
    'trigger': s.trigger, 'createdAt': s.createdAt
  };
}

function actionBucket(sceneId: string, a: SceneAction): relationalStore.ValuesBucket {
  return {
    'actionId': a.actionId, 'sceneId': sceneId, 'deviceId': a.deviceId,
    'deviceName': a.deviceName, 'actionType': a.actionType, 'value': a.value, 'delayMs': a.delayMs
  };
}

function ruleBucket(r: LinkageRule): relationalStore.ValuesBucket {
  return {
    'ruleId': r.ruleId, 'ruleName': r.ruleName, 'triggerDevice': r.triggerDevice,
    'triggerCondition': r.triggerCondition, 'targetDevice': r.targetDevice,
    'targetAction': r.targetAction, 'enabled': boolToInt(r.enabled)
  };
}

function notificationBucket(n: NotificationInfo): relationalStore.ValuesBucket {
  return {
    'notificationId': n.notificationId, 'title': n.title, 'content': n.content,
    'type': n.type, 'isRead': boolToInt(n.isRead), 'time': n.time
  };
}

function shareBucket(s: ShareRecord): relationalStore.ValuesBucket {
  return {
    'shareId': s.shareId, 'deviceId': s.deviceId, 'deviceName': s.deviceName,
    'friendName': s.friendName, 'friendPhone': s.friendPhone,
    'permission': s.permission, 'time': s.time
  };
}

function bindBucket(r: BindRecord): relationalStore.ValuesBucket {
  return {
    'bindId': r.bindId, 'deviceName': r.deviceName, 'connectType': r.connectType,
    'scanMs': r.scanMs, 'bindMs': r.bindMs, 'totalMs': r.totalMs,
    'success': boolToInt(r.success), 'time': r.time
  };
}

function logBucket(l: LogEntry): relationalStore.ValuesBucket {
  return {
    'logId': l.logId, 'time': l.time, 'level': l.level, 'message': l.message, 'category': l.category
  };
}

function experimentBucket(e: ExperimentRecord): relationalStore.ValuesBucket {
  return {
    'recordId': e.recordId, 'experimentId': e.experimentId, 'title': e.title, 'status': e.status,
    'startedAt': e.startedAt, 'durationMs': e.durationMs, 'configJson': e.configJson,
    'resultJson': e.resultJson, 'logText': e.logText
  };
}

// ============================ ResultSet → 行对象 ============================

function col(rs: relationalStore.ResultSet, name: string): number {
  return rs.getColumnIndex(name);
}

function readFamily(rs: relationalStore.ResultSet): FamilyInfo {
  let f: FamilyInfo = new FamilyInfo(
    rs.getString(col(rs, 'familyId')), rs.getString(col(rs, 'familyName')), rs.getString(col(rs, 'address')));
  f.memberCount = rs.getLong(col(rs, 'memberCount'));
  f.deviceCount = rs.getLong(col(rs, 'deviceCount'));
  f.isCurrent = intToBool(rs.getLong(col(rs, 'isCurrent')));
  return f;
}

function readRoom(rs: relationalStore.ResultSet): RoomInfo {
  let r: RoomInfo = new RoomInfo(rs.getString(col(rs, 'roomId')), rs.getString(col(rs, 'roomName')));
  r.familyId = rs.getString(col(rs, 'familyId'));
  return r;
}

function readDevice(rs: relationalStore.ResultSet): DeviceInfo {
  let d: DeviceInfo = new DeviceInfo(rs.getString(col(rs, 'deviceId')),
    rs.getString(col(rs, 'deviceName')), rs.getString(col(rs, 'roomName')),
    rs.getLong(col(rs, 'deviceType')) as DeviceType);
  d.roomId = rs.getString(col(rs, 'roomId'));
  d.familyId = rs.getString(col(rs, 'familyId'));
  d.connectType = rs.getLong(col(rs, 'connectType')) as ConnectType;
  d.isOn = intToBool(rs.getLong(col(rs, 'isOn')));
  d.isOnline = intToBool(rs.getLong(col(rs, 'isOnline')));
  d.brightness = rs.getDouble(col(rs, 'brightness'));
  d.temperature = rs.getDouble(col(rs, 'temperature'));
  d.power = rs.getDouble(col(rs, 'power'));
  d.speed = rs.getLong(col(rs, 'speed'));
  d.linkType = rs.getString(col(rs, 'linkType'));
  d.latencyMs = rs.getDouble(col(rs, 'latencyMs'));
  d.signalStrength = rs.getLong(col(rs, 'signalStrength'));
  d.firmwareVersion = rs.getString(col(rs, 'firmwareVersion'));
  d.shared = intToBool(rs.getLong(col(rs, 'shared')));
  d.icon = rs.getString(col(rs, 'icon'));
  return d;
}

function readScene(rs: relationalStore.ResultSet): SceneInfo {
  let s: SceneInfo = new SceneInfo(rs.getString(col(rs, 'sceneId')), rs.getString(col(rs, 'sceneName')),
    rs.getString(col(rs, 'description')), rs.getString(col(rs, 'icon')), 0);
  s.active = intToBool(rs.getLong(col(rs, 'active')));
  s.trigger = rs.getString(col(rs, 'trigger'));
  s.createdAt = rs.getString(col(rs, 'createdAt'));
  return s;
}

function readAction(rs: relationalStore.ResultSet): SceneAction {
  let a: SceneAction = new SceneAction(rs.getString(col(rs, 'actionId')), rs.getString(col(rs, 'deviceId')),
    rs.getString(col(rs, 'deviceName')), rs.getString(col(rs, 'actionType')), rs.getDouble(col(rs, 'value')));
  a.delayMs = rs.getLong(col(rs, 'delayMs'));
  return a;
}

function readRule(rs: relationalStore.ResultSet): LinkageRule {
  let r: LinkageRule = new LinkageRule(rs.getString(col(rs, 'ruleId')), rs.getString(col(rs, 'ruleName')),
    rs.getString(col(rs, 'triggerDevice')), rs.getString(col(rs, 'triggerCondition')),
    rs.getString(col(rs, 'targetDevice')), rs.getString(col(rs, 'targetAction')));
  r.enabled = intToBool(rs.getLong(col(rs, 'enabled')));
  return r;
}

function readNotification(rs: relationalStore.ResultSet): NotificationInfo {
  let n: NotificationInfo = new NotificationInfo(rs.getString(col(rs, 'notificationId')),
    rs.getString(col(rs, 'title')), rs.getString(col(rs, 'content')),
    rs.getLong(col(rs, 'type')) as NotificationType);
  n.isRead = intToBool(rs.getLong(col(rs, 'isRead')));
  n.time = rs.getString(col(rs, 'time'));
  return n;
}

function readShare(rs: relationalStore.ResultSet): ShareRecord {
  let s: ShareRecord = new ShareRecord(rs.getString(col(rs, 'shareId')), rs.getString(col(rs, 'deviceId')),
    rs.getString(col(rs, 'deviceName')), rs.getString(col(rs, 'friendName')), rs.getString(col(rs, 'friendPhone')));
  s.permission = rs.getString(col(rs, 'permission'));
  s.time = rs.getString(col(rs, 'time'));
  return s;
}

function readBindRecord(rs: relationalStore.ResultSet): BindRecord {
  let r: BindRecord = new BindRecord(rs.getString(col(rs, 'bindId')), rs.getString(col(rs, 'deviceName')),
    rs.getLong(col(rs, 'connectType')) as ConnectType);
  r.scanMs = rs.getLong(col(rs, 'scanMs'));
  r.bindMs = rs.getLong(col(rs, 'bindMs'));
  r.totalMs = rs.getLong(col(rs, 'totalMs'));
  r.success = intToBool(rs.getLong(col(rs, 'success')));
  r.time = rs.getString(col(rs, 'time'));
  return r;
}

function readLog(rs: relationalStore.ResultSet): LogEntry {
  let l: LogEntry = new LogEntry(rs.getLong(col(rs, 'logId')), rs.getString(col(rs, 'level')),
    rs.getString(col(rs, 'message')), rs.getString(col(rs, 'category')));
  l.time = rs.getString(col(rs, 'time'));
  return l;
}

function readExperimentRecord(rs: relationalStore.ResultSet): ExperimentRecord {
  let e: ExperimentRecord = new ExperimentRecord();
  e.recordId = rs.getString(col(rs, 'recordId'));
  e.experimentId = rs.getString(col(rs, 'experimentId'));
  e.title = rs.getString(col(rs, 'title'));
  e.status = rs.getLong(col(rs, 'status')) as ExperimentStatus;
  e.startedAt = rs.getString(col(rs, 'startedAt'));
  e.durationMs = rs.getLong(col(rs, 'durationMs'));
  e.configJson = rs.getString(col(rs, 'configJson'));
  e.resultJson = rs.getString(col(rs, 'resultJson'));
  e.logText = rs.getString(col(rs, 'logText'));
  return e;
}

// ============================ 底层通用操作 ============================

function predicatesOf(table: string, keyColumn: string, value: string): relationalStore.RdbPredicates {
  let p: relationalStore.RdbPredicates = new relationalStore.RdbPredicates(table);
  p.equalTo(keyColumn, value);
  return p;
}

async function insertRow(table: string, bucket: relationalStore.ValuesBucket): Promise<void> {
  if (dbStore === null) {
    return;
  }
  await dbStore.insert(table, bucket, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
}

async function updateRow(table: string, keyColumn: string, key: string,
  bucket: relationalStore.ValuesBucket): Promise<void> {
  if (dbStore === null) {
    return;
  }
  await dbStore.update(bucket, predicatesOf(table, keyColumn, key));
}

async function deleteRow(table: string, keyColumn: string, key: string): Promise<void> {
  if (dbStore === null) {
    return;
  }
  await dbStore.delete(predicatesOf(table, keyColumn, key));
}

async function deleteAll(table: string): Promise<void> {
  if (dbStore === null) {
    return;
  }
  await dbStore.executeSql('DELETE FROM ' + table);
}

/**
 * 保存完整快照到数据库（先清表再插入）
 */
async function saveSnapshotInternal(snap: AppSnapshot): Promise<void> {
  if (dbStore === null) {
    return;
  }
  let settingKeys: string[] = [];
  for (let i: number = 0; i < TABLES.length; i++) {
    await deleteAll(TABLES[i]);
  }
  for (let i: number = 0; i < snap.families.length; i++) {
    await insertRow('families', familyBucket(snap.families[i]));
  }
  for (let i: number = 0; i < snap.rooms.length; i++) {
    let r: RoomInfo = snap.rooms[i];
    await insertRow('rooms', roomBucket(r));
    for (let j: number = 0; j < r.devices.length; j++) {
      await insertRow('devices', deviceBucket(r.devices[j]));
    }
  }
  for (let i: number = 0; i < snap.scenes.length; i++) {
    let s: SceneInfo = snap.scenes[i];
    await insertRow('scenes', sceneBucket(s));
    for (let j: number = 0; j < s.actions.length; j++) {
      await insertRow('scene_actions', actionBucket(s.sceneId, s.actions[j]));
    }
  }
  for (let i: number = 0; i < snap.rules.length; i++) {
    await insertRow('rules', ruleBucket(snap.rules[i]));
  }
  for (let i: number = 0; i < snap.notifications.length; i++) {
    await insertRow('notifications', notificationBucket(snap.notifications[i]));
  }
  for (let i: number = 0; i < snap.shares.length; i++) {
    await insertRow('shares', shareBucket(snap.shares[i]));
  }
  for (let i: number = 0; i < snap.bindRecords.length; i++) {
    await insertRow('bind_records', bindBucket(snap.bindRecords[i]));
  }
  for (let i: number = 0; i < snap.logs.length; i++) {
    await insertRow('logs', logBucket(snap.logs[i]));
  }
  for (let i: number = 0; i < snap.experimentRecords.length; i++) {
    await insertRow('experiment_records', experimentBucket(snap.experimentRecords[i]));
  }
  snap.settings.forEach((value: string, key: string) => {
    settingKeys.push(key);
  });
  for (let i: number = 0; i < settingKeys.length; i++) {
    let key: string = settingKeys[i];
    let value: string | undefined = snap.settings.get(key);
    await insertRow('settings', { 'key': key, 'value': value === undefined ? '' : value });
  }
  hilog.info(0x0000, TAG, 'snapshot saved');
}

/**
 * 从数据库加载完整快照；若数据库为空返回 null（使用默认数据）
 */
async function loadSnapshotInternal(): Promise<AppSnapshot | null> {
  if (dbStore === null) {
    return null;
  }
  let resultSet = await dbStore.querySql('SELECT COUNT(*) AS cnt FROM families');
  let hasData: boolean = false;
  if (resultSet.goToFirstRow()) {
    hasData = resultSet.getLong(resultSet.getColumnIndex('cnt')) > 0;
  }
  resultSet.close();
  if (!hasData) {
    return null;
  }

  let snap: AppSnapshot = {
    families: [], rooms: [], scenes: [], rules: [],
    notifications: [], shares: [], bindRecords: [], logs: [], experimentRecords: [],
    settings: new Map<string, string>()
  };

  resultSet = await dbStore.querySql('SELECT * FROM families');
  while (resultSet.goToNextRow()) {
    snap.families.push(readFamily(resultSet));
  }
  resultSet.close();

  resultSet = await dbStore.querySql('SELECT * FROM rooms');
  while (resultSet.goToNextRow()) {
    snap.rooms.push(readRoom(resultSet));
  }
  resultSet.close();

  resultSet = await dbStore.querySql('SELECT * FROM devices');
  while (resultSet.goToNextRow()) {
    let d: DeviceInfo = readDevice(resultSet);
    for (let i: number = 0; i < snap.rooms.length; i++) {
      if (snap.rooms[i].roomId === d.roomId) {
        snap.rooms[i].devices.push(d);
        break;
      }
    }
  }
  resultSet.close();

  resultSet = await dbStore.querySql('SELECT * FROM scenes');
  while (resultSet.goToNextRow()) {
    snap.scenes.push(readScene(resultSet));
  }
  resultSet.close();

  resultSet = await dbStore.querySql('SELECT * FROM scene_actions');
  while (resultSet.goToNextRow()) {
    let sceneId: string = resultSet.getString(resultSet.getColumnIndex('sceneId'));
    let a: SceneAction = readAction(resultSet);
    for (let i: number = 0; i < snap.scenes.length; i++) {
      if (snap.scenes[i].sceneId === sceneId) {
        snap.scenes[i].actions.push(a);
        snap.scenes[i].deviceCount = snap.scenes[i].actions.length;
        break;
      }
    }
  }
  resultSet.close();

  resultSet = await dbStore.querySql('SELECT * FROM rules');
  while (resultSet.goToNextRow()) {
    snap.rules.push(readRule(resultSet));
  }
  resultSet.close();

  resultSet = await dbStore.querySql('SELECT * FROM notifications');
  while (resultSet.goToNextRow()) {
    snap.notifications.push(readNotification(resultSet));
  }
  resultSet.close();

  resultSet = await dbStore.querySql('SELECT * FROM shares');
  while (resultSet.goToNextRow()) {
    snap.shares.push(readShare(resultSet));
  }
  resultSet.close();

  resultSet = await dbStore.querySql('SELECT * FROM bind_records');
  while (resultSet.goToNextRow()) {
    snap.bindRecords.push(readBindRecord(resultSet));
  }
  resultSet.close();

  resultSet = await dbStore.querySql('SELECT * FROM logs ORDER BY logId DESC LIMIT 200');
  while (resultSet.goToNextRow()) {
    snap.logs.push(readLog(resultSet));
  }
  resultSet.close();
  snap.logs.reverse();

  resultSet = await dbStore.querySql('SELECT * FROM experiment_records ORDER BY startedAt DESC');
  while (resultSet.goToNextRow()) {
    snap.experimentRecords.push(readExperimentRecord(resultSet));
  }
  resultSet.close();

  resultSet = await dbStore.querySql('SELECT * FROM settings');
  while (resultSet.goToNextRow()) {
    snap.settings.set(resultSet.getString(resultSet.getColumnIndex('key')),
      resultSet.getString(resultSet.getColumnIndex('value')));
  }
  resultSet.close();

  hilog.info(0x0000, TAG, 'snapshot loaded');
  return snap;
}

// ============================ 单表查询 ============================

async function queryAllInternal<T>(table: string,
  reader: (rs: relationalStore.ResultSet) => T): Promise<T[]> {
  let result: T[] = [];
  if (dbStore === null) {
    return result;
  }
  let rs: relationalStore.ResultSet = await dbStore.querySql('SELECT * FROM ' + table + ' ORDER BY rowid');
  while (rs.goToNextRow()) {
    result.push(reader(rs));
  }
  rs.close();
  return result;
}

async function queryByKeyInternal<T>(table: string, keyColumn: string, key: string,
  reader: (rs: relationalStore.ResultSet) => T): Promise<T[]> {
  let result: T[] = [];
  if (dbStore === null) {
    return result;
  }
  let p: relationalStore.RdbPredicates = predicatesOf(table, keyColumn, key);
  let rs: relationalStore.ResultSet = await dbStore.query(p);
  while (rs.goToNextRow()) {
    result.push(reader(rs));
  }
  rs.close();
  return result;
}

/**
 * 数据库统一工具类（对外唯一入口）
 * - 快照级：load / save / markDirty，用于启动加载、退出落盘与派生字段校准
 * - 记录级：各业务表的 insert / update / delete / query
 */
export class DatabaseManager {
  static async init(context: common.Context): Promise<void> {
    await enqueue(async () => {
      await initDatabaseInternal(context);
    });
  }

  // ---------------- 快照级 ----------------

  static setSnapshotProvider(provider: () => AppSnapshot): void {
    setSnapshotProviderInternal(provider);
  }

  static markDirty(): void {
    markDirtyInternal();
  }

  static async save(snap: AppSnapshot): Promise<void> {
    await enqueue(async () => {
      await saveSnapshotInternal(snap);
    });
  }

  /**
   * 加载快照；数据库为空返回 null。若读取过程中出错，didLoadFail() 返回 true，
   * 调用方不应把 null 当作"空库"而用默认数据覆盖
   */
  static async load(): Promise<AppSnapshot | null> {
    let result: AppSnapshot | null = null;
    loadFailed = false;
    await enqueue(async () => {
      try {
        result = await loadSnapshotInternal();
      } catch (e) {
        loadFailed = true;
        hilog.error(0x0000, TAG, 'load snapshot failed: %{public}s', (e as Error).message);
      }
    });
    return result;
  }

  static didLoadFail(): boolean {
    return loadFailed;
  }

  // ---------------- 家庭 families ----------------

  static async insertFamily(f: FamilyInfo): Promise<void> {
    await enqueue(async () => {
      await insertRow('families', familyBucket(f));
    });
  }

  static async updateFamily(f: FamilyInfo): Promise<void> {
    await enqueue(async () => {
      await updateRow('families', 'familyId', f.familyId, familyBucket(f));
    });
  }

  static async deleteFamily(familyId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('families', 'familyId', familyId);
    });
  }

  static async queryFamilies(): Promise<FamilyInfo[]> {
    let result: FamilyInfo[] = [];
    await enqueue(async () => {
      result = await queryAllInternal<FamilyInfo>('families', readFamily);
    });
    return result;
  }

  static async queryFamilyById(familyId: string): Promise<FamilyInfo | null> {
    let result: FamilyInfo[] = [];
    await enqueue(async () => {
      result = await queryByKeyInternal<FamilyInfo>('families', 'familyId', familyId, readFamily);
    });
    return result.length > 0 ? result[0] : null;
  }

  // ---------------- 房间 rooms ----------------

  static async insertRoom(r: RoomInfo): Promise<void> {
    await enqueue(async () => {
      await insertRow('rooms', roomBucket(r));
    });
  }

  static async updateRoom(r: RoomInfo): Promise<void> {
    await enqueue(async () => {
      await updateRow('rooms', 'roomId', r.roomId, roomBucket(r));
    });
  }

  static async deleteRoom(roomId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('rooms', 'roomId', roomId);
    });
  }

  static async queryRooms(): Promise<RoomInfo[]> {
    let result: RoomInfo[] = [];
    await enqueue(async () => {
      result = await queryAllInternal<RoomInfo>('rooms', readRoom);
    });
    return result;
  }

  static async queryRoomsByFamily(familyId: string): Promise<RoomInfo[]> {
    let result: RoomInfo[] = [];
    await enqueue(async () => {
      result = await queryByKeyInternal<RoomInfo>('rooms', 'familyId', familyId, readRoom);
    });
    return result;
  }

  // ---------------- 设备 devices ----------------

  static async insertDevice(d: DeviceInfo): Promise<void> {
    await enqueue(async () => {
      await insertRow('devices', deviceBucket(d));
    });
  }

  static async updateDevice(d: DeviceInfo): Promise<void> {
    await enqueue(async () => {
      await updateRow('devices', 'deviceId', d.deviceId, deviceBucket(d));
    });
  }

  static async deleteDevice(deviceId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('devices', 'deviceId', deviceId);
    });
  }

  static async queryDevices(): Promise<DeviceInfo[]> {
    let result: DeviceInfo[] = [];
    await enqueue(async () => {
      result = await queryAllInternal<DeviceInfo>('devices', readDevice);
    });
    return result;
  }

  static async queryDeviceById(deviceId: string): Promise<DeviceInfo | null> {
    let result: DeviceInfo[] = [];
    await enqueue(async () => {
      result = await queryByKeyInternal<DeviceInfo>('devices', 'deviceId', deviceId, readDevice);
    });
    return result.length > 0 ? result[0] : null;
  }

  static async queryDevicesByRoom(roomId: string): Promise<DeviceInfo[]> {
    let result: DeviceInfo[] = [];
    await enqueue(async () => {
      result = await queryByKeyInternal<DeviceInfo>('devices', 'roomId', roomId, readDevice);
    });
    return result;
  }

  // ---------------- 场景 scenes / scene_actions ----------------

  static async insertScene(s: SceneInfo): Promise<void> {
    await enqueue(async () => {
      await insertRow('scenes', sceneBucket(s));
    });
  }

  static async updateScene(s: SceneInfo): Promise<void> {
    await enqueue(async () => {
      await updateRow('scenes', 'sceneId', s.sceneId, sceneBucket(s));
    });
  }

  static async deleteScene(sceneId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('scenes', 'sceneId', sceneId);
      await deleteRow('scene_actions', 'sceneId', sceneId);
    });
  }

  static async queryScenes(): Promise<SceneInfo[]> {
    let result: SceneInfo[] = [];
    await enqueue(async () => {
      result = await queryAllInternal<SceneInfo>('scenes', readScene);
    });
    return result;
  }

  static async querySceneById(sceneId: string): Promise<SceneInfo | null> {
    let result: SceneInfo[] = [];
    await enqueue(async () => {
      result = await queryByKeyInternal<SceneInfo>('scenes', 'sceneId', sceneId, readScene);
    });
    return result.length > 0 ? result[0] : null;
  }

  static async insertAction(sceneId: string, a: SceneAction): Promise<void> {
    await enqueue(async () => {
      await insertRow('scene_actions', actionBucket(sceneId, a));
    });
  }

  static async deleteAction(actionId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('scene_actions', 'actionId', actionId);
    });
  }

  static async deleteActionsByScene(sceneId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('scene_actions', 'sceneId', sceneId);
    });
  }

  static async queryActionsByScene(sceneId: string): Promise<SceneAction[]> {
    let result: SceneAction[] = [];
    await enqueue(async () => {
      result = await queryByKeyInternal<SceneAction>('scene_actions', 'sceneId', sceneId, readAction);
    });
    return result;
  }

  // ---------------- 联动规则 rules ----------------

  static async insertRule(r: LinkageRule): Promise<void> {
    await enqueue(async () => {
      await insertRow('rules', ruleBucket(r));
    });
  }

  static async updateRule(r: LinkageRule): Promise<void> {
    await enqueue(async () => {
      await updateRow('rules', 'ruleId', r.ruleId, ruleBucket(r));
    });
  }

  static async deleteRule(ruleId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('rules', 'ruleId', ruleId);
    });
  }

  static async queryRules(): Promise<LinkageRule[]> {
    let result: LinkageRule[] = [];
    await enqueue(async () => {
      result = await queryAllInternal<LinkageRule>('rules', readRule);
    });
    return result;
  }

  static async queryRuleById(ruleId: string): Promise<LinkageRule | null> {
    let result: LinkageRule[] = [];
    await enqueue(async () => {
      result = await queryByKeyInternal<LinkageRule>('rules', 'ruleId', ruleId, readRule);
    });
    return result.length > 0 ? result[0] : null;
  }

  // ---------------- 通知 notifications ----------------

  static async insertNotification(n: NotificationInfo): Promise<void> {
    await enqueue(async () => {
      await insertRow('notifications', notificationBucket(n));
    });
  }

  static async updateNotification(n: NotificationInfo): Promise<void> {
    await enqueue(async () => {
      await updateRow('notifications', 'notificationId', n.notificationId, notificationBucket(n));
    });
  }

  static async deleteNotification(notificationId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('notifications', 'notificationId', notificationId);
    });
  }

  static async queryNotifications(): Promise<NotificationInfo[]> {
    let result: NotificationInfo[] = [];
    await enqueue(async () => {
      result = await queryAllInternal<NotificationInfo>('notifications', readNotification);
    });
    return result;
  }

  // ---------------- 分享 shares ----------------

  static async insertShare(s: ShareRecord): Promise<void> {
    await enqueue(async () => {
      await insertRow('shares', shareBucket(s));
    });
  }

  static async deleteShare(shareId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('shares', 'shareId', shareId);
    });
  }

  static async deleteSharesByDevice(deviceId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('shares', 'deviceId', deviceId);
    });
  }

  static async queryShares(): Promise<ShareRecord[]> {
    let result: ShareRecord[] = [];
    await enqueue(async () => {
      result = await queryAllInternal<ShareRecord>('shares', readShare);
    });
    return result;
  }

  // ---------------- 绑定记录 bind_records ----------------

  static async insertBindRecord(r: BindRecord): Promise<void> {
    await enqueue(async () => {
      await insertRow('bind_records', bindBucket(r));
    });
  }

  static async deleteBindRecord(bindId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('bind_records', 'bindId', bindId);
    });
  }

  static async queryBindRecords(): Promise<BindRecord[]> {
    let result: BindRecord[] = [];
    await enqueue(async () => {
      result = await queryAllInternal<BindRecord>('bind_records', readBindRecord);
    });
    return result;
  }

  // ---------------- 设置 settings ----------------

  static async setSetting(key: string, value: string): Promise<void> {
    await enqueue(async () => {
      await insertRow('settings', { 'key': key, 'value': value });
    });
  }

  static async deleteSetting(key: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('settings', 'key', key);
    });
  }

  static async querySettings(): Promise<Map<string, string>> {
    let result: Map<string, string> = new Map<string, string>();
    await enqueue(async () => {
      if (dbStore !== null) {
        let rs: relationalStore.ResultSet = await dbStore.querySql('SELECT * FROM settings');
        while (rs.goToNextRow()) {
          result.set(rs.getString(rs.getColumnIndex('key')), rs.getString(rs.getColumnIndex('value')));
        }
        rs.close();
      }
    });
    return result;
  }

  // ---------------- 日志 logs ----------------

  static async insertLog(l: LogEntry): Promise<void> {
    await enqueue(async () => {
      await insertRow('logs', logBucket(l));
    });
  }

  static async deleteLog(logId: number): Promise<void> {
    await enqueue(async () => {
      if (dbStore !== null) {
        let p: relationalStore.RdbPredicates = new relationalStore.RdbPredicates('logs');
        p.equalTo('logId', logId);
        await dbStore.delete(p);
      }
    });
  }

  static async clearLogs(): Promise<void> {
    await enqueue(async () => {
      await deleteAll('logs');
    });
  }

  static async queryRecentLogs(limit: number): Promise<LogEntry[]> {
    let result: LogEntry[] = [];
    await enqueue(async () => {
      if (dbStore !== null) {
        let rs: relationalStore.ResultSet =
          await dbStore.querySql('SELECT * FROM logs ORDER BY logId DESC LIMIT ' + limit);
        while (rs.goToNextRow()) {
          result.push(readLog(rs));
        }
        rs.close();
        result.reverse();
      }
    });
    return result;
  }

  // ---------------- 实验记录 experiment_records ----------------

  static async insertExperimentRecord(e: ExperimentRecord): Promise<void> {
    await enqueue(async () => {
      await insertRow('experiment_records', experimentBucket(e));
    });
  }

  static async updateExperimentRecord(e: ExperimentRecord): Promise<void> {
    await enqueue(async () => {
      await updateRow('experiment_records', 'recordId', e.recordId, experimentBucket(e));
    });
  }

  static async deleteExperimentRecord(recordId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('experiment_records', 'recordId', recordId);
    });
  }

  static async deleteExperimentRecordsByExperiment(experimentId: string): Promise<void> {
    await enqueue(async () => {
      await deleteRow('experiment_records', 'experimentId', experimentId);
    });
  }

  static async queryExperimentRecords(experimentId: string): Promise<ExperimentRecord[]> {
    let result: ExperimentRecord[] = [];
    await enqueue(async () => {
      if (experimentId === '') {
        result = await queryAllInternal<ExperimentRecord>('experiment_records', readExperimentRecord);
      } else {
        result = await queryByKeyInternal<ExperimentRecord>('experiment_records', 'experimentId',
          experimentId, readExperimentRecord);
      }
    });
    return result;
  }

  static async queryExperimentRecordById(recordId: string): Promise<ExperimentRecord | null> {
    let result: ExperimentRecord[] = [];
    await enqueue(async () => {
      result = await queryByKeyInternal<ExperimentRecord>('experiment_records', 'recordId',
        recordId, readExperimentRecord);
    });
    return result.length > 0 ? result[0] : null;
  }
}
