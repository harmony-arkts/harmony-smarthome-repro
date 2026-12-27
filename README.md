# 基于鸿蒙分布式软总线的智能家居低时延协同控制系统 V1.0

- 软件简称：鸿蒙智家低时延协同控制系统
- 公开版本：盲审匿名版

本目录用于公开完整 App 源码、实验复现代码、真实实验数据与结果。论文技术章节分别对应链路调度、行为预测、隐私协同与系统可用性；各实验的证据来源不同，请结合 `docs/EXPERIMENT_MAPPING.md` 阅读，不把仿真结果当作真实硬件独立测量。

## 目录

| 路径 | 内容 |
|---|---|
| `app/HarmonySmartHome/` | 完整 HarmonyOS ArkTS App 源码，签名配置为空模板 |
| `code/behavior/` | CASAS 行为段构建、LSTM-DQN、基线、温度校准、量化与评估 |
| `code/scale/` | 834 参数小模型、多家庭联邦训练、Dirichlet 抽样、RDP 记账 |
| `code/scheduling/` | 多链路离散事件仿真与敏感性分析 |
| `results/` | 真实生成的 JSON、CSV、图、模型与量化测量结果 |
| `scripts/` | 数据下载及分组复现脚本 |
| `docs/` | 实验口径、对应关系与公开说明 |

## 环境与复现

建议 Python 3.12。安装依赖：

```bash
python3 -m pip install -r requirements.txt
```

一键复现：

```bash
bash scripts/reproduce_all.sh
```

也可以分组执行：

```bash
bash scripts/download_data.sh
bash scripts/reproduce_behavior.sh
bash scripts/reproduce_scale.sh
bash scripts/reproduce_scheduling.sh
```

规模化实验默认使用 Apple MPS（如果可用）；可用 `DEVICE=cpu bash scripts/reproduce_scale.sh` 改为 CPU。完整复现包含 3 个随机种子和全部配置，耗时取决于设备。

## 原始数据说明

CASAS Aruba / Milan 原始事件流来自论文指定镜像：

- 数据集说明：Cook 等，CASAS 智能家居项目；
- 镜像：`dbouchabou/Fully-Convolutional-Network-Smart-Homes`；
- 本包记录的 `original_datasets.7z` SHA256：`409ddec6a829f9efa1ae563946eaa4c6aed3bb59badff06a77fc552e49e4578c`。

CASAS 当前官方记录（DOI：`10.5281/zenodo.15708568`）将数据集标注为 **CC BY 4.0**，允许在保留署名、许可证链接并注明改动的前提下分享和改编。本包为减少第三方数据重复托管和仓库体积，**不直接上传原始事件流及其可还原缓存**，而是提供下载、校验和预处理脚本。若后续附带原始数据或处理后的行为段，应同时保留上述许可与变更说明。

## 结果与代码版本

`results/` 中的数值均由本目录代码实际生成，未以论文原值作为训练目标。不同预处理边界、PyTorch 版本、CPU/MPS 后端和 RDP 实现可能带来差异；每个结果文件保留配置、随机种子、噪声乘子、耗时和原始指标，便于逐项核对。

当前代码与论文不一致或需要特别区分的地方，见 `docs/EXPERIMENT_MAPPING.md`。公开包不以“结果完全一致”为验收条件，而以来源清楚、参数完整、能够重新计算为准。

## App 构建

`app/HarmonySmartHome/build-profile.json5` 中的 `signingConfigs` 已置空。请在 DevEco Studio 中自行配置签名后构建，不要提交个人证书、口令或设备数据。公开模板使用匿名示例包名 `com.example.smarthome`，厂商为 `example`。

第三方组件与数据说明见 `THIRD_PARTY_NOTICES.md`。
