# 上传 GitHub 的内容清单

## 应上传

| 路径 | 说明 |
|---|---|
| `app/HarmonySmartHome/` | 完整 App 源码，签名配置为空模板 |
| `code/` | 行为预测、规模化协同、调度仿真的复现代码 |
| `results/` | 本次实际生成的结果、模型、原始指标、图表和调度指令日志 |
| `data/device/` | 真机 ZIP、解压后的报告、CSV、日志及说明 |
| `scripts/` | 原始数据下载、校验和分组复现脚本 |
| `docs/` | 实验对应关系、真实结果摘要和使用说明 |
| `requirements.txt` | Python 依赖 |
| `README.md` | 项目入口与复现方法 |
| `THIRD_PARTY_NOTICES.md` | 第三方数据和组件说明 |
| `.gitignore` | 原始数据、缓存、密钥和构建产物排除规则 |
| `MANIFEST.sha256` | 文件完整性校验值 |

## 不上传

- `data/source/`、`data/processed/`、`data/_mirror/`：CASAS 原始事件流及可还原缓存。官方记录标注为 CC BY 4.0，但为避免重复托管第三方数据并控制仓库体积，本包只保留下载、校验和预处理脚本；若后续上传这些数据，须同时保留署名、许可证链接与改动说明。
- `.git/`、`.hvigor/`、`build/`、`node_modules/`、`oh_modules/`、`.idea/`、`.codebuddy/`、`__pycache__/`。
- 个人证书、`.p12`、`.cer`、`.p7b`、签名口令、签名 HAP、个人设备数据库与偏好设置。
- 早期版本的实验数据包：不能与本次真机结果混作同一版本。
- 论文正文、批注、教师个人信息及其他与复现无关的材料。

## 上传后要做的事

1. 将 GitHub 仓库地址填入论文 v0.9 中英文摘要的“仓库地址待补 / repository URL to be added”。
2. 在仓库首页保留本目录的 `README.md` 和 `docs/RESULTS_SUMMARY.md`，让评审先看到真实结果及与论文的差异。
3. 若补充处理后的 CASAS 行为段，请先确认数据方允许二次分发；否则继续保留下载脚本方式。
