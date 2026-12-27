import { distributedDeviceManager } from '@kit.DistributedServiceKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

export interface PeerDevice {
  deviceId: string;
  deviceName: string;
  networkId: string;
  typeName: string;
}

/**
 * 分布式软总线设备管理能力封装
 */
export class DistributedManager {
  private dm: distributedDeviceManager.DeviceManager | null = null;
  private discovering: boolean = false;

  init(bundleName: string): boolean {
    try {
      this.dm = distributedDeviceManager.createDeviceManager(bundleName);
      return true;
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      hilog.error(0x0000, 'DistributedManager', 'init failed: %{public}d', err.code);
      return false;
    }
  }

  /**
   * 获取同一超级终端内可信设备列表
   */
  getTrustedDevices(): PeerDevice[] {
    let result: PeerDevice[] = [];
    if (this.dm === null) {
      return result;
    }
    try {
      let list: Array<distributedDeviceManager.DeviceBasicInfo> =
        this.dm.getAvailableDeviceListSync();
      for (let i: number = 0; i < list.length; i++) {
        let d: distributedDeviceManager.DeviceBasicInfo = list[i];
        let networkId: string = d.networkId !== undefined ? d.networkId : '';
        result.push({
          deviceId: d.deviceId,
          deviceName: d.deviceName,
          networkId: networkId,
          typeName: this.getTypeName(this.dm.getDeviceType(networkId))
        });
      }
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      hilog.error(0x0000, 'DistributedManager', 'get devices failed: %{public}d', err.code);
    }
    return result;
  }

  startDiscovery(): void {
    if (this.dm === null || this.discovering) {
      return;
    }
    try {
      let discoverParam: Record<string, number> = { 'discoverTargetType': 1 };
      let filterOptions: Record<string, number> = {
        'availableStatus': 0,
        'authenticationStatus': 0
      };
      this.dm.startDiscovering(discoverParam, filterOptions);
      this.discovering = true;
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      hilog.error(0x0000, 'DistributedManager', 'discover failed: %{public}d', err.code);
    }
  }

  stopDiscovery(): void {
    if (this.dm === null || !this.discovering) {
      return;
    }
    try {
      this.dm.stopDiscovering();
      this.discovering = false;
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      hilog.error(0x0000, 'DistributedManager', 'stop discover failed: %{public}d', err.code);
    }
  }

  isDiscovering(): boolean {
    return this.discovering;
  }

  private getTypeName(type: number): string {
    if (type === 0x0A) {
      return '智慧屏';
    }
    if (type === 0x0B) {
      return '手机';
    }
    if (type === 0x0C) {
      return '平板';
    }
    return '智能设备';
  }
}

export const DISTRIBUTED_MANAGER: DistributedManager = new DistributedManager();
