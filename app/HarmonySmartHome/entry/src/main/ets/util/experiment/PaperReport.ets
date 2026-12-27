import { ExperimentConfig, ExperimentInfo, ExperimentRecord, ExperimentResult, ReportFigure, ReportTable } from '../../model/Models';
import { Stats } from './ExperimentTask';

/** 参与汇总报告的一条实验记录 */
export class ReportEntry {
  info: ExperimentInfo;
  record: ExperimentRecord;
  deviceNames: string[];
  /** 子实验名称后缀（如"A. 四种通信场景时延对比"），无子实验时为空 */
  titleSuffix: string = '';

  constructor(info: ExperimentInfo, record: ExperimentRecord, deviceNames: string[]) {
    this.info = info;
    this.record = record;
    this.deviceNames = deviceNames;
  }

  title(): string {
    return `${this.info.title}${this.titleSuffix === '' ? '' : `（${this.titleSuffix}）`}`;
  }

  /** 数据包内的文件名主体：实验编号 + 子实验后缀（字母 A/B/C 或模式序号） */
  fileBase(): string {
    if (this.titleSuffix === '') {
      return this.info.experimentId;
    }
    let first: string = this.titleSuffix.charAt(0);
    return `${this.info.experimentId}_${first >= 'A' && first <= 'Z' ? first : `${this.info.modes.indexOf(this.titleSuffix)}`}`;
  }
}

/**
 * 论文数据报告渲染器：把实验记录渲染为 AI 可直接分析的 Markdown，
 * 内容与论文章节、表格、图一一对应
 */
export class PaperReport {
  static readonly TITLE: string = '基于鸿蒙分布式软总线的智能家居低时延协同控制系统 · 论文实验数据报告';

  /** 每个序列在报告中最多保留的原始样本行数（完整数据见数据包内的 *_raw.csv） */
  private static readonly MAX_RAW_ROWS: number = 600;

  /** 给 AI 的任务说明（可作为提示词直接使用） */
  static aiInstructions(): string {
    return [
      '你是上述论文的实验数据分析助手。下面是该系统的 App 内实验模块导出的数据报告，包含五个实验，' +
        '每个实验依次给出：运行信息、实验参数、论文表格复现、图表数据、结论要点、与论文原值对比、口径说明、原始数据。请完成以下任务：',
      '1. 表格：用各实验"论文表格复现"中的数据替换论文对应表格（表 3-6、3-7、3-8、3-10、3-11、3-12、4-5、5-3、5-4），保持论文原有格式（三线表、单位、有效数字），不要改变行列结构。',
      '2. 图：按"图表数据"给出的图表类型、坐标轴与系列，用 matplotlib 编写绘图脚本并生成图片（图 3-6、3-7、3-8、3-9、4-3、4-4、5-2、5-3、5-4 各子图，以及标注"补充"的图）；类别轴直接使用"类别"列的名称，误差线使用各系列的"误差"列，折线图横轴为 x 列。',
      '3. 结论：用"结论要点"中已填入数字的句子改写论文章节（3.3.1、3.3.2、3.3.3、3.3.4、4.3.1、4.3.2、5.3、5.3.1、5.3.2、5.3.3）的结论段落，保持学术表述风格，不得改动数字。',
      '4. 差异说明：对照"与论文原值对比"和"口径说明"，在论文中如实说明本次数据与原论文数据的差异及原因；两组数字不得混用，不得把本次数据表述为真实硬件实测结果。',
      '5. 统计：表 3-11 的 p 值按 Bonferroni 校正后的显著性水平 0.0125 判断；图 3-9 需标出干扰区间与切换时刻；攻击成功率以 50% 为随机猜测水平。',
      '约束：所有数字必须来自本报告，不得推测或补造；若报告中缺少某表 / 图的数据（对应实验未运行），请在相应位置标注"待补充"。'
    ].join('\n');
  }

