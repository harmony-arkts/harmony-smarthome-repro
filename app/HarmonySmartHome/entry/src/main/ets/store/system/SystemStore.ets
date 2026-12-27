import { DatabaseManager } from '../../database/DatabaseManager';
import { NotificationInfo, NotificationType } from '../../model/Models';
import { nextId } from '../../util/IdGenerator';
import { PreferencesUtils } from '../../util/PreferencesUtils';

/**
 * 系统仓库：登录态、通知与设置的增删改查
 */
@ObservedV2
export class SystemStore {
  @Trace isLogin: boolean = false;
  @Trace phone: string = '';
  @Trace notifications: NotificationInfo[] = [];
  @Trace autoDiscovery: boolean = true;
  @Trace lowLatencyMode: boolean = true;
  @Trace privacyMode: boolean = true;
  @Trace notificationEnabled: boolean = true;

  init(): void {
    this.isLogin = PreferencesUtils.isLogin();
    this.phone = PreferencesUtils.getPhone();
    this.notifications = [
      new NotificationInfo('n1', '设备上线', '客厅空调已连接至 5GHz Wi-Fi', NotificationType.DEVICE),
      new NotificationInfo('n2', '安全提醒', '智能门锁已上锁，布防规则已生效', NotificationType.SECURITY),
      new NotificationInfo('n3', '场景执行', '晨起模式于 07:30 自动执行', NotificationType.SCENE),
      new NotificationInfo('n4', '系统更新', '分布式调度组件已升级至 1.0.0', NotificationType.SYSTEM)
    ];
  }

  // ============================ 账号 ============================

  login(phone: string): void {
    this.isLogin = true;
    this.phone = phone;
    PreferencesUtils.setLogin(true, phone);
  }

  logout(): void {
    this.isLogin = false;
    this.phone = '';
    PreferencesUtils.setLogin(false, '');
  }

  // ============================ 设置 ============================

  setAutoDiscovery(v: boolean): void {
    this.autoDiscovery = v;
    DatabaseManager.setSetting('autoDiscovery', v.toString());
  }

  setLowLatencyMode(v: boolean): void {
    this.lowLatencyMode = v;
    DatabaseManager.setSetting('lowLatencyMode', v.toString());
  }

  setPrivacyMode(v: boolean): void {
    this.privacyMode = v;
    DatabaseManager.setSetting('privacyMode', v.toString());
  }

  setNotificationEnabled(v: boolean): void {
    this.notificationEnabled = v;
    DatabaseManager.setSetting('notificationEnabled', v.toString());
  }

  // ============================ 通知：查 ============================

  findNotification(id: string): NotificationInfo | null {
    for (let i: number = 0; i < this.notifications.length; i++) {
      if (this.notifications[i].notificationId === id) {
        return this.notifications[i];
      }
    }
    return null;
  }

  unreadCount(): number {
    let count: number = 0;
    for (let i: number = 0; i < this.notifications.length; i++) {
      if (!this.notifications[i].isRead) {
        count++;
      }
    }
    return count;
  }

  filterNotifications(type: number): NotificationInfo[] {
    if (type === 0) {
      return this.notifications;
    }
    let result: NotificationInfo[] = [];
    for (let i: number = 0; i < this.notifications.length; i++) {
      if (this.notifications[i].type === type - 1) {
        result.push(this.notifications[i]);
      }
    }
    return result;
  }

  // ============================ 通知：增 / 改 / 删 ============================

  addNotification(title: string, content: string, type: NotificationType): NotificationInfo {
    let ids: string[] = [];
    for (let i: number = 0; i < this.notifications.length; i++) {
      ids.push(this.notifications[i].notificationId);
    }
    let item: NotificationInfo = new NotificationInfo(nextId('n', ids), title, content, type);
    let list: NotificationInfo[] = this.notifications;
    list.unshift(item);
    this.notifications = list.slice();
    DatabaseManager.insertNotification(item);
    return item;
  }

  readNotification(id: string): void {
    let item: NotificationInfo | null = this.findNotification(id);
    if (item === null) {
      return;
    }
    item.isRead = true;
    this.notifications = this.notifications.slice();
    DatabaseManager.updateNotification(item);
  }

  readAllNotifications(): void {
    for (let i: number = 0; i < this.notifications.length; i++) {
      if (!this.notifications[i].isRead) {
        this.notifications[i].isRead = true;
        DatabaseManager.updateNotification(this.notifications[i]);
      }
    }
    this.notifications = this.notifications.slice();
  }

  removeNotification(id: string): void {
    this.notifications = this.notifications.filter((n: NotificationInfo) => n.notificationId !== id);
    DatabaseManager.deleteNotification(id);
  }

  clearNotifications(): void {
    let ids: string[] = [];
    for (let i: number = 0; i < this.notifications.length; i++) {
      ids.push(this.notifications[i].notificationId);
    }
    this.notifications = [];
    for (let i: number = 0; i < ids.length; i++) {
      DatabaseManager.deleteNotification(ids[i]);
    }
  }

  applySnapshot(notifications: NotificationInfo[], settings: Map<string, string>): void {
    this.notifications = notifications;
    let auto: string | undefined = settings.get('autoDiscovery');
    let low: string | undefined = settings.get('lowLatencyMode');
    let privacy: string | undefined = settings.get('privacyMode');
    let notify: string | undefined = settings.get('notificationEnabled');
    if (auto !== undefined) {
      this.autoDiscovery = auto === 'true';
    }
    if (low !== undefined) {
      this.lowLatencyMode = low === 'true';
    }
    if (privacy !== undefined) {
      this.privacyMode = privacy === 'true';
    }
    if (notify !== undefined) {
      this.notificationEnabled = notify === 'true';
    }
  }
}
