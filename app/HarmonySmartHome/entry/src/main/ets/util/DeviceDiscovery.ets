import { DiscoveredDevice, DeviceType, ConnectType } from '../model/Models';

/**
 * 设备发现与扫描模拟器
 * 模拟 Wi-Fi / 蓝牙两类链路的发现过程，并记录各阶段耗时
 */
export interface DiscoveryResult {
  devices: DiscoveredDevice[];
  scanDurationMs: number;
  linkUsed: string;
}

export class DeviceDiscovery {
  private scanCount: number = 0;

  /**
   * 执行扫描：模拟不同链路的发现时延
   */
  scan(mode: ConnectType): DiscoveryResult {
    let start: number = Date.now();
    this.scanCount++;
    let devices: DiscoveredDevice[] = [];
    if (mode === ConnectType.WIFI) {
      devices.push(new DiscoveredDevice('n1', '智能灯泡 Pro', DeviceType.LIGHT, ConnectType.WIFI, -45));
      devices.push(new DiscoveredDevice('n2', '智能空调伴侣', DeviceType.AC, ConnectType.WIFI, -58));
      devices.push(new DiscoveredDevice('n5', '智能插座', DeviceType.SOCKET, ConnectType.WIFI, -51));
    } else if (mode === ConnectType.BLUETOOTH) {
      devices.push(new DiscoveredDevice('n3', '蓝牙温湿度计', DeviceType.SENSOR, ConnectType.BLUETOOTH, -72));
      devices.push(new DiscoveredDevice('n4', '智能窗帘电机', DeviceType.CURTAIN, ConnectType.BLUETOOTH, -65));
    } else {
      devices.push(new DiscoveredDevice('n1', '智能灯泡 Pro', DeviceType.LIGHT, ConnectType.WIFI, -45));
      devices.push(new DiscoveredDevice('n3', '蓝牙温湿度计', DeviceType.SENSOR, ConnectType.BLUETOOTH, -72));
      devices.push(new DiscoveredDevice('n4', '智能窗帘电机', DeviceType.CURTAIN, ConnectType.BLUETOOTH, -65));
      devices.push(new DiscoveredDevice('n5', '智能插座', DeviceType.SOCKET, ConnectType.WIFI, -51));
    }
    let simulated: number = mode === ConnectType.BLUETOOTH ? 320 : 455;
    let elapsed: number = Date.now() - start;
    return {
      devices: devices,
      scanDurationMs: simulated + elapsed,
      linkUsed: mode === ConnectType.BLUETOOTH ? '蓝牙广播通道' : '分布式软总线发现层'
    };
  }

  /**
   * 绑定设备：模拟配网与认证耗时
   */
  bind(device: DiscoveredDevice): number {
    let start: number = Date.now();
    let base: number = device.connectType === ConnectType.BLUETOOTH ? 180 : 620;
    let jitter: number = Math.floor(Math.random() * 80);
    // 占用少量时间模拟真实处理过程
    let spin: number = 0;
    for (let i: number = 0; i < 2000; i++) {
      spin += i % 7;
    }
    return base + jitter + (Date.now() - start) + (spin % 3);
  }

  getScanCount(): number {
    return this.scanCount;
  }
}

export const DEVICE_DISCOVERY: DeviceDiscovery = new DeviceDiscovery();