  /**
   * 渲染全部实验的汇总报告
   */
  static renderAll(entries: ReportEntry[], appVersion: string): string {
    let lines: string[] = [];
    let now: Date = new Date();
    lines.push(`# ${PaperReport.TITLE}`);
    lines.push('');
    lines.push(`> 生成时间：${now.toLocaleString()}　来源：App 内"论文实验验证"模块（${appVersion}）`);
    lines.push('> 数值均为 App 在端上实际运行实验得到的结果（协议级仿真 / 离散事件仿真 / 模型训练与评估），每个实验的随机种子与全部参数均已记录，可复现。');
    lines.push('');
    lines.push('## 0. 给 AI 的任务说明（可直接作为提示词）');
    lines.push('');
    lines.push(PaperReport.aiInstructions());
    lines.push('');
    lines.push('## 1. 总览');
    lines.push('');
    lines.push('| 实验 | 论文位置 | 对应表 / 图 | 运行状态 | 关键结果（本次） | 论文原值 |');
    lines.push('| --- | --- | --- | --- | --- | --- |');
    for (let i: number = 0; i < entries.length; i++) {
      let e: ReportEntry = entries[i];
      let r: ExperimentResult = e.record.result();
      let key: string = r.comparisons.length > 0 ? `${r.comparisons[0].item}：${r.comparisons[0].measured}` : '—';
      let paper: string = r.comparisons.length > 0 ? r.comparisons[0].paper : '—';
      lines.push(`| ${e.title()} | ${PaperReport.sectionsOf(e).join('、')} | ${PaperReport.tablesOf(e).concat(PaperReport.figuresOf(e)).join('、')} | ` +
        `${e.record.status === 2 ? '已完成' : (e.record.status === 3 ? '已停止' : '其他')} | ${key} | ${paper} |`);
    }
    lines.push('');
    lines.push(`共 ${entries.length} 份数据（实验二含 A / B 两个子实验时各占一份）；未运行的实验不会出现在本报告中，请先在 App 中运行全部实验后再导出。`);
    for (let i: number = 0; i < entries.length; i++) {
      lines.push('');
      lines.push(PaperReport.renderExperiment(entries[i], i + 2));
    }
    return lines.join('\n');
  }

  private static modeIndexOf(e: ReportEntry): number {
    return e.titleSuffix === '' ? -1 : e.info.modes.indexOf(e.titleSuffix);
  }

  static tablesOf(e: ReportEntry): string[] {
    let m: number = PaperReport.modeIndexOf(e);
    return m >= 0 && e.info.paperTablesByMode.length > m ? e.info.paperTablesByMode[m] : e.info.paperTables;
  }

  static figuresOf(e: ReportEntry): string[] {
    let m: number = PaperReport.modeIndexOf(e);
    return m >= 0 && e.info.paperFiguresByMode.length > m ? e.info.paperFiguresByMode[m] : e.info.paperFigures;
  }

  static sectionsOf(e: ReportEntry): string[] {
    let m: number = PaperReport.modeIndexOf(e);
    return m >= 0 && e.info.paperSectionsByMode.length > m ? e.info.paperSectionsByMode[m] : e.info.paperSections;
  }

