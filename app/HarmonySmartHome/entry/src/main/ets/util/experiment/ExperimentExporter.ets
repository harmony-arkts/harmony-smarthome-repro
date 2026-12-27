import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { BusinessError, zlib } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ExperimentConfig, ExperimentInfo, ExperimentParam, ExperimentRecord, ExperimentResult } from '../../model/Models';
import { Stats } from './ExperimentTask';
import { LOG_TAG } from './LogTag';

const TAG: string = LOG_TAG;

function maxRawLength(result: ExperimentResult): number {
  let max: number = 0;
  for (let i: number = 0; i < result.rawSamples.length; i++) {
    max = Math.max(max, result.rawSamples[i].length);
  }
  return max;
}

function head(series: number[], count: number): string {
  let parts: string[] = [];
  for (let i: number = 0; i < Math.min(count, series.length); i++) {
    parts.push(`${Stats.round(series[i], 2)}`);
  }
  return parts.join(', ');
}

/**
 * 实验日志导出：
 * 1. 生成文本日志（含实验信息、配置、结果表格、结论、样本与运行日志）
 * 2. 生成样本 CSV
 * 3. 两份文件均写入应用沙箱（filesDir/experiments），再通过系统文件保存选择器另存到用户指定的位置
 */
export class ExperimentExporter {
  private static readonly SEPARATOR: string = '========================================';

