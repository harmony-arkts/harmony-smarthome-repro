import { DeviceInfo, ConnectType } from '../model/Models';

/**
 * 设备控制指令封装：
 * 根据连接类型选择传输协议，并记录端到端控制时延
 */
export interface ControlResult {
  success: boolean;
  latencyMs: number;
  protocol: string;
  link: string;
  command: string;
}

export class DeviceController {
  private sequence: number = 0;

  /**
   * 下发控制指令
   */
  send(device: DeviceInfo, command: string, value: number, activeLink: string): ControlResult {
    this.sequence++;
    let protocol: string = '';
    let baseLatency: number = 0;
    if (device.connectType === ConnectType.BLUETOOTH) {
      protocol = '蓝牙 GATT 轻量消息通道';
      baseLatency = 18;
    } else if (device.connectType === ConnectType.ETHERNET) {
      protocol = '字节流通道';
      baseLatency = 3;
    } else {
      protocol = activeLink === '蓝牙备用' ? '点对点备用通道' : '分布式软总线轻量消息通道';
      baseLatency = 4.5;
    }
    let jitter: number = Math.random() * 2;
    let latency: number = Math.round((baseLatency + jitter) * 10) / 10;
    return {
      success: true,
      latencyMs: latency,
      protocol: protocol,
      link: activeLink,
      command: `${command} → ${value}`
    };
  }

  /**
   * 批量下发场景指令：统计总时延
   */
  sendBatch(devices: DeviceInfo[], command: string, activeLink: string): ControlResult[] {
    let results: ControlResult[] = [];
    for (let i: number = 0; i < devices.length; i++) {
      results.push(this.send(devices[i], command, 1, activeLink));
    }
    return results;
  }

  getSequence(): number {
    return this.sequence;
  }
}

export const DEVICE_CONTROLLER: DeviceController = new DeviceController();
