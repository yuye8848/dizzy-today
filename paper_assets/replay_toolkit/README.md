# FM3 离线同构回放管线（Phase 2 预备，2026-11-22）

目的：真机录制的原始 .mp4 在桌面端完整复跑现有分析（抽帧 → MediaPipe
关键点 → 轨迹构建 → v3 检测器/门控），使后续 A/B 实验（眼角旋转对齐、
EAR 眨眼掩码、帧间隔中位数口径、保边滤波）不再依赖约 40 分钟的出包回路。
**分析段不另写一份**：直接调用 app-src 现有 Dart 代码
（`framesFromJson` → `analyzeCapture` → `waveSidecar`），经 test harness
在 app-src 的临时副本里运行，规范仓库零改动。

## 管线构成

| 文件 | 作用 |
|---|---|
| `extract_frames.py` | 前半：mp4 → 按 `frame_sampling.dart planSamples` 同公式抽帧（默认路线 A build18 口径：目标 20 fps、上限 1200 帧、宽 ≤1280）→ OpenCV 取帧 → Python MediaPipe Tasks Face Landmarker（`face_landmarker.task` float16 v1，mediapipe 1.2.3，与步骤 12 同一模型同一版本）→ 按 `iris_adapter.dart` 同规则（5 点虹膜质心拟合、眼角 L 133/33、R 362/263、confidence 结构值 1.0/0.0）输出帧样本 |
| `harness/replay_harness_test.dart` | 后半：读帧样本 JSON，app 原版 `analyzeCapture` 在**两条门线**下各跑一遍（offline = 路线 A 生产口径 σ 门 0.09；live = 实时链 0.028），并用 app 原版 `framesIdentical` 计重复帧对 |
| `run_replay.sh` | 驱动：抽帧 → 生成 manifest → 把 app-src 复制到 `replay/.ws/` 临时副本、放入 harness、`flutter test` 执行 |
| `probe_mp4.py` | 链噪排查工具：编码参数报告 + 重复帧统计（见下） |
| `compare_step12.py` | 同构性对照：回放结果 vs 步骤 12 归档 series/scores 与核查重跑 scores |
| `evidence_step12/` | 2026-11-22 全集对照证据（comparison.json、results.json、run_meta.txt） |

## 产物（每条 clip）

- `<id>.frames.json`：帧样本文件，与 app `.wave.json` sidecar 的 `series`
  字段**同构**（`frameToJson` 格式：`{t, il, ir, cli, clo, cri, cro, c}`，
  归一化坐标或 null），可被 app 的 `framesFromJson` 逐字读回。
- `<id>.csv`：步骤 12 交换格式的 u 序列（`tMs,lx,ly,rx,ry`），供与归档
  series 直接 diff。
- `<id>.result.json`：分析结果，含 `offline` 与 `live` 两档，每档有
  σ̂_h、σ̂_v、validFps、rawFps、gateReason、sigma_gate（实际门线）、
  sigma_gate_value、三态（raw/display、双轴）、节拍数（双轴与合并）、
  主导快相方向（dir_h_image / dir_v_image）、有效帧比例；顶层另有
  `dup_pairs`（重复帧对，app 口径）。
- `<id>.wave.json`：app 原版 `waveSidecar` 写出的完整 sidecar（offline 档，
  带 replay extract 块标注来源为桌面回放）。

## 用法（二号机）

```bash
# 前置：把当前 app-src 同步到 replay 旁（见下方“坑”），或在本机项目根目录运行
cd /root/fm3/replay
APP_SRC_DIR=/root/fm3/replay/app-src-sync ./run_replay.sh <clips_dir> [out_dir]
# 链噪探针（--frames 给帧样本目录时附带重复帧统计）
/root/micromamba-root/envs/sc-env/bin/python probe_mp4.py <mp4或目录> \
    --frames <out_dir>/frames --out <out_dir>/probes
# 同构性对照（对步骤 12 资产）
/root/micromamba-root/envs/sc-env/bin/python compare_step12.py \
    --out <out_dir> --clips /root/fm3/validation/clips \
    --archived-series /root/fm3/validation/series \
    --archived-scores /root/fm3/validation/scores \
    --audit-scores /root/fm3/validation/scores_after
```

环境变量：`FM3_PY`（默认二号机 sc-env python）、`FLUTTER_BIN`（默认
`/root/dev-env/flutter/bin/flutter`）、`FM3_MODEL`（默认
`/root/fm3/models/face_landmarker.task`）、`TARGET_FPS / MAX_FRAMES /
MAX_WIDTH`（默认 20 / 1200 / 1280）、`APP_SRC_DIR`（默认 replay/ 的同级
app-src）。

**坑（2026-11-22 实测）**：二号机 `/root/fm3/app-src` 是路线 A 时代的
**旧副本**（4ec41f4，无 build18 门线字段），直接用它跑 harness 会编译
报错。运行前先把本机当前 app-src 同步到 `/root/fm3/replay/app-src-sync`
并以 `APP_SRC_DIR` 指过去；每次运行的实际分析代码由产物目录的
`run_meta.txt`（iris_capture.dart / iris_waveform_v3.dart 的 sha256）钉死。

## 同构边界（必须如实理解）

- **分析层同构（逐字）**：帧样本一旦产生，其后的轨迹构建、v3 检测、
  双轴门控、弃权语义、sidecar 序列化全部是 app 本体代码，与真机共用
  同一实现、同一门线常量。不存在“离线版检测器”。