  static formatTime(ts: number): string {
    let d: Date = new Date(ts);
    let p = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    return `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}_${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
  }

  static describeConfig(config: ExperimentConfig, deviceNames: string[]): string {
    let parts: string[] = [];
    parts.push(`参与设备：${deviceNames.length > 0 ? deviceNames.join('、') : '（未选择）'}`);
    parts.push(`重复次数 / 轮数：${config.repeats}`);
    if (config.mode !== '') {
      parts.push(`模式：${config.mode}`);
    }
    if (config.options.length > 0) {
      parts.push(`选项：${config.options.join('、')}`);
    }
    parts.push(`随机种子：${config.seed}`);
    return parts.join('；');
  }

  /**
   * 本次运行实际生效的实验参数（逐行），缺失项回落到论文默认值
   */
  static paramLines(info: ExperimentInfo, config: ExperimentConfig): string[] {
    let lines: string[] = [];
    let params: ExperimentParam[] = info.paramsFor(config.mode);
    for (let i: number = 0; i < params.length; i++) {
      let p: ExperimentParam = params[i];
      let v: number = i < config.paramValues.length && !Number.isNaN(config.paramValues[i]) ?
        config.paramValues[i] : p.defaultValue;
      let clamped: number = Math.min(p.max, Math.max(p.min, v));
      let source: string = clamped === p.defaultValue ? '（论文默认）' : '';
      lines.push(`${p.label}：${p.display(clamped)}${source}`);
    }
    return lines;
  }

  /**
   * 生成完整的文本实验日志
   */
  static buildLog(info: ExperimentInfo, record: ExperimentRecord, deviceNames: string[]): string {
    let result = record.result();
    let lines: string[] = [];
    lines.push(ExperimentExporter.SEPARATOR);
    lines.push('实验日志 · 基于鸿蒙分布式软总线的智能家居低时延协同控制系统');
    lines.push(ExperimentExporter.SEPARATOR);
    lines.push(`实验名称：${info.title}`);
    lines.push(`论文出处：${info.chapter}`);
    lines.push(`实验目的：${info.objective}`);
    lines.push(`实验方法：${info.method}`);
    lines.push(`开始时间：${record.startedAt}`);
    lines.push(`运行耗时：${record.durationMs} ms`);
    lines.push(`运行状态：${result.status}`);
    lines.push(`实验配置：${ExperimentExporter.describeConfig(record.config(), deviceNames)}`);
    lines.push('实验参数（实际生效值）：');
    for (let i: number = 0; i < result.configLines.length; i++) {
      lines.push(`  ${i + 1}. ${result.configLines[i]}`);
    }
    lines.push('----------------------------------------');
    lines.push('实验结果');
    lines.push('----------------------------------------');
    lines.push(result.columns.join(' | '));
    for (let i: number = 0; i < result.metrics.length; i++) {
      lines.push(result.metrics[i].cells.join(' | '));
    }
    if (result.metrics.length === 0) {
      lines.push('（尚无结果，实验可能被中途停止）');
    }
    lines.push('----------------------------------------');
    lines.push('结论与说明');
    lines.push('----------------------------------------');
    for (let i: number = 0; i < result.summary.length; i++) {
      lines.push(`- ${result.summary[i]}`);
    }
    lines.push('----------------------------------------');
    lines.push('实验数据（汇总样本：分组, 序号, 数值, 备注）');
    lines.push('----------------------------------------');
    for (let i: number = 0; i < result.samples.length; i++) {
      let s = result.samples[i];
      lines.push(`${s.group}, ${s.index}, ${s.value}, ${s.extra}`);
    }
    if (result.rawSamples.length > 0) {
      lines.push('----------------------------------------');
      lines.push('原始样本明细（每次重复的真实计算值）');
      lines.push('----------------------------------------');
      let total: number = 0;
      for (let i: number = 0; i < result.rawSamples.length; i++) {
        total += result.rawSamples[i].length;
      }
      lines.push(`共 ${result.rawSamples.length} 个序列、${total} 个原始样本`);
      let maxRows: number = Math.min(60, maxRawLength(result));
      for (let i: number = 0; i < result.rawSamples.length; i++) {
        let series: number[] = result.rawSamples[i];
        lines.push(`【${result.rawLabels[i]}】共 ${series.length} 个样本，均值 ${Stats.round(Stats.mean(series), 2)}，` +
          `最小 ${Stats.round(Stats.percentile(series, 0), 2)}，最大 ${Stats.round(Stats.percentile(series, 100), 2)}`);
        lines.push(`  前 ${Math.min(maxRows, series.length)} 个：${head(series, maxRows)}`);
      }
    }
    lines.push('----------------------------------------');
    lines.push('运行日志');
    lines.push('----------------------------------------');
    lines.push(record.logText);
    lines.push(ExperimentExporter.SEPARATOR);
    lines.push(`论文参考：${info.reference}`);
    lines.push(ExperimentExporter.SEPARATOR);
    return lines.join('\n');
  }

  /**
   * 生成 CSV：实验参数 + 汇总样本 + 结果表格 + 原始样本明细
   */
  static buildCsv(record: ExperimentRecord, info: ExperimentInfo): string {
    let result = record.result();
    let lines: string[] = [];
    lines.push('# 实验参数');
    let params: ExperimentParam[] = info.paramsFor(record.config().mode);
    let paramTexts: string[] = ExperimentExporter.paramLines(info, record.config());
    for (let i: number = 0; i < params.length; i++) {
      let full: string = i < paramTexts.length ? paramTexts[i] : `${params[i].label}：${params[i].display(params[i].defaultValue)}`;
      lines.push(`${params[i].label},${full.slice(params[i].label.length + 1)}`);
    }
    lines.push('');
    lines.push('# 实验样本');
    lines.push('group,index,value,extra');
    for (let i: number = 0; i < result.samples.length; i++) {
      let s = result.samples[i];
      lines.push(`${s.group},${s.index},${s.value},${s.extra}`);
    }
    lines.push('');
    lines.push('# 实验结果');
    lines.push(result.columns.join(','));
    for (let i: number = 0; i < result.metrics.length; i++) {
      lines.push(result.metrics[i].cells.join(','));
    }
    lines.push('');
    lines.push('# 原始样本明细');
    lines.push('series,sample_index,value');
    for (let i: number = 0; i < result.rawSamples.length; i++) {
      let series: number[] = result.rawSamples[i];
      for (let j: number = 0; j < series.length; j++) {
        lines.push(`"${result.rawLabels[i]}",${j + 1},${series[j]}`);
      }
    }
    return lines.join('\n');
  }

  /**
   * 确保沙箱目录存在，返回目录路径
   */
  static ensureDir(context: common.Context): string {
    let dir: string = context.filesDir + '/experiments';
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      hilog.warn(0x0000, TAG, 'mkdir failed: %{public}s', err.message);
    }
    return dir;
  }

  /**
   * 写入沙箱文件，返回文件路径；失败时返回空串
   */
  static writeSandbox(context: common.Context, fileName: string, content: string): string {
    let path: string = `${ExperimentExporter.ensureDir(context)}/${fileName}`;
    try {
      let file: fs.File = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, content);
      fs.closeSync(file);
      return path;
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      hilog.error(0x0000, TAG, 'write sandbox failed: %{public}s', err.message);
      return '';
    }
  }

  /**
   * 通过系统文件保存选择器另存文件；返回保存的 URI，用户取消时返回空串，失败时返回以"保存失败"开头的说明
   */
  static async saveWithPicker(context: common.Context, fileName: string, content: string,
    suffixChoices: string[] = []): Promise<string> {
    try {
      let viewPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      let options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [fileName];
      options.fileSuffixChoices = suffixChoices.length > 0 ? suffixChoices : ['文本文件(.txt)|.txt', 'CSV 文件(.csv)|.csv'];
      let uris: string[] = await viewPicker.save(options);
      if (uris.length === 0) {
        return '';
      }
      let file: fs.File = fs.openSync(uris[0], fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, content);
      fs.closeSync(file);
      return uris[0];
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      return `保存失败：${err.message}`;
    }
  }

  /**
   * 把沙箱中的已有文件通过保存选择器另存（二进制文件按分块读写复制，兼容选择器返回的 file://docs 文档 URI）
   * 返回保存的 URI；用户取消返回空串；失败返回以"保存失败"开头的说明
   */
  static async saveFileWithPicker(context: common.Context, fileName: string, sandboxPath: string,
    suffixChoices: string[]): Promise<string> {
    try {
      let viewPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      let options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [fileName];
      options.fileSuffixChoices = suffixChoices;
      let uris: string[] = await viewPicker.save(options);
      if (uris.length === 0) {
        return '';
      }
      ExperimentExporter.copyToUri(sandboxPath, uris[0]);
      return uris[0];
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      return `保存失败：${err.message}`;
    }
  }

  /**
   * 把沙箱文件按 1 MB 分块写入目标 URI（先打开为文件描述符，避免 copyFile 不支持文档 URI 的问题）
   */
  private static copyToUri(sandboxPath: string, uri: string): void {
    if (!fs.accessSync(sandboxPath)) {
      throw new Error('待保存的文件不存在');
    }
    let dest: fs.File = fs.openSync(uri, fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
    let src: fs.File | null = null;
    try {
      src = fs.openSync(sandboxPath, fs.OpenMode.READ_ONLY);
      let buffer: ArrayBuffer = new ArrayBuffer(1024 * 1024);
      let total: number = 0;
      let read: number = fs.readSync(src.fd, buffer);
      while (read > 0) {
        let chunk: ArrayBuffer = read === buffer.byteLength ? buffer : buffer.slice(0, read);
        fs.writeSync(dest.fd, chunk);
        total += read;
        read = fs.readSync(src.fd, buffer);
      }
      hilog.info(0x0000, TAG, 'saved %{public}d bytes to picker uri', total);
    } finally {
      if (src !== null) {
        fs.closeSync(src);
      }
      fs.closeSync(dest);
    }
  }

  /**
   * 在沙箱目录下写入文本文件，返回完整路径；失败返回空串
   */
  static writeTextFile(dir: string, fileName: string, content: string): string {
    let path: string = `${dir}/${fileName}`;
    try {
      let file: fs.File = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, content);
      fs.closeSync(file);
      return path;
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      hilog.error(0x0000, TAG, 'write text file failed: %{public}s', err.message);
      return '';
    }
  }

  /**
   * 在沙箱目录下创建子目录，返回其路径；失败返回空串
   */
  static makeSubDir(context: common.Context, name: string): string {
    let dir: string = `${ExperimentExporter.ensureDir(context)}/${name}`;
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
      return dir;
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      hilog.error(0x0000, TAG, 'mkdir failed: %{public}s', err.message);
      return '';
    }
  }

  /**
   * 把文件夹压缩为 zip，成功返回 true
   */
  static async zipFolder(dir: string, zipPath: string): Promise<boolean> {
    try {
      let options: zlib.Options = { level: zlib.CompressLevel.COMPRESS_LEVEL_DEFAULT_COMPRESSION };
      await zlib.compressFile(dir, zipPath, options);
      return true;
    } catch (e) {
      let err: BusinessError = e as BusinessError;
      hilog.error(0x0000, TAG, 'zip failed: %{public}s', err.message);
      return false;
    }
  }
}
