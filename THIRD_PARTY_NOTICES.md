# 第三方数据与组件说明

## CASAS

- 项目：WSU CASAS smart home project。
- 官方记录：https://doi.org/10.5281/zenodo.15708568 。
- 许可：官方 Zenodo 元数据标注为 **Creative Commons Attribution 4.0 International（CC BY 4.0）**，许可证全文见 https://creativecommons.org/licenses/by/4.0/ 。
- 引用：Cook D J, Crandall A S, Thomas B L, et al. CASAS: A smart home in a box[J]. Computer, 2013, 46(7): 62-69，DOI：`10.1109/MC.2012.328`。
- 镜像：https://github.com/dbouchabou/Fully-Convolutional-Network-Smart-Homes 。镜像仅作为下载来源，不改变数据权利与许可条件。
- 使用方式：通过 `scripts/download_data.sh` 下载并校验原始压缩包，本仓库不重复托管原始事件流及可还原缓存。
- 改动说明：复现代码对原始事件流执行行为段切分、清洗、窗口化、采样和格式转换，具体处理见 `code/behavior/`、`code/scale/` 及结果元数据。若公开原始数据或其衍生数据，应保留上述署名、许可证链接和改动说明。

## 调度复现工具

`code/scheduling/` 来自论文作者的调度仿真工具，其 README 说明了仿真参数、输出文件及与论文的对应关系。`sim_out_v1_Tth50` 为已弃用口径，未纳入本包。

## Python 组件

- PyTorch：模型训练与动态量化。
- NumPy / pandas：数组与表格处理。
- scikit-learn：分类指标计算。
- Matplotlib：结果绘图。
- dp-accounting：Rényi 差分隐私记账。
- py7zr：原始数据解压。
- psutil：独立进程内存测量。

各组件的许可证由其上游项目提供。本目录对源码的公开不改变第三方组件与数据的许可条件。

## App 构建模板

公开构建模板不包含签名文件、口令、个人署名或设备个人数据。