- **抽帧/推理层不同构**：桌面端是 OpenCV seek + Python Tasks
  Landmarker；真机是 MediaMetadataRetriever（OPTION_CLOSEST）抽帧 +
  mediapipe_face_mesh 插件（FaceMeshModel.v2）推理。两者同属 MediaPipe
  人脸网格一族，但模型构建与数值路径不同，**不声称逐位一致**。
  码率、取帧精度（关键帧近似、重复帧）这类问题出在这一层，仍需真机
  诊断包定谳；本管线能做的是把这类问题在分析层的影响离线量化
  （如 probe 的重复率、退化档对照）。
- **真机帧的回放是精确的**：真机记录的 `.wave.json` sidecar 里存有全量
  帧样本，可直接喂给 harness（跳过抽帧段）——那一段不存在同构折损，
  是拿真机数据做分析层 A/B 的正确入口。

## 同构性验证结果（2026-11-22，步骤 12 全集 48 条）

分析代码：app-src d6d4603（build19），iris_capture.dart sha256
`deb5e298…`、iris_waveform_v3.dart sha256 `056cb70a…`（见
`evidence_step12/run_meta.txt`）。注意归档 series 本身就是当年用同一
Python 抽帧器产生的，所以 A 项验证的是**抽帧器复现性**；桌面与真机
插件的差异不在本集测量范围内（见同构边界）。

- **A 抽帧 agreement**：48 条 × 300 帧，mesh 有无不一致帧数 **0**；
  u 序列 RMSE 中位 **0.0**、最大 **0.0**（在归档 CSV 的 5 位小数精度下
  与归档 series 不可区分）。
- **B 打分 agreement（live 门线）**：与 2026-11-12 归档 scores、与
  2026-11-21 核查重跑 scores 均为 **48/48** 三态、门因、节拍全等；
  σ̂ 绝对差中位 0.0、最大 0.0（归档 5 位小数精度）；方向可比 12 条全等。
  即当前代码（含核查修复与 build18 门线拆分）在本集上复现归档结论，
  与核查轮“步骤 12 端到端口径不变”的定谳一致。
- **C 真值口径（offline 与 live 两档相同**，本集 σ̂ 均在 0.004 地板、
  门全开**）**：正例检出 **10/32**（1 Hz 5/6、2 Hz 5/10、3.5 Hz 0/10、
  5 Hz 0/6），阴性 **9/9** 干净，检出正例方向 **10/10**——与步骤 12
  报告头条数字逐项相同。高频全灭的原因不变：合成台实测行程仅
  0.017–0.028 u（链压缩），不是管线问题。
- **重复帧交叉验证**：bad_lowfps（12 fps 源按 20 fps 采样）的重复帧对，
  Dart harness（app `framesIdentical`）计 **120**，probe 的 Python
  复算计 **120**，与核查记录的 120/299 三方一致；该条 validFps 12.01、
  gate=lowFps，与核查诊断行逐字相同。

## probe 工具样例输出（步骤 12 片子）

- 常规正例：`h264 640x480 fps=30.0 stream≈240–265 kb/s kf_mean≈7.2–8.3 s dup=0`
- bad_codec_nys（CRF42 重压缩）：`stream=19 kb/s overall=22 kb/s`——码率
  比常规档低一个数量级，这正是拿真机原片量码率的意义：先量再改配置。
- bad_lowfps_nys：`fps=12.0 stream=315 kb/s keyframe_count=1 dup=120 (40.1%)`

二号机没有 ffprobe；probe 用 imageio-ffmpeg 自带 ffmpeg 二进制解析
（`FFMPEG_BIN` 可覆盖），所用工具记录在每个 probe.json 的 `tool` 字段。

## 后续 A/B 实验的接入方式

1. **分析层实验**（旋转对齐参考系、EAR 掩码、帧间隔中位数口径、保边
   滤波）：改动只应发生在“帧样本 → analyzeCapture 输入”之间或检测器
   内部的候选实现里。用同一批 `.frames.json`（步骤 12 全集 + 真机
   sidecar 导出的帧）跑现行版与候选版两个 harness 遍，对照
   result.json 的检出/方向/误报/σ̂——全程零出包。候选实现不得改
   app-src 生产代码；放在 replay/ 下以实验 harness 形式存在，赢了
   再走正常签批进 app。
2. **真机新录像**：录完先在手机上导出原片（或整条记录），mp4 走
   `run_replay.sh` 全链；sidecar 帧走 harness-only 路径做精确回放。
   两条路径的 σ̂ 差就是桌面链与真机链的实测差，逐条积累。
3. **抽帧层问题**（码率档位、OPTION_CLOSEST 精度）：离线只能测影响，
   改配置仍需一包真机诊断包一次验完，不要一轮一个想法。

## 已知未决

- 桌面 Tasks 模型与真机插件模型的数值差**未量化**：需要同一条真机
  录像同时拿插件帧（sidecar）与桌面回放帧做逐帧对照，等 Phase 1
  真机原片导出后即可测。
- 抽帧耗时：二号机约 35–50 秒/条（15 s 片、300 帧、CPU 推理），
  48 条全集约 35 分钟；批量 A/B 时可先降采样帧数做粗筛、胜出方案
  再全量复核。
- `run_replay.sh` 的 git HEAD 记录在同步副本无 .git 时为 unknown，
  以 run_meta.txt 的两个 sha256 为准。