  /**
   * 渲染单个实验
   */
  static renderExperiment(entry: ReportEntry, index: number): string {
    let info: ExperimentInfo = entry.info;
    let record: ExperimentRecord = entry.record;
    let r: ExperimentResult = record.result();
    let lines: string[] = [];
    lines.push(`## ${index}. ${entry.title()}`);
    lines.push('');
    lines.push(`### ${index}.1 运行信息`);
    lines.push('');
    lines.push(`- 论文位置：${info.chapter}${entry.titleSuffix === '' ? '' : `（子实验 ${entry.titleSuffix}）`}；对应章节：${PaperReport.sectionsOf(entry).join('、')}；` +
      `对应表格：${PaperReport.tablesOf(entry).join('、') || '无'}；对应图：${PaperReport.figuresOf(entry).join('、') || '无'}`);
    lines.push(`- 运行时间：${record.startedAt}；耗时：${record.durationMs} ms；状态：${r.status === 'completed' ? '已完成' : '中途停止（结果为部分数据）'}`);
    let cfg: ExperimentConfig = record.config();
    lines.push(`- 随机种子：${cfg.seed}；${info.repeatLabelFor(cfg.mode)}：${cfg.repeats}；子实验：${cfg.mode === '' ? '无' : cfg.mode}`);
    lines.push(`- 对比选项：${cfg.options.length > 0 ? cfg.options.join('、') : '全部'}`);
    lines.push(`- 参与设备：${entry.deviceNames.length > 0 ? entry.deviceNames.join('、') : '未指定（使用参数中的默认数量）'}`);
    lines.push(`- 实验目的：${info.objective}`);
    lines.push(`- 实验方法：${info.method}`);
    lines.push('');
    lines.push(`### ${index}.2 实验参数（本次实际生效值）`);
    lines.push('');
    lines.push('| 参数 | 取值 | 说明 |');
    lines.push('| --- | --- | --- |');
    let params = info.paramsFor(cfg.mode);
    for (let i: number = 0; i < params.length; i++) {
      let value: string = i < r.configLines.length ? r.configLines[i].slice(params[i].label.length + 1) : params[i].display(params[i].defaultValue);
      lines.push(`| ${params[i].label} | ${value} | ${params[i].description} |`);
    }
    if (params.length === 0) {
      lines.push('| — | — | 本实验无额外参数 |');
    }
    lines.push('');
    lines.push(`### ${index}.3 论文表格复现`);
    lines.push('');
    if (r.tables.length === 0) {
      lines.push('（本次运行未生成表格数据）');
    }
    for (let i: number = 0; i < r.tables.length; i++) {
      lines.push(`#### ${r.tables[i].title}`);
      lines.push('');
      lines.push(PaperReport.tableMarkdown(r.tables[i]));
      if (r.tables[i].note !== '') {
        lines.push('');
        lines.push(`> 说明：${r.tables[i].note}`);
      }
      lines.push('');
    }
    lines.push(`### ${index}.4 图表数据`);
    lines.push('');
    if (r.figures.length === 0) {
      lines.push('（本次运行未生成图表数据）');
    }
    for (let i: number = 0; i < r.figures.length; i++) {
      lines.push(PaperReport.figureMarkdown(r.figures[i]));
      lines.push('');
    }
    lines.push(`### ${index}.5 结论要点（数字已填入，可用于论文对应章节）`);
    lines.push('');
    if (r.conclusions.length === 0) {
      lines.push('（本次运行未生成结论）');
    }
    for (let i: number = 0; i < r.conclusions.length; i++) {
      lines.push(`- 【${r.conclusions[i].ref}】${r.conclusions[i].text}`);
    }
    lines.push('');
    lines.push(`### ${index}.6 与论文原值对比`);
    lines.push('');
    lines.push('| 项目 | 论文原值 | 本次结果 |');
    lines.push('| --- | --- | --- |');
    for (let i: number = 0; i < r.comparisons.length; i++) {
      lines.push(`| ${r.comparisons[i].item} | ${r.comparisons[i].paper} | ${r.comparisons[i].measured} |`);
    }
    if (r.comparisons.length === 0) {
      lines.push('| — | — | — |');
    }
    lines.push('');
    lines.push(`### ${index}.7 口径说明与注意事项`);
    lines.push('');
    for (let i: number = 0; i < r.notes.length; i++) {
      lines.push(`- ${r.notes[i]}`);
    }
    if (r.notes.length === 0) {
      lines.push('- 无');
    }
    lines.push('');
    lines.push(`### ${index}.8 原始数据（每次重复 / 每个样本的真实计算值）`);
    lines.push('');
    for (let i: number = 0; i < r.rawSamples.length && i < r.rawLabels.length; i++) {
      let series: number[] = r.rawSamples[i];
      lines.push(`**${r.rawLabels[i]}**（${series.length} 个样本，均值 ${PaperReport.f(Stats.mean(series))}，` +
        `最小 ${PaperReport.f(series.length > 0 ? Stats.percentile(series, 0) : 0)}，最大 ${PaperReport.f(series.length > 0 ? Stats.percentile(series, 100) : 0)}）`);
      lines.push('');
      lines.push('```csv');
      lines.push('index,value');
      let rows: number = Math.min(series.length, PaperReport.MAX_RAW_ROWS);
      for (let j: number = 0; j < rows; j++) {
        lines.push(`${j + 1},${series[j]}`);
      }
      if (series.length > rows) {
        lines.push(`# … 其余 ${series.length - rows} 个样本见数据包内 ${entry.fileBase()}_raw.csv`);
      }
      lines.push('```');
      lines.push('');
    }
    if (r.rawSamples.length === 0) {
      lines.push('（无原始样本序列）');
      lines.push('');
    }
    lines.push(`### ${index}.9 运行日志`);
    lines.push('');
    lines.push('```');
    lines.push(record.logText);
    lines.push('```');
    return lines.join('\n');
  }

