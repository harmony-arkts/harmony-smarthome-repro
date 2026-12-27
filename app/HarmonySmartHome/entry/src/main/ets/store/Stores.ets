import { LogStore } from './system/LogStore';
import { common } from '@kit.AbilityKit';
import { SystemStore } from './system/SystemStore';
import { FamilyStore } from './family/FamilyStore';
import { DeviceStore } from './device/DeviceStore';
import { SceneStore } from './scene/SceneStore';
import { LinkStore } from './monitor/LinkStore';
import { ExperimentStore } from './experiment/ExperimentStore';
import { AppSnapshot, DatabaseManager } from '../database/DatabaseManager';

/**
 * 仓库集合：集中创建与关联各模块仓库，并桥接本地数据库持久化
 */
export class Stores {
  static logStore: LogStore = new LogStore();
  static systemStore: SystemStore = new SystemStore();
  static familyStore: FamilyStore = new FamilyStore(Stores.logStore);
  static deviceStore: DeviceStore = new DeviceStore(Stores.familyStore, Stores.logStore, Stores.systemStore);
  static sceneStore: SceneStore = new SceneStore(Stores.deviceStore, Stores.logStore, Stores.systemStore);
  static linkStore: LinkStore = new LinkStore(Stores.logStore);
  static experimentStore: ExperimentStore = new ExperimentStore(Stores.deviceStore, Stores.logStore);

  static init(context?: common.Context): void {
    if (context !== undefined) {
      Stores.experimentStore.attachContext(context);
    }
    Stores.systemStore.init();
    Stores.deviceStore.setLinkStore(Stores.linkStore);
    Stores.deviceStore.setCleanupHandler(Stores.sceneStore);
    Stores.linkStore.refreshPeers();
    DatabaseManager.setSnapshotProvider((): AppSnapshot => Stores.snapshot());
  }

  /**
   * 从数据库加载数据到各 Store；数据库为空（首次启动）时保留默认演示数据并立即整体落盘。
   * 读取失败时保留内存数据且不落盘，避免用默认数据覆盖已有数据
   */
  static async loadFromDatabase(): Promise<void> {
    let snap: AppSnapshot | null = await DatabaseManager.load();
    if (snap === null) {
      if (DatabaseManager.didLoadFail()) {
        return;
      }
      await Stores.persistNow();
      return;
    }
    Stores.familyStore.applySnapshot(snap.families, snap.rooms);
    Stores.deviceStore.applySnapshot(snap.shares, snap.bindRecords);
    Stores.sceneStore.applySnapshot(snap.scenes, snap.rules);
    Stores.systemStore.applySnapshot(snap.notifications, snap.settings);
    Stores.logStore.applySnapshot(snap.logs);
    Stores.experimentStore.applySnapshot(snap.experimentRecords);
  }

  /**
   * 立即持久化（供 EntryAbility 退出时调用）
   */
  static async persistNow(): Promise<void> {
    await DatabaseManager.save(Stores.snapshot());
  }

  /**
   * 生成当前数据快照
   */
  static snapshot(): AppSnapshot {
    let settings: Map<string, string> = new Map<string, string>();
    settings.set('autoDiscovery', Stores.systemStore.autoDiscovery.toString());
    settings.set('lowLatencyMode', Stores.systemStore.lowLatencyMode.toString());
    settings.set('privacyMode', Stores.systemStore.privacyMode.toString());
    settings.set('notificationEnabled', Stores.systemStore.notificationEnabled.toString());
    return {
      families: Stores.familyStore.families,
      rooms: Stores.familyStore.rooms,
      scenes: Stores.sceneStore.scenes,
      rules: Stores.sceneStore.rules,
      notifications: Stores.systemStore.notifications,
      shares: Stores.deviceStore.shares,
      bindRecords: Stores.deviceStore.bindRecords,
      logs: Stores.logStore.logs,
      experimentRecords: Stores.experimentStore.records,
      settings: settings
    };
  }
}
