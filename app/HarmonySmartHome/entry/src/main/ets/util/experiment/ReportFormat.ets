import { ExperimentParam, ReportCompare, ReportFigure, ReportItem, ReportSeries, ReportTable } from '../../model/Models';
import { Stats } from './ExperimentTask';

/**
 * 论文数据报告的格式化工具：数值格式、均值±标准差、p 值、表格 / 图表数据结构的构造
 */
export class Report {
  static readonly CHART_BAR: string = '柱状图';
  static readonly CHART_BAR_ERROR: string = '柱状图（带误差线）';
  static readonly CHART_GROUPED_BAR: string = '分组柱状图';
  static readonly CHART_LINE: string = '折线图';
  static readonly CHART_STACKED_BAR: string = '堆叠柱状图';

  /** 固定小数位 */
  static f(v: number, digits: number): string {
    if (Number.isNaN(v)) {
      return 'NaN';
    }
    return v.toFixed(digits);
  }

  /** 均值 ± 标准差 */
  static ms(values: number[], digits: number): string {
    if (values.length === 0) {
      return '—';
    }
    return `${Report.f(Stats.mean(values), digits)} ± ${Report.f(Stats.std(values), digits)}`;
  }

  /** 百分比 */
  static pct(v: number, digits: number = 1): string {
    return `${Report.f(v * 100, digits)}%`;
  }

  /** p 值：小于 0.001 记作 <0.001 */
  static p(p: number): string {
    return p < 0.001 ? '<0.001' : p.toFixed(3);
  }

  static table(title: string, columns: string[], rows: string[][], note: string = ''): ReportTable {
    let t: ReportTable = new ReportTable();
    t.title = title;
    t.columns = columns.slice();
    for (let i: number = 0; i < rows.length; i++) {
      t.rows.push(rows[i].slice());
    }
    t.note = note;
    return t;
  }

  static series(name: string, xs: number[], ys: number[], errors: number[] = []): ReportSeries {
    let s: ReportSeries = new ReportSeries();
    s.name = name;
    s.xs = xs.slice();
    s.ys = ys.slice();
    s.errors = errors.slice();
    return s;
  }

  static figure(title: string, chartType: string, xLabel: string, yLabel: string, series: ReportSeries[],
    note: string = ''): ReportFigure {
    let g: ReportFigure = new ReportFigure();
    g.title = title;
    g.chartType = chartType;
    g.xLabel = xLabel;
    g.yLabel = yLabel;
    g.series = series;
    g.note = note;
    return g;
  }

  static item(ref: string, text: string): ReportItem {
    return new ReportItem(ref, text);
  }

  static compare(item: string, paper: string, measured: string): ReportCompare {
    return new ReportCompare(item, paper, measured);
  }

  /** 下降百分比：a 相对 b */
  static drop(a: number, b: number, digits: number = 1): string {
    return b > 0 ? Report.pct(1 - a / b, digits) : '—';
  }

  /**
   * 参数表（对应论文表 3-8 的"参数 | 取值 | 说明"格式）
   */
  static paramTable(params: ExperimentParam[], values: number[], title: string): ReportTable {
    let rows: string[][] = [];
    for (let i: number = 0; i < params.length; i++) {
      let v: number = i < values.length ? values[i] : params[i].defaultValue;
      rows.push([params[i].label, params[i].display(v), params[i].description]);
    }
    return Report.table(title, ['参数', '取值', '说明'], rows, '默认值即论文实验设置，可在 App 内修改后重新运行');
  }
}
