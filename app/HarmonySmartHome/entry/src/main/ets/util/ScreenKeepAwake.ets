import { window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { LOG_TAG } from './experiment/LogTag';

const TAG: string = LOG_TAG;

/**
 * 实验运行期间保持屏幕常亮。
 * 长时间实验（如论文规模的多家庭协同训练仿真）在子线程中运行，若屏幕熄灭、应用被系统限制调度，
 * 运行会被拖慢甚至中断，因此在实验开始时开启常亮、结束后恢复。
 */
export class ScreenKeepAwake {
  private static mainWindow: window.Window | null = null;
  private static current: boolean = false;

  /** 绑定主窗口（在 Ability 的 onWindowStageCreate 中调用） */
  static attach(win: window.Window): void {
    ScreenKeepAwake.mainWindow = win;
  }

  /** 是否处于常亮状态 */
  static isOn(): boolean {
    return ScreenKeepAwake.current;
  }

  /**
   * 开启 / 关闭屏幕常亮；重复设置同一状态时直接返回。
   * 任何失败只记录日志，不影响实验运行
   */
  static set(on: boolean): void {
    if (on === ScreenKeepAwake.current) {
      return;
    }
    let win: window.Window | null = ScreenKeepAwake.mainWindow;
    if (win === null) {
      return;
    }
    ScreenKeepAwake.current = on;
    win.setWindowKeepScreenOn(on).then(() => {
      hilog.info(0x0000, TAG, 'keep screen on = %{public}s', `${on}`);
    }).catch((e: Error) => {
      ScreenKeepAwake.current = false;
      hilog.warn(0x0000, TAG, 'setWindowKeepScreenOn failed: %{public}s', e.message);
    });
  }
}
