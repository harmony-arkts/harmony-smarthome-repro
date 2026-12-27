/**
 * 软件名称：基于鸿蒙分布式软总线的智能家居低时延协同控制系统
 * 软件版本：V1.0
 */
import { AbilityConstant, UIAbility, Want, ConfigurationConstant } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { PreferencesUtils } from '../util/PreferencesUtils';
import { DatabaseManager } from '../database/DatabaseManager';
import { LINK_SCHEDULER } from '../util/LinkScheduler';
import { Stores } from '../store/Stores';
import { ScreenKeepAwake } from '../util/ScreenKeepAwake';
import { LOG_TAG } from '../util/experiment/LogTag';

const DOMAIN: number = 0x0000;
const TAG: string = 'SmartHomeEntryAbility';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'Application onCreate');
    this.context.getApplicationContext()
      .setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
    PreferencesUtils.init(this.context);
    Stores.init(this.context);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, 'WindowStage created');
    // 绑定主窗口：实验运行期间保持屏幕常亮
    try {
      ScreenKeepAwake.attach(windowStage.getMainWindowSync());
    } catch (e) {
      hilog.warn(DOMAIN, LOG_TAG, 'get main window failed: %{public}s', (e as Error).message);
    }
    LINK_SCHEDULER.start(200, () => {
      Stores.linkStore.sync(LINK_SCHEDULER);
    });
    // 初始化数据库并加载持久化数据，完成后再加载 UI
    DatabaseManager.init(this.context)
      .then(() => Stores.loadFromDatabase())
      .catch((e: Error) => {
        hilog.error(DOMAIN, TAG, 'database init failed: %{public}s', JSON.stringify(e));
      })
      .finally(() => {
        windowStage.loadContent('page/home/Index', (err: Error) => {
          if (err) {
            hilog.error(DOMAIN, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
          }
        });
      });
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'Application foreground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'Application background');
    Stores.persistNow().catch((e: Error) => {
      hilog.error(DOMAIN, TAG, 'persist on background failed: %{public}s', JSON.stringify(e));
    });
  }

  onWindowStageDestroy(): void {
    LINK_SCHEDULER.stop();
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Application onDestroy');
    Stores.persistNow().catch((e: Error) => {
      hilog.error(DOMAIN, TAG, 'persist on destroy failed: %{public}s', JSON.stringify(e));
    });
  }
}
