import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

const PREF_NAME: string = 'smart_home_pref';

/**
 * 本地偏好存储：保存登录状态与用户手机号
 */
export class PreferencesUtils {
  private static pref: preferences.Preferences | null = null;

  static init(context: common.Context): void {
    let options: preferences.Options = { name: PREF_NAME };
    PreferencesUtils.pref = preferences.getPreferencesSync(context, options);
  }

  static setLogin(value: boolean, phone: string): void {
    if (PreferencesUtils.pref !== null) {
      PreferencesUtils.pref.putSync('isLogin', value);
      PreferencesUtils.pref.putSync('phone', phone);
      PreferencesUtils.pref.flush();
    }
  }

  static isLogin(): boolean {
    if (PreferencesUtils.pref !== null) {
      return PreferencesUtils.pref.getSync('isLogin', false) as boolean;
    }
    return false;
  }

  static getPhone(): string {
    if (PreferencesUtils.pref !== null) {
      return PreferencesUtils.pref.getSync('phone', '') as string;
    }
    return '';
  }

  /** 读取一个字符串值；未设置时返回 defaultValue */
  static getString(key: string, defaultValue: string): string {
    if (PreferencesUtils.pref !== null) {
      return PreferencesUtils.pref.getSync(key, defaultValue) as string;
    }
    return defaultValue;
  }

  /** 写入一个字符串值并立即落盘 */
  static putString(key: string, value: string): void {
    if (PreferencesUtils.pref !== null) {
      PreferencesUtils.pref.putSync(key, value);
      PreferencesUtils.pref.flush();
    }
  }
}
