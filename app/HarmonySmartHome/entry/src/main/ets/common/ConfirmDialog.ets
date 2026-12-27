import { UIContext } from '@kit.ArkUI';

/**
 * 二次确认对话框：用于删除等不可撤销操作
 */
export function showConfirmDialog(ui: UIContext, message: string, confirmText: string, onConfirm: () => void): void {
  let cancel: AlertDialogButtonOptions = {
    value: '取消',
    action: () => {
    }
  };
  let confirm: AlertDialogButtonOptions = {
    value: confirmText,
    fontColor: '#FF3B30',
    action: () => {
      onConfirm();
    }
  };
  let options: AlertDialogParamWithButtons = {
    message: message,
    autoCancel: true,
    alignment: DialogAlignment.Center,
    primaryButton: cancel,
    secondaryButton: confirm
  };
  ui.showAlertDialog(options);
}