  /** 表格 → Markdown */
  static tableMarkdown(t: ReportTable): string {
    let lines: string[] = [];
    lines.push(`| ${t.columns.join(' | ')} |`);
    let sep: string[] = [];
    for (let i: number = 0; i < t.columns.length; i++) {
      sep.push('---');
    }
    lines.push(`| ${sep.join(' | ')} |`);
    for (let i: number = 0; i < t.rows.length; i++) {
      let cells: string[] = [];
      for (let j: number = 0; j < t.rows[i].length; j++) {
        cells.push(t.rows[i][j].replace(/\|/g, '/').replace(/\n/g, ' '));
      }
      lines.push(`| ${cells.join(' | ')} |`);
    }
    return lines.join('\n');
  }

  /** 图表数据 → Markdown（类别轴或数值轴） */
  static figureMarkdown(g: ReportFigure): string {
    let lines: string[] = [];
    lines.push(`#### ${g.title}`);
    lines.push('');
    lines.push(`- 图表类型：${g.chartType}；横轴：${g.xLabel}；纵轴：${g.yLabel}`);
    if (g.note !== '') {
      lines.push(`- 绘图说明：${g.note}`);
    }
    lines.push('- 数据：');
    lines.push('');
    if (g.categories.length > 0) {
      let header: string[] = ['类别'];
      for (let s: number = 0; s < g.series.length; s++) {
        header.push(g.series[s].name);
        if (g.series[s].errors.length > 0) {
          header.push(`${g.series[s].name} 误差`);
        }
      }
      lines.push(`| ${header.join(' | ')} |`);
      let sep: string[] = [];
      for (let i: number = 0; i < header.length; i++) {
        sep.push('---');
      }
      lines.push(`| ${sep.join(' | ')} |`);
      for (let i: number = 0; i < g.categories.length; i++) {
        let cells: string[] = [g.categories[i]];
        for (let s: number = 0; s < g.series.length; s++) {
          cells.push(PaperReport.f(g.series[s].ys[i]));
          if (g.series[s].errors.length > 0) {
            cells.push(PaperReport.f(g.series[s].errors[i]));
          }
        }
        lines.push(`| ${cells.join(' | ')} |`);
      }
    } else if (g.series.length > 0) {
      let header: string[] = [g.xLabel];
      for (let s: number = 0; s < g.series.length; s++) {
        header.push(g.series[s].name);
      }
      lines.push(`| ${header.join(' | ')} |`);
      let sep: string[] = [];
      for (let i: number = 0; i < header.length; i++) {
        sep.push('---');
      }
      lines.push(`| ${sep.join(' | ')} |`);
      let xs: number[] = g.series[0].xs;
      for (let i: number = 0; i < xs.length; i++) {
        let cells: string[] = [PaperReport.f(xs[i])];
        for (let s: number = 0; s < g.series.length; s++) {
          cells.push(i < g.series[s].ys.length ? PaperReport.f(g.series[s].ys[i]) : '—');
        }
        lines.push(`| ${cells.join(' | ')} |`);
      }
    } else {
      lines.push('（无数据）');
    }
    return lines.join('\n');
  }

  /**
   * 原始数据 → 长表 CSV（series,index,value）
   */
  static rawCsv(record: ExperimentRecord, info: ExperimentInfo): string {
    let r: ExperimentResult = record.result();
    let lines: string[] = [];
    lines.push(`# ${info.title}；${record.startedAt}；种子 ${record.config().seed}`);
    lines.push('series,index,value');
    for (let i: number = 0; i < r.rawSamples.length && i < r.rawLabels.length; i++) {
      let series: number[] = r.rawSamples[i];
      for (let j: number = 0; j < series.length; j++) {
        lines.push(`"${r.rawLabels[i]}",${j + 1},${series[j]}`);
      }
    }
    return lines.join('\n');
  }

  private static f(v: number): string {
    if (Number.isNaN(v)) {
      return '—';
    }
    if (Number.isInteger(v)) {
      return `${v}`;
    }
    return `${Math.round(v * 10000) / 10000}`;
  }
}
