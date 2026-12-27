import { ExperimentInfo } from '../../model/Models';
import { DiscoveryExperiment } from './DiscoveryExperiment';
import { LatencyExperiment } from './LatencyExperiment';
import { ScheduleSimulation } from './ScheduleSimulation';
import { BehaviorExperiment } from './BehaviorExperiment';
import { PrivacyExperiment } from './PrivacyExperiment';
import { ScaleSimulation } from './ScaleSimulation';
import { AvailabilityExperiment } from './AvailabilityExperiment';

/**
 * 论文实验定义：与论文 3.3 / 4.3 / 5.3 节的实验一一对应
 */
export class ExperimentDefinitions {
  static readonly ALL: ExperimentInfo[] = ExperimentDefinitions.build();

  /** 按实验编号查找定义 */
  static findById(experimentId: string): ExperimentInfo | null {
    for (let i: number = 0; i < ExperimentDefinitions.ALL.length; i++) {
      if (ExperimentDefinitions.ALL[i].experimentId === experimentId) {
        return ExperimentDefinitions.ALL[i];
      }
    }
    return null;
  }

  private static build(): ExperimentInfo[] {
    let list: ExperimentInfo[] = [];

    let exp1: ExperimentInfo = new ExperimentInfo('exp1', '实验一：设备发现性能', '论文 3.3.1 节 · 表 3-6 / 图 3-6', '🔍');
    exp1.objective = '在相同网络环境下对比本文基于分布式软总线的方案与传统 mDNS 方案、蓝牙广播方案的设备发现时延。';
    exp1.method = '部署若干物联网终端，记录控制端从启动发现到发现全部设备所耗费的时间，重复测试多次取平均值并计算标准差。';
    exp1.reference = 'mDNS 3140 ± 460 ms，蓝牙广播 870 ± 110 ms，本文方案（DSoftBus）455 ± 62 ms，分别下降约 85.5% 与 48%。';
    exp1.metricNames = ['平均发现时延', '标准差', 'P95'];
    exp1.optionGroups = [DiscoveryExperiment.SCHEMES];
    exp1.paramGroups = [DiscoveryExperiment.PARAMS];
    exp1.defaultRepeats = [100];
    exp1.repeatLabels = ['重复测试次数'];
    exp1.paperTables = ['表 3-6 设备发现时延对比'];
    exp1.paperFigures = ['图 3-6 设备发现时延对比'];
    exp1.paperSections = ['3.3.1 节'];
    list.push(exp1);

    let exp2: ExperimentInfo = new ExperimentInfo('exp2', '实验二：控制指令时延', '论文 3.3.2 节 · 表 3-7；3.3.3 节 · 表 3-8 ~ 3-11', '⚡');
    exp2.objective = '测量端到端控制指令时延（控制端发出指令至收到执行端确认的一次往返），并通过离散事件仿真验证多链路调度在链路劣化时的效果。';
    exp2.method = 'A：覆盖同设备进程间、同局域网跨设备、云端转发、点对点离线四种场景，每种场景重复多次；' +
      'B：以 100 ms 为步长、单次 180 s，对比固定单链路、轮询切换、贪心择优、仅阈值切换与本文方法在三种链路场景下的 P95 / P99 时延、丢包率与切换次数。';
    exp2.reference = '本文 / 传统：进程间 0.7 / 7.4 ms，局域网 4.5 / 46.8 ms，云端 52.3 / 338.0 ms，离线 22.8 / 2100.0 ms；' +
      '仿真中多链路调度使 P95 时延较固定单链路下降 38.0% 至 81.3%。';
    exp2.metricNames = ['往返时延', 'P95 / P99 时延', '丢包率', '切换次数'];
    exp2.modes = ['A. 四种通信场景时延对比', 'B. 多链路调度策略仿真', 'C. 参数敏感性分析 · 表 3-12'];
    exp2.optionGroups = [LatencyExperiment.SCENARIOS, ScheduleSimulation.SCENARIOS, ScheduleSimulation.SCENARIOS];
    exp2.paramGroups = [LatencyExperiment.PARAMS, ScheduleSimulation.PARAMS, ScheduleSimulation.PARAMS];
    exp2.defaultRepeats = [200, 30, 30];
    exp2.repeatLabels = ['每场景重复次数', '随机种子数（每种子 15 次仿真）', '随机种子数（每档每场景的重复次数）'];
    exp2.paperTables = ['表 3-7 端到端控制指令时延对比', '表 3-8 仿真参数设置', '表 3-10 三种场景下各方案的仿真结果', '表 3-11 Wilcoxon 符号秩检验结果', '表 3-12 不同探测噪声下冷却期的作用'];
    exp2.paperFigures = ['图 3-7 端到端控制指令时延对比', '图 3-8 各方案的 P95 时延与丢包率', '图 3-9 周期干扰场景下端到端时延随时间的变化'];
    exp2.paperSections = ['3.3.2 节', '3.3.3 节', '3.3.4 节'];
    exp2.paperTablesByMode = [['表 3-7 端到端控制指令时延对比'], ['表 3-8 仿真参数设置', '表 3-10 三种场景下各方案的仿真结果', '表 3-11 Wilcoxon 符号秩检验结果'],
      ['表 3-12 不同探测噪声下冷却期的作用']];
    exp2.paperFiguresByMode = [['图 3-7 端到端控制指令时延对比'], ['图 3-8 各方案的 P95 时延与丢包率', '图 3-9 周期干扰场景下端到端时延随时间的变化'], []];
    exp2.paperSectionsByMode = [['3.3.2 节'], ['3.3.3 节'], ['3.3.4 节']];
    exp2.method = 'A：覆盖同设备进程间、同局域网跨设备、云端转发、点对点离线四种场景，每种场景重复多次；' +
      'B：以 100 ms 为步长、单次 180 s，对比固定单链路、轮询切换、贪心择优、仅阈值切换与本文方法在三种链路场景下的 P95 / P99 时延、丢包率与切换次数；' +
      'C：在其余参数不变的情况下扫描探测噪声标准差（0.2/0.15、0.5/0.5、1.0/1.0）、切换阈值 θ（0.02~0.20）与冷却期（0~10 s），考察冷却期起作用的条件。';
    list.push(exp2);

    let exp3: ExperimentInfo = new ExperimentInfo('exp3', '实验三：行为预测精度', '论文 4.3.1 节 · 表 4-5 / 图 4-4', '🧠');
    exp3.objective = '评估端侧行为预测模型的精度与推理性能，验证 LSTM 时序编码与 DQN 决策优化各自的贡献。';
    exp3.method = '在行为数据集上按时间顺序划分训练集（前 80%）与测试集（后 20%），以最近 10 次操作为窗口预测下一步操作，' +
      '对比规则引擎、单一 DQN、单一 LSTM 与 LSTM-DQN 混合模型的准确率、精确率、召回率、F1，并实测端侧推理时延。';
    exp3.reference = '规则引擎 61.5% / F1 0.56，单一 DQN 80.2% / 0.77，单一 LSTM 83.4% / 0.80，本文 LSTM-DQN 86.9% / 0.84；端侧推理时延约 41 ms。';
    exp3.metricNames = ['准确率', '精确率', '召回率', 'F1', '推理时延'];
    exp3.optionGroups = [BehaviorExperiment.MODELS];
    exp3.paramGroups = [BehaviorExperiment.PARAMS];
    exp3.defaultRepeats = [500];
    exp3.repeatLabels = ['训练轮次（论文：约 500 轮）'];
    exp3.paperTables = ['表 4-5 行为预测精度对比'];
    exp3.paperFigures = ['图 4-4 行为预测精度对比', '图 4-3 模型训练收敛曲线'];
    exp3.paperSections = ['4.3.1 节', '4.3.2 节'];
    list.push(exp3);

    let exp4: ExperimentInfo = new ExperimentInfo('exp4', '实验四：隐私保护效果', '论文 5.3 节 · 表 5-3 / 图 5-2', '🔒');
    exp4.objective = '采用成员推理攻击衡量联邦学习与差分隐私对行为预测模型的隐私保护效果。';
    exp4.method = '以所选设备作为参与联邦训练的家庭终端，每轮本地训练 5 个 epoch 后上传模型更新，服务器执行联邦平均；' +
      '差分隐私方案在上传前对更新做 L2 范数裁剪并注入高斯噪声。攻击者以训练样本为成员、测试样本为非成员，' +
      '训练损失阈值二分类器进行区分，以一半样本校准阈值、另一半评估，指标为平衡准确率。';
    exp4.reference = '无保护集中训练 88.4% / 73.8%，仅联邦学习 87.0% / 62.5%，联邦 + 差分隐私 ε=1.0 86.4% / 52.1%，ε=0.1 82.7% / 50.7%（模型准确率 / 攻击成功率）。';
    exp4.metricNames = ['模型准确率', '攻击成功率', '宏 F1', '样本级 / 家庭级攻击', '上行通信量'];
    exp4.modes = ['原型实验 · 表 5-3', 'A. 主结果 · 表 5-4', 'B. 规模化分析 · 图 5-4'];
    exp4.optionGroups = [PrivacyExperiment.SCHEMES, [], ScaleSimulation.ANALYSES];
    exp4.paramGroups = [PrivacyExperiment.PARAMS, ScaleSimulation.PARAMS, ScaleSimulation.PARAMS];
    exp4.defaultRepeats = [50, 30, 30];
    exp4.repeatLabels = ['全局迭代轮数（论文：50 轮）', '全局迭代轮数（论文：30 轮）', '全局迭代轮数（论文：30 轮）'];
    exp4.paperTables = ['表 5-3 隐私保护效果对比', '表 5-4 多家庭协同训练仿真主结果'];
    exp4.paperFigures = ['图 5-2 隐私保护效果对比', '图 5-4 多家庭协同训练规模化仿真结果'];
    exp4.paperSections = ['5.3 节', '5.3.3 节'];
    exp4.paperTablesByMode = [['表 5-3 隐私保护效果对比'], ['表 5-4 多家庭协同训练仿真主结果'], ['表 5-4 多家庭协同训练仿真主结果']];
    exp4.paperFiguresByMode = [['图 5-2 隐私保护效果对比'], ['图 5-4(b)(e)(f)'], ['图 5-4(a)(b)(c)(d)']];
    exp4.paperSectionsByMode = [['5.3 节'], ['5.3.3 节'], ['5.3.3 节']];
    exp4.method = '原型实验：以所选设备作为参与联邦训练的家庭终端，每轮本地训练后上传模型更新，服务器执行联邦平均；' +
      '差分隐私方案在上传前对更新做 L2 范数裁剪并注入高斯噪声；攻击者以训练样本为成员、测试样本为非成员，训练损失阈值二分类器进行区分，指标为平衡准确率。' +
      '规模化仿真：K 个虚拟家庭按 Dirichlet(α) 抽取类别比例后从两栋住宅的样本库采样本地数据，客户端级差分隐私的噪声乘子由 Rényi 差分隐私记账在预算 (ε, δ) 下反解，' +
      '考察家庭在线率、数据非独立同分布程度、参与规模与隐私预算对协同训练的影响，并评估样本级与家庭级成员推理攻击。';
    list.push(exp4);

    let exp5: ExperimentInfo = new ExperimentInfo('exp5', '实验五：系统可用性', '论文 5.3.1 节 · 图 5-3；5.3.2 节消融', '📈');
    exp5.objective = '评估系统的长期运行稳定性，并通过"依赖云端转发"的消融验证超级终端本地直连对离线可用性的贡献。';
    exp5.method = '系统连续运行 168 小时，期间模拟常规的设备控制、场景联动与行为预测操作，按小时粒度记录可用性；' +
      '网络抖动与家庭网络中断按随机过程注入，本文方案依靠链路切换与点对点备用通道恢复，消融方案需等待网络恢复并经云端重新接入。';
    exp5.reference = '连续运行 168 小时平均可用性 99.93%；移除本地直连后点对点离线控制时延由 22.8 ms 增至 2100 ms。';
    exp5.metricNames = ['平均可用性', '总不可用时长', '最低小时可用性'];
    exp5.optionGroups = [[]];
    exp5.paramGroups = [AvailabilityExperiment.PARAMS];
    exp5.defaultRepeats = [168];
    exp5.repeatLabels = ['连续运行时长（小时）'];
    exp5.paperTables = [];
    exp5.paperFigures = ['图 5-3 系统连续运行可用性趋势'];
    exp5.paperSections = ['5.3.1 节', '5.3.2 节'];
    list.push(exp5);

    return list;
  }
}
