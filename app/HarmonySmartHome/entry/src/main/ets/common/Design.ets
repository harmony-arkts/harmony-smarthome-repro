/**
 * 全局设计规范常量：统一配色与尺寸，避免硬编码
 */
export class Colors {
  static readonly PRIMARY: string = '#007DFF';
  static readonly PRIMARY_LIGHT: string = '#E8F0FE';
  static readonly PAGE_BG: string = '#F5F5F5';
  static readonly CARD_BG: string = '#FFFFFF';
  static readonly TEXT_PRIMARY: string = '#1A1A1A';
  static readonly TEXT_SECONDARY: string = '#666666';
  static readonly TEXT_TERTIARY: string = '#999999';
  static readonly SUCCESS: string = '#52C41A';
  static readonly WARNING: string = '#FAAD14';
  static readonly ERROR: string = '#FF3B30';
  static readonly DIVIDER: string = '#E8E8E8';
}

export class Dimension {
  static readonly SPACING_SMALL: number = 8;
  static readonly SPACING_MEDIUM: number = 12;
  static readonly SPACING_LARGE: number = 16;
  static readonly RADIUS_CARD: number = 12;
  static readonly RADIUS_PILL: number = 24;
}
