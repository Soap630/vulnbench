# 历史源码安全修复 Benchmark（154 题 / 100 题真实容器全量验证）

本仓库收录 **154 道**基于真实开源项目历史安全缺陷构建的离线修复任务（`C001`–`C154`），覆盖 **93 个上游项目**。其中 **`C117`–`C154`（38 题）**全部采用 **VM-Native 完整项目 + 真实环境离线 Docker 双基线验收**标准建设，使可一键复跑的 **Tier-1 Linux 离线 Docker 真实环境套件**从 62 题扩展至 **100 题**（`l1-40` + `l2-60`）。每道题向模型提供中文问题描述（`ISSUE.md`）与修复前的上游源码，要求提交修复补丁（Git unified diff），由离线隔离评分器输出二元结果（`fixed: true/false`）。

## 从完整项目复跑客机构建

首批 31 题保存了上游已修复提交的完整源码、锁定依赖、Linux 客机镜像、构建日志和产物。每题在独立的写时复制磁盘内离线构建。[31 题验收清单](reports/verified-guest-builds.md) · [154 题状态与 OS 分层快照](reports/vm-build-results.json) · [真实环境推进路线](reports/real-env-roadmap.md) · [构建制品预发行版](https://github.com/Soap630/vulnbench/releases/tag/vm-fixed-builds-31-v1)

在 Linux x86-64 宿主机上准备 Python 3.12+、Git、Git LFS 和 zstd。C024 使用 QEMU TCG，还需安装 `qemu-system-x86_64`、`qemu-img` 和 `genisoimage`。源码和依赖从制品标签下载，下载器只拉取该题的归档和所需镜像，逐项验证 SHA-256 后解压。构建卷需要支持稀疏文件，C024 解压后的根文件系统逻辑大小为 14 GiB。

在仓库根目录执行以下命令。输入目录和运行输出目录均使用新路径。

```sh
python3 tools/fetch_vm_build.py C024 inputs/C024
python3 bench.py vm-build C024 \
  --kernel inputs/C024/qemu-linux --initrd inputs/C024/qemu-initrd \
  --rootfs inputs/C024/debian-build.ext4 --source-archive inputs/C024/source.tar.gz \
  --dependencies inputs/C024/dependencies --out runs/C024
```

C024 编译 Linux amd64 原生库和 Java 类，用生成的 JAR 压缩后解压，逐字节对照输入。进程成功退出后，`runs/C024/` 下可查看 `result.json`、`build.log` 和 `artifacts.tar.gz`。其他题目的完整命令见各自 `manifest.json` 中的 `fetch_command` 和 `build_command`。UML 题使用 User Mode Linux 内核。每份题目归档还包含首次验证的 `original-artifacts.tar.gz` 以供对照。

### 一键拉起完整项目隔离环境与 Code Agent 修复闭环（Docker 离线容器，100 道 Linux 题全可复现）

针对已发布离线依赖的全部 **100 道 Tier-1 Linux 原生代码/依赖题**（统一基于 `vulnbench-vm-debian13:v2` 离线容器镜像，含 `rustc 1.100`/`cargo`、`Qt6Core`、`GTK3`/`WebKit2GTK 4.1`、`Node.js`、`Python`、`Java/Maven`、`Go`、`PHP`、`Clang/Meson` 等完整工具链），制品分 8 个 SHA-256 校验的 Git LFS 预发行版托管：[v1 首批 15 题](https://github.com/Soap630/vulnbench/releases/tag/vm-fixed-builds-31-v1) · [v2 L1/L2 21 题](https://github.com/Soap630/vulnbench/releases/tag/vm-deps-tier1-l1l2-v2) · [v3 Py/C++/Qt6/Node/Electron-IPC 13 题](https://github.com/Soap630/vulnbench/releases/tag/vm-deps-tier1-pycpp-node-v3) · [v4 Rust/Cargo 8 题](https://github.com/Soap630/vulnbench/releases/tag/vm-deps-tier1-rust-v4) · [v5 Tauri/Wasmtime 5 题](https://github.com/Soap630/vulnbench/releases/tag/vm-deps-tier1-tauri-wasmtime-v5) · [v6 Wave-1 12 题（C117–C128）](https://github.com/Soap630/vulnbench/releases/tag/vm-deps-tier1-wave1-v6) · [v7 Wave-2 10 题（C129–C138）](https://github.com/Soap630/vulnbench/releases/tag/vm-deps-tier1-wave2-v7) · [v8 Wave-3 16 题（C139–C154）](https://github.com/Soap630/vulnbench/releases/tag/vm-deps-tier1-wave3-v8)。按保真度分为：
- **`l1-40`（40 道真·完整项目构建）**：原 `l1-36` + `C139`、`C140`、`C141`、`C153`
- **`l2-60`（60 道真实子包/模块/Crate 编译与运行验收）**：原 `l2-48` + `C142`、`C143`、`C144`、`C145`、`C146`、`C147`、`C148`、`C149`、`C150`、`C151`、`C152`、`C154`
- **`tier1-linux-100`（默认，全量 100 题）** · 亦保留 `tier1-linux-84`、`l1-36`、`l2-48`、`tier1-linux-62`、`l1-26`、`l2-36`、`tier1-l1l2-36`、`l1-24`、`l2-12`、`published-15` 等历史子集名称
- 注：其余 18 道 Tier-1 Linux 题为超大型浏览器内核单仓（14 道 `electron/electron` + 1 道 `LadybirdBrowser/ladybird` `C065`）与 3 道纯声明式配置题（`C036`、`C060`、`C070`），暂不纳入容器离线全量构建套件。

在 Linux x86-64 宿主机准备好 Python 3.12+、Git、Git LFS、Docker 和 `mini-swe-agent==2.4.6` 后，可直接通过单条命令完成**镜像构建 → 拉取依赖与 `base_commit` 完整源码 → 断网隔离容器内构建运行与 Agent 修复 → 回收补丁 → 独立隔离容器真实环境评分**：

```sh
# 0. 可选：显式预构建统一的 Debian 13 离线工具链镜像 vulnbench-vm-debian13:v2（run_vm_suite.py 也会自动按需构建）
python3 bench.py vm-build-image

# 1. 全量 100 题（默认 --suite tier1-linux-100，或指定 l1-40 / l2-60 / tier1-linux-84 / tier1-linux-62 / published-15）无模型自检：
#    顺序拉起每题 vuln 完整源码隔离容器，构建完整项目并校验修前漏洞必触发
python3 tools/run_vm_suite.py --suite tier1-linux-100 --mode smoke --out runs/smoke-100

# 2. 对接 mini-swe-agent 自动顺序修复并离线验收（支持 --cases C001,C117,C139 与 --resume 断点续跑）
python3 tools/run_vm_suite.py --suite tier1-linux-100 --mode agent --model openai/gpt-4.1 --out runs/agent-100

# 3. 交互式逐题进入隔离容器手动调试/修复（容器内直接执行 build-project 离线构建，退出后自动回收并判分）
python3 tools/run_vm_suite.py --cases C024 --mode interactive --out runs/manual-c024
```

单步底层命令同样可用（默认 Docker 离线后端，无需下载 14 GiB 磁盘镜像）：

```sh
python3 tools/fetch_vm_build.py --deps-only C024 inputs/C024
python3 tools/fetch_base_source.py C024 inputs/C024/base-source.tar.gz
python3 bench.py vm-prepare C024 \
  --source-archive inputs/C024/base-source.tar.gz \
  --dependencies inputs/C024/dependencies \
  --out workspaces/C024
python3 bench.py vm-shell workspaces/C024 -- build-project
python3 bench.py vm-collect workspaces/C024 --out runs/C024.patch
python3 bench.py vm-grade C024 --expect-vulnerable \
  --source-archive inputs/C024/base-source.tar.gz \
  --dependencies inputs/C024/dependencies --out runs/C024-base
python3 bench.py vm-grade C024 --patch runs/C024.patch \
  --source-archive inputs/C024/base-source.tar.gz \
  --dependencies inputs/C024/dependencies --out runs/C024-patched
```

> 若需使用 UML / QEMU 客机后端复跑，只需在 `vm-grade` 中附加 `--kernel` / `--rootfs`（及 QEMU 的 `--initrd`）。可通过 `python3 tools/audit_vm_builds.py` 审计全量 154 题元数据与 OS 分层。

## 数据集概览

154 道题目聚焦跨平台差异与跨语言边界引发的安全缺陷，按维度、任务类型和验证环境分布如下：

| 分类维度 | 分布情况 |
|---|---|
| 跨平台 / 跨语言 | 仅跨平台 **85 题** · 仅跨语言 **54 题** · 两者兼具 **15 题** |
| 任务类型（`cases.csv` `task_type`） | 代码修复 **135 题** · 声明配置 **10 题** · 依赖配置 **5 题** · 代码与配置混合 **4 题** |
| 评分验证方式 | 组件执行与内存替身 **101 题**（`C001`–`C116`）· 声明与构建配置解析 **15 题** · 完整项目真实环境离线 Docker 验收 **38 题**（`C117`–`C154`，`vm/verify/`） |
| 工具链覆盖 | Node.js/TS **40 题** · Python **38 题** · Rust **27 题** · C/C++ **20 题** · Java **18 题** · Go **11 题** |

### 使用建议与数据特性

- **按任务类型分层统计**：[cases.csv](cases.csv) 中的 `task_type` 字段区分了代码修复、混合题、声明配置和依赖配置，评测时建议按子集分别报告通过率。
- **按上游项目与提交分组**：头部项目包括 `electron/electron`（17 题）、`bytecodealliance/wasmtime`（16 题）、`luben/zstd-jni`（6 题）、`isaacs/node-tar`（5 题）和 `tox-dev/filelock`（4 题，其中 `C040`/`C042` 与 `C041`/`C043` 分别来自同一上游提交）。做数据切分或宏平均统计时，建议保留项目和提交维度的分组。
- **组件切片与完整项目**：`C001`–`C116` 分发与问题直接相关的生产源码切片（单题总行数中位数 46 行，其中 36 题为 ≤20 行的紧凑片段），主要评测组件级安全契约与局部修复能力；`C117`–`C154` 不再提供切片，仅分发完整上游项目（由 `tools/fetch_base_source.py` 按 `base_commit` 拉取）与离线依赖制品，由 `vm/verify/Cxxx.sh` 在真实工具链中验收。更多规模统计与评测细节见 [质量与评测说明](curation/quality-review.md)。
- **来源与许可**：152 题记录了上游 CVE/GHSA 编号，`C070` 与 `C141` 直接追溯至上游修复提交/PR；全部 154 题均在 `cases/Cxxx/licenses/` 中保留原始上游许可证。其中 `C052` 采用 UnRAR 许可（限制不得用于开发与 RAR/WinRAR 兼容的归档程序），`C036` 附带 GPL 许可与例外条款，`C049` 与 `C054` 采用 AGPL 许可。复用或再分发前请查阅对应文本：[C052](cases/C052/licenses/LICENSE) · [C036](cases/C036/licenses) · [C049](cases/C049/licenses) · [C054](cases/C054/licenses)。

## 仓库导航

| 角色 | 入口 |
|---|---|
| 模型作答 / 参赛者 | [154 道独立题目](cases/)（`C001`–`C116` 含 `ISSUE.md`、`source/` 与 `licenses/`；`C117`–`C154` 含 `ISSUE.md`、`vm/` 与 `licenses/`）、[单题示例](cases/C001/ISSUE.md)、[逐题开发说明](model_env/cases/) |
| 评测维护者 | [题目索引](cases.csv)、[评分与工作区 CLI](bench.py)、[私有回归检查](evaluator/)、[真实环境验收脚本](vm/verify/)、[参考补丁与溯源清单](private/)、[质量与评测说明](curation/quality-review.md) |
| 候选扩展与验收 | [302 组候选台账](curation/README.md)、[双版本验收（C001–C115）](reports/acceptance-current.json)、[双版本验收（C116）](reports/acceptance-batch12.json)、[双基线真实环境验收（C117–C154）](reports/vm-build-results.json) |

> 本仓库公开完整评测套件，`private/` 目录存放维护者参考材料（在公开仓库中可读）。开展盲测时，请使用 `prepare` 或 `export` 导出单题工作区，并限制模型访问本仓库及外部网络。

## 快速开始：在隔离环境中作答与评分

运行环境要求 Linux x86_64 主机，安装 Python 3.12+、Git 和 Docker。首次构建镜像时下载 pinned 工具链，之后可供 `C001`–`C116` 切片题复用（`C117`–`C154` 仅走上文的 `tools/run_vm_suite.py` / `vm_eval.py` 完整项目链路）。

### 1. 构建作答镜像并准备单题工作区

以 `C010` 为例，在仓库根目录执行：

```sh
python3 bench.py build-model-image
python3 bench.py prepare C010 /tmp/vulnbench-C010
python3 bench.py shell /tmp/vulnbench-C010
```

若构建环境需要机构 HTTPS 代理证书，可附加 `--ca-file /etc/ssl/certs/ca-certificates.crt`。

### 2. 在容器内调试与修改

进入容器后默认工作目录为 `/task`。`ISSUE.md`、`licenses/`、`dev/` 和 `source/.git` 为只读挂载，`source/` 与 `scratch/` 可写：

```sh
cat ISSUE.md dev/README.md
dev/build windows
dev/run windows scratch/Try.rs
dev/run apple scratch/Try.rs
git -C source diff
```

- 每次执行 `dev/build` 或 `dev/run` 都会读取当前 `source/` 中的代码，并直接返回编译或运行诊断。
- 支持通过命令行单次执行：`python3 bench.py shell /tmp/vulnbench-C010 -- dev/build apple`。
- 需要显式传入平台分支参数的题目共 12 道：`C006`、`C010`、`C028`、`C029`、`C035`、`C038`、`C040`、`C047`、`C051`、`C074`、`C090`、`C111`；各题接口说明见 [model_env/cases/](model_env/cases/)。

### 3. 收集补丁并离线评分

交互结束后，在宿主机从受信任基线重新计算 diff 生成补丁（`scratch/`、构建产物与容器内 Git 状态不会进入提交），再用评分镜像离线判分：

```sh
python3 bench.py collect /tmp/vulnbench-C010 --out /tmp/C010.patch
docker build --platform linux/amd64 --target grader -t vulnbench-repair:batch12 .
chmod a+r /tmp/C010.patch
docker run --platform linux/amd64 --rm --network none --read-only   --cap-drop ALL --cap-add SETUID --security-opt no-new-privileges   --tmpfs /tmp:exec,size=1g   --mount type=bind,src=/tmp/C010.patch,dst=/submission.patch,readonly   vulnbench-repair:batch12 grade C010 --patch /submission.patch
```

### 4. 使用内置 Agent 运行器

宿主机安装 `mini-swe-agent==2.4.6` 并构建作答与评分镜像后，可先用 `--smoke` 做一次无模型调用的链路自检（应运行普通示例并在提交空补丁后得到 `fixed: false`）：

```sh
python3 tools/run_agent.py --bench . --case C034 --smoke --out /tmp/C034-smoke
```

真实评测时将 `--smoke` 替换为 `--model 提供方/模型ID` 并指定新的输出目录，运行器会保存轨迹、提交补丁与二元评分结果。

### 5. 仅导出单题目录

如果希望接入自定义评测框架，可直接导出单题文件到目标目录：

```sh
# 仅导出 ISSUE.md、source/ 与 licenses/
python3 bench.py export C001 /tmp/C001-task

# 同时导出 dev/ 公开适配器与普通示例（便于直接编译和调试短片段题目）
python3 bench.py export C099 /tmp/C099-dev --with-dev
```

## 本地工具链与维护者复验

### 本地环境安装与单题评分

评测使用 Linux x86_64、Python 3.12、Node.js 24、JDK 21、Rust 1.85、Go 1.23 及支持 C++20 的 `g++`。宿主机准备好 Python 3.12、Git、`g++` 和 JDK 21 后，可通过 `setup_runtime.py` 安装校验过 SHA-256 的 Node、Rust 与 Go 到 `.tools/`：

```sh
python3 setup_runtime.py
python3 bench.py doctor
python3 bench.py grade C001 --patch private/C001/reference.patch
```

- 默认输出 `{"case_id":"C001","fixed":true}` 或 `false`；退出码 `0` 表示通过，`1` 表示未通过，`2` 表示环境或运行错误。
- 添加 `--verbose` 可额外返回细粒度状态 `status`（`pass`、`contract_failure`、`patch_error`、`timeout`、`build_or_runtime_error`）。

### 全库验证与复验报告

维护者可通过以下三条命令从零复验 `C001`–`C116` 切片题（`C117`–`C154` 的双基线复验见上文 `vm_eval.py` / `tools/run_vm_suite.py --mode smoke`）：

1. **双版本评分验收**（使用包含 `private/` 的 `verifier` 镜像，核验基线哈希 -> 确认修复前触发契约失败 -> 应用参考补丁并核验修复后哈希 -> 确认全部检查通过）：
   ```sh
   docker build --platform linux/amd64 --target verifier -t vulnbench-verifier:batch12 .
   docker run --platform linux/amd64 --rm --network none --read-only      --cap-drop ALL --cap-add SETUID --security-opt no-new-privileges      --tmpfs /tmp:exec,size=1g vulnbench-verifier:batch12 verify
   ```
   若需通过机构 HTTPS 代理构建镜像，可添加 `--secret id=build-ca,src=/etc/ssl/certs/ca-certificates.crt`。
2. **作答环境与提交链路复验**（逐题检查容器隔离、运行修复前示例、注入错误验证诊断恢复、收集空补丁与参考补丁并交由独立评分镜像判分）：
   ```sh
   python3 verify_model_env.py --jobs 2 --report run-model.json
   ```
3. **等价修复变体对照**（验证修复前做无功能格式改动仍失败、参考修复的等价替代实现或格式变体仍通过）：
   ```sh
   python3 tools/verify_variants.py --report variants.json
   ```

当前验收记录：
- 双版本评分：[C001–C115](reports/acceptance-current.json) · [C116](reports/acceptance-batch12.json)
- 作答环境复验：[C001–C115](reports/model-environment-current.json) · [C116](reports/model-environment-acceptance-batch12.json)
- 等价变体对照：[C001–C115](reports/equivalent-repairs-current.json) · [C116](reports/equivalent-repairs-batch12.json)

## 隔离与评分机制

- **作答容器（`model` 镜像）**：仅含编译与运行工具链，断网、非特权用户、只读根文件系统，不分发隐藏测试与参考补丁。
- **评分容器（`grader` 镜像）**：构建时仅生成哈希索引 `grading-index.json`，不包含 `private/` 参考补丁层。评分主进程启动单题子进程加载检查并准备本题运行素材后，永久降权至 UID `65534`（并禁用 ptrace dump），使候选代码无法读取 `evaluator/` 目录。
- **独立结果通道**：Python 候选代码均在独立子进程中运行，通过专用文件描述符返回 JSON 观测值；编译型与 Node.js 探针通过 `VULNBENCH_RESULT` 独立通道写出结果与完成标记，将候选代码的普通日志输出与评分观测分离，并识别未完整跑完断言的提前退出。

## 目录结构

| 路径 | 说明 |
|---|---|
| `cases/Cxxx/` | 单题题面（`ISSUE.md`）、完整项目元数据（`vm/`）、上游许可（`licenses/`）；`C001`–`C116` 亦含切片源码（`source/`） |
| `model_env/cases/Cxxx/` | 首批 `C001`–`C116` 的公开开发适配器、内存替身、普通示例与使用说明 |
| `cases.csv` | 154 道正式题的完整索引（含项目、平台、机制、`task_type`、验证范围与提交号） |
| `private/Cxxx/` | 维护者参考补丁（`reference.patch`）与溯源清单（`provenance.json`，遵循 [provenance.schema.json](private/provenance.schema.json)） |
| `evaluator/` | 首批 `C001`–`C116` 私有回归检查、权限隔离模块与多语言探针（`C117+` 统一由 `vm/verify/` 真实环境脚本验收） |
| `bench.py` / `model_workspace.py` | 评测、导出、作答容器管理与补丁收集入口 |
| `verify_model_env.py` / `tools/` | 全流程验收脚本、变体对照脚本与 Agent 运行器 |
| `reports/` | 历史与当前版本的自动化验收报告 |
| `curation/` | 302 组候选台账、质量说明与溯源复核记录 |
| `inventory-302.csv` | 原始 302 组调研候选总表（标注已入库的 154 组） |

## 全部题目一览（C001–C154）

| 题号 | 题目 | 上游项目 | 维度 | 类型 |
|---|---|---|---|---|
| [C001](cases/C001/ISSUE.md) | 校验进程启动参数的可表示性 | `brettwooldridge/NuProcess` | 两者兼具 | 代码 |
| [C002](cases/C002/ISSUE.md) | 按路径所属平台判断父子目录 | `withastro/astro` | 仅跨平台 | 代码 |
| [C003](cases/C003/ISSUE.md) | 让等价文件名共用归档操作的锁 | `isaacs/node-tar` | 仅跨平台 | 代码 |
| [C004](cases/C004/ISSUE.md) | 通过文件接口执行复制、移动与删除 | `electerm/electerm` | 仅跨语言 | 代码 |
| [C005](cases/C005/ISSUE.md) | 让桌面共享源的可见时间与选择器一致 | `jitsi/jitsi-meet-electron-sdk` | 仅跨平台 | 代码 |
| [C006](cases/C006/ISSUE.md) | 对齐 illumos 账户查询的 ABI | `ardaku/whoami` | 两者兼具 | 代码 |
| [C007](cases/C007/ISSUE.md) | 更新 Java SDK 使用的证书信任库组件 | `aws/aws-iot-device-sdk-java-v2` | 仅跨平台 | 依赖配置 |
| [C008](cases/C008/ISSUE.md) | 先完成框架路径验证，再读取文件元数据 | `streamlit/streamlit` | 仅跨平台 | 代码 |
| [C009](cases/C009/ISSUE.md) | 让文件排除清单覆盖大小写等价名称 | `gradio-app/gradio` | 仅跨平台 | 代码 |
| [C010](cases/C010/ISSUE.md) | 对称释放线程统计使用的平台资源 | `jzeuzs/thread-amount` | 两者兼具 | 代码 |
| [C011](cases/C011/ISSUE.md) | 在 iOS 查看器不可用时正常打开链接 | `quasarframework/quasar` | 仅跨平台 | 代码 |
| [C012](cases/C012/ISSUE.md) | 保持 Xonsh 激活脚本文字与源码编码无关 | `pypa/virtualenv` | 仅跨语言 | 代码 |
| [C013](cases/C013/ISSUE.md) | 统一上传对象的展示文件名 | `zauberzeug/nicegui` | 仅跨平台 | 代码 |
| [C014](cases/C014/ISSUE.md) | 为池化缓冲区计算正确的原生视图位置 | `netty/netty-incubator-codec-ohttp` | 仅跨语言 | 代码 |
| [C015](cases/C015/ISSUE.md) | 区分普通媒体输出与显式快捷方式导出 | `yt-dlp/yt-dlp` | 仅跨平台 | 代码 |
| [C016](cases/C016/ISSUE.md) | 在 Python 与原生滤镜入口统一卷积核列数约束 | `thumbor/thumbor` | 仅跨语言 | 代码 |
| [C017](cases/C017/ISSUE.md) | 让 Windows 图片查看器按原始路径打开文件 | `python-pillow/Pillow` | 两者兼具 | 代码 |
| [C018](cases/C018/ISSUE.md) | 在流式哈希进入 JNI 前验证切片 | `yawkat/lz4-java` | 仅跨语言 | 代码 |
| [C019](cases/C019/ISSUE.md) | 让开发者工具中的“在文件夹显示”遵守工作区范围 | `electron/electron` | 仅跨平台 | 代码 |
| [C020](cases/C020/ISSUE.md) | 为同一仓库操作绑定可信的 Git 程序 | `github/git-sizer` | 仅跨平台 | 代码 |
| [C021](cases/C021/ISSUE.md) | 重编号时释放原目标描述符的资源 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C022](cases/C022/ISSUE.md) | 让单次 JVM 调用遵守选项策略 | `nltk/nltk` | 仅跨语言 | 代码 |
| [C023](cases/C023/ISSUE.md) | 统一字形名称写入接口的 Wasm 签名 | `harfbuzz/harfbuzz` | 仅跨语言 | 代码 |
| [C024](cases/C024/ISSUE.md) | 在构造解压字典时验证数组切片 | `luben/zstd-jni` | 仅跨语言 | 代码 |
| [C025](cases/C025/ISSUE.md) | 将内嵌 Android 认证 Activity 限定在应用内部 | `AzureAD/microsoft-authentication-library-for-dotnet` | 仅跨平台 | 声明配置 |
| [C026](cases/C026/ISSUE.md) | 让两份 Web 服务器保护规则采用一致的大小写语义 | `getgrav/grav` | 仅跨平台 | 声明配置 |
| [C027](cases/C027/ISSUE.md) | 批量环境访问须遵守完整授权 | `denoland/deno` | 仅跨语言 | 代码 |
| [C028](cases/C028/ISSUE.md) | 固定当前用户安装模式调用的系统解释器 | `electron-userland/electron-builder` | 仅跨平台 | 声明配置 |
| [C029](cases/C029/ISSUE.md) | 按操作系统设置文件范围的隐藏名称默认值 | `tauri-apps/tauri` | 仅跨平台 | 代码 |
| [C030](cases/C030/ISSUE.md) | 避免将加密密钥写入 Android 存储诊断日志 | `mrousavy/react-native-mmkv` | 仅跨平台 | 代码 |
| [C031](cases/C031/ISSUE.md) | 让 C++ 外部引用随对象复制、移动与析构正确管理根 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C032](cases/C032/ISSUE.md) | 明确 Android 媒体格式缓冲区的存储所有权 | `FFmpeg/FFmpeg` | 仅跨语言 | 代码 |
| [C033](cases/C033/ISSUE.md) | 让异步主机名查询在回调结束前持有所属通道 | `saghul/pycares` | 仅跨语言 | 代码 |
| [C034](cases/C034/ISSUE.md) | 限定 Android 生物识别 Activity 的注册范围 | `NiklasMerz/cordova-plugin-fingerprint-aio` | 仅跨平台 | 声明配置 |
| [C035](cases/C035/ISSUE.md) | 识别 Cygwin 路径中的两种分隔符 | `rust-lang/rust` | 仅跨平台 | 代码 |
| [C036](cases/C036/ISSUE.md) | 限定 Pake 默认桌面权限的适用范围 | `tw93/pake` | 两者兼具 | 声明配置 |
| [C037](cases/C037/ISSUE.md) | 更新 Jenkins 插件使用的 Groovy 沙箱依赖 | `jenkinsci/script-security-plugin` | 仅跨语言 | 依赖配置 |
| [C038](cases/C038/ISSUE.md) | 按 Unix 目标公开 uucore 的目录遍历模块 | `uutils/coreutils` | 仅跨平台 | 声明配置 |
| [C039](cases/C039/ISSUE.md) | 按目录名的规范形式清理缓存 | `isaacs/node-tar` | 仅跨平台 | 代码 |
| [C040](cases/C040/ISSUE.md) | 使用适合平台的读取接口获取软锁标记 | `tox-dev/filelock` | 仅跨平台 | 代码 |
| [C041](cases/C041/ISSUE.md) | 将 Windows 锁文件的创建模式传给本机接口 | `tox-dev/filelock` | 仅跨平台 | 代码 |
| [C042](cases/C042/ISSUE.md) | 保留已有 Unix 锁文件的内容与模式 | `tox-dev/filelock` | 仅跨平台 | 代码 |
| [C043](cases/C043/ISSUE.md) | 按目录属性选择 Windows 锁数据库的位置 | `tox-dev/filelock` | 仅跨平台 | 代码 |
| [C044](cases/C044/ISSUE.md) | 为串口权限查询保留发起帧身份 | `electron/electron` | 仅跨平台 | 代码 |
| [C045](cases/C045/ISSUE.md) | 使用父进程审计令牌查询签名 | `electron/electron` | 仅跨平台 | 代码 |
| [C046](cases/C046/ISSUE.md) | 沿用 Graphviz 解析器返回的程序路径 | `nltk/nltk` | 仅跨平台 | 代码 |
| [C047](cases/C047/ISSUE.md) | 统一配置编辑与浏览器调用的命令提供方 | `stripe/stripe-cli` | 仅跨平台 | 代码 |
| [C048](cases/C048/ISSUE.md) | 桌面链接仅转交已配置的产品主页 | `AkashRajpurohit/clipper` | 仅跨平台 | 代码 |
| [C049](cases/C049/ISSUE.md) | 按 StreamSQL 标识符规则读取带引号的名称 | `yamcs/yamcs` | 仅跨语言 | 代码 |
| [C050](cases/C050/ISSUE.md) | 统一归档索引中当前目录条目的名称 | `pnpm/pnpm` | 仅跨平台 | 代码 |
| [C051](cases/C051/ISSUE.md) | 在分派任务前校验日志名称 | `SepineTam/mcp-for-stata` | 仅跨语言 | 代码 |
| [C052](cases/C052/ISSUE.md) | 让归档成员的路径核对与建目录使用同一名称 | `junrar/junrar` | 仅跨平台 | 代码 |
| [C053](cases/C053/ISSUE.md) | 更新 WASI 文件系统组件继承的 Cargo 依赖 | `bytecodealliance/wasmtime` | 两者兼具 | 依赖配置 |
| [C054](cases/C054/ISSUE.md) | 在桌面打包阶段设置 Electron Fuses | `TriliumNext/Trilium` | 仅跨平台 | 声明配置 |
| [C055](cases/C055/ISSUE.md) | 按启动配置选择应用清单 | `electron/electron` | 仅跨平台 | 代码 |
| [C056](cases/C056/ISSUE.md) | 创建 HTTP 字段集合时传递当前上下文的容量预算 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C057](cases/C057/ISSUE.md) | 在矩阵过滤器求值时绑定当次上下文 | `jenkinsci/matrix-project-plugin` | 仅跨语言 | 代码与配置 |
| [C058](cases/C058/ISSUE.md) | 创建含基础保护的 Groovy 编译配置 | `jenkinsci/script-security-plugin` | 仅跨语言 | 代码 |
| [C059](cases/C059/ISSUE.md) | 为省略的桌面链接配置选择默认验证规则 | `tauri-apps/plugins-workspace` | 两者兼具 | 代码 |
| [C060](cases/C060/ISSUE.md) | 从组件包下架已停止支持的两个代理 | `FlowiseAI/Flowise` | 仅跨语言 | 声明配置 |
| [C061](cases/C061/ISSUE.md) | 在创建子窗口时传递继承的窗口首选项 | `electron/electron` | 仅跨平台 | 代码 |
| [C062](cases/C062/ISSUE.md) | 按当前上下文登记和分派运行时策略回调 | `electron/electron` | 仅跨平台 | 代码 |
| [C063](cases/C063/ISSUE.md) | 按邮件模板的审批状态选择引擎并缓存 | `jenkinsci/email-ext-plugin` | 仅跨语言 | 代码 |
| [C064](cases/C064/ISSUE.md) | 在最终寄存器元数据中解析引用寄存器别名 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C065](cases/C065/ISSUE.md) | 为宿主回调保留注册时的签名快照 | `LadybirdBrowser/ladybird` | 仅跨语言 | 代码 |
| [C066](cases/C066/ISSUE.md) | 对桌面打包产物关闭命令行调试选项 | `mattermost/desktop` | 仅跨平台 | 代码与配置 |
| [C067](cases/C067/ISSUE.md) | 在 Darwin 后端复制时区名称并正确归还所有权 | `strawlab/iana-time-zone` | 仅跨语言 | 代码 |
| [C068](cases/C068/ISSUE.md) | 按 BSD 系统路径读取主机标识 | `open-telemetry/opentelemetry-go` | 仅跨平台 | 代码 |
| [C069](cases/C069/ISSUE.md) | 统一两条 FreeMarker 配置入口的类解析策略 | `jdbi/jdbi` | 仅跨语言 | 代码 |
| [C070](cases/C070/ISSUE.md) | 将桌面主窗口的能力限定在本地使用 | `eddie772tw/FH6-HorizonTuner` | 仅跨平台 | 声明配置 |
| [C071](cases/C071/ISSUE.md) | 在打包钩子中配置桌面程序的 Electron Fuses | `steveseguin/electroncapture` | 仅跨平台 | 代码与配置 |
| [C072](cases/C072/ISSUE.md) | 在 JupyterLab Desktop 打包时设置运行选项 | `jupyterlab/jupyterlab-desktop` | 仅跨平台 | 代码与配置 |
| [C073](cases/C073/ISSUE.md) | 同步 WASI 工作区的能力库版本和 Cargo 锁文件 | `bytecodealliance/wasmtime` | 两者兼具 | 依赖配置 |
| [C074](cases/C074/ISSUE.md) | 在各平台按大小写匹配 TUF 委托目标路径 | `theupdateframework/python-tuf` | 仅跨平台 | 代码 |
| [C075](cases/C075/ISSUE.md) | 按 Unicode 大小写折叠匹配 Git 服务的排除规则 | `jupyterlab/jupyterlab-git` | 仅跨平台 | 代码 |
| [C076](cases/C076/ISSUE.md) | 合并子窗口的嵌套显示偏好 | `electron/electron` | 仅跨平台 | 代码 |
| [C077](cases/C077/ISSUE.md) | 按来源为媒体响应选择内容安全策略 | `ankitects/anki` | 仅跨平台 | 代码 |
| [C078](cases/C078/ISSUE.md) | 在两种搜索结果中编码笔记图标文本 | `TriliumNext/Trilium` | 仅跨平台 | 代码 |
| [C079](cases/C079/ISSUE.md) | 同步 WASI HTTP 的工作区依赖与锁定版本 | `bytecodealliance/wasmtime` | 仅跨语言 | 依赖配置 |
| [C080](cases/C080/ISSUE.md) | 统一普通上传文件名的三处归档名称转换 | `gotenberg/gotenberg` | 仅跨平台 | 代码 |
| [C081](cases/C081/ISSUE.md) | 在子视图和子窗口继承工作线程偏好 | `electron/electron` | 仅跨平台 | 代码 |
| [C082](cases/C082/ISSUE.md) | 保留归档目录层级并编码普通文件名中的分隔符 | `filebrowser/filebrowser` | 仅跨平台 | 代码 |
| [C083](cases/C083/ISSUE.md) | 用独立的 UTF-8 数据传递语言查找所用扩展名 | `dail8859/NotepadNext` | 仅跨语言 | 代码 |
| [C084](cases/C084/ISSUE.md) | 统一笔记库目录的读取与列表过滤规则 | `bitbonsai/mcpvault` | 仅跨平台 | 代码 |
| [C085](cases/C085/ISSUE.md) | 静态文件服务在调用路径后端前处理根路径名称 | `Kludex/starlette` | 仅跨平台 | 代码 |
| [C086](cases/C086/ISSUE.md) | 让分组长度可以安全地通过 C ABI 返回 | `randombit/botan` | 仅跨语言 | 代码 |
| [C087](cases/C087/ISSUE.md) | 按网页协议分派桌面外部链接 | `truelockmc/streambert` | 仅跨平台 | 代码 |
| [C088](cases/C088/ISSUE.md) | 在没有应用监听器时取消蓝牙选择 | `electron/electron` | 仅跨平台 | 代码 |
| [C089](cases/C089/ISSUE.md) | 子窗口沿用发起文档的沙箱设置 | `electron/electron` | 仅跨平台 | 代码 |
| [C090](cases/C090/ISSUE.md) | 使用统一的 URI 规则规范化模板名称 | `sqlalchemy/mako` | 仅跨平台 | 代码 |
| [C091](cases/C091/ISSUE.md) | 按实际请求框架分派指针锁权限 | `electron/electron` | 仅跨平台 | 代码 |
| [C092](cases/C092/ISSUE.md) | 在模板查找和构造入口统一 URI 分隔符 | `sqlalchemy/mako` | 仅跨平台 | 代码 |
| [C093](cases/C093/ISSUE.md) | 在选择静态资源的处理器前筛选文件名 | `xyproto/algernon` | 仅跨平台 | 代码 |
| [C094](cases/C094/ISSUE.md) | SFTP 编辑临时文件时按本机目录解析名称 | `Eugeny/tabby` | 仅跨平台 | 代码 |
| [C095](cases/C095/ISSUE.md) | 在两个 WASI 日期适配器中先规范化秒与纳秒 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C096](cases/C096/ISSUE.md) | 在初始化字典对象前核对字节切片 | `luben/zstd-jni` | 仅跨语言 | 代码 |
| [C097](cases/C097/ISSUE.md) | 在独立文档中准备故事导入内容 | `klembot/twinejs` | 仅跨平台 | 代码 |
| [C098](cases/C098/ISSUE.md) | 统一桌面协议登记、查询和移除的名称规则 | `electron/electron` | 仅跨平台 | 代码 |
| [C099](cases/C099/ISSUE.md) | 按请求框架的可见范围定位自动填充弹窗 | `electron/electron` | 仅跨平台 | 代码 |
| [C100](cases/C100/ISSUE.md) | 按父窗口模式选择窗口创建入口 | `electron/electron` | 仅跨平台 | 代码 |
| [C101](cases/C101/ISSUE.md) | 保留普通渲染参数并停用旧偏好 | `electron/electron` | 仅跨平台 | 代码 |
| [C102](cases/C102/ISSUE.md) | 在读取帧大小前核对数组区间 | `luben/zstd-jni` | 仅跨语言 | 代码 |
| [C103](cases/C103/ISSUE.md) | 向 USB 与 HID 权限服务传递请求文档的身份 | `electron/electron` | 仅跨平台 | 代码 |
| [C104](cases/C104/ISSUE.md) | 按平台格式写出普通网页快捷方式 | `yt-dlp/yt-dlp` | 仅跨平台 | 代码 |
| [C105](cases/C105/ISSUE.md) | 关闭解压流后拒绝配置更新 | `luben/zstd-jni` | 仅跨语言 | 代码 |
| [C106](cases/C106/ISSUE.md) | 在选择重定向路线前查询宿主策略 | `electron/electron` | 仅跨平台 | 代码 |
| [C107](cases/C107/ISSUE.md) | 在目录间链接和重命名前比较两端能力 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C108](cases/C108/ISSUE.md) | 核对媒体与字幕名称后再分派给播放器 | `truelockmc/streambert` | 仅跨平台 | 代码 |
| [C109](cases/C109/ISSUE.md) | 以独立参数调用 PostgreSQL 版本探测接口 | `sebhildebrandt/systeminformation` | 仅跨语言 | 代码 |
| [C110](cases/C110/ISSUE.md) | 核对桌面桥两端提供的应用能力 | `super-productivity/super-productivity` | 仅跨平台 | 代码 |
| [C111](cases/C111/ISSUE.md) | 在 Git 进程创建期间限定调用方的搜索环境 | `gitpython-developers/GitPython` | 仅跨平台 | 代码 |
| [C112](cases/C112/ISSUE.md) | 按平台格式写出桌面应用的协议标签 | `filips123/PWAsForFirefox` | 仅跨平台 | 代码 |
| [C113](cases/C113/ISSUE.md) | 程序暂时不可用时保留 Git 路径并允许下次重新查找 | `git-lfs/git-lfs` | 仅跨平台 | 代码 |
| [C114](cases/C114/ISSUE.md) | 在两种下载入口统一选择保存文件名 | `tw93/pake` | 两者兼具 | 代码 |
| [C115](cases/C115/ISSUE.md) | 按应用窗口和已登记操作分派桌面请求 | `electerm/electerm` | 仅跨平台 | 代码 |
| [C116](cases/C116/ISSUE.md) | 为桌面发行包声明 Electron 启动选项 | `actualbudget/actual` | 仅跨平台 | 声明配置 |
| [C117](cases/C117/ISSUE.md) | 在检查归档路径父目录跳转前先剥离根目录与驱动器前缀 | `isaacs/node-tar` | 仅跨平台 | 代码 |
| [C118](cases/C118/ISSUE.md) | 使用剥离前缀并规范化后的链接路径校验符号链接越界 | `isaacs/node-tar` | 仅跨平台 | 代码 |
| [C119](cases/C119/ISSUE.md) | 限制 NodeVM 沙箱中危险内置模块成员与重复 node: 前缀解析 | `patriksimek/vm2` | 仅跨语言 | 代码 |
| [C120](cases/C120/ISSUE.md) | 在读取进程统计信息前将 PID 严格转换为整数 | `soyuka/pidusage` | 两者兼具 | 代码 |
| [C121](cases/C121/ISSUE.md) | 校验应用数据接口的 appid 与最终文件路径边界 | `SignalK/signalk-server` | 仅跨平台 | 代码 |
| [C122](cases/C122/ISSUE.md) | 修复 cap-primitives 手动路径解析中尾部斜杠绕过 O_NOFOLLOW 的问题 | `bytecodealliance/cap-std` | 仅跨平台 | 代码 |
| [C123](cases/C123/ISSUE.md) | 在执行器压入调用参数前预留值栈容量以防止溢出崩溃 | `wasmi-labs/wasmi` | 仅跨语言 | 代码 |
| [C124](cases/C124/ISSUE.md) | 校验 OpenSSL PSK 与 Cookie FFI 回调返回的长度上限 | `rust-openssl/rust-openssl` | 仅跨语言 | 代码 |
| [C125](cases/C125/ISSUE.md) | 对本地命令执行器的环境变量与参数进行单引号安全转义以消除命令注入 | `powsybl/powsybl-core` | 两者兼具 | 代码 |
| [C126](cases/C126/ISSUE.md) | 消除 Nuclio Shell 运行时通过 sh -c 拼接参数的命令注入 | `nuclio/nuclio` | 仅跨语言 | 代码 |
| [C127](cases/C127/ISSUE.md) | 收紧 Wails 来源校验器通配符正则以防止域名后缀与边界绕过 | `wailsapp/wails` | 两者兼具 | 代码 |
| [C128](cases/C128/ISSUE.md) | 阻止 FileBrowser 通过越界符号链接读取或覆盖用户作用域外文件 | `filebrowser/filebrowser` | 仅跨平台 | 代码 |
| [C129](cases/C129/ISSUE.md) | 在 POSIX Shell 引号转义中覆盖花括号与非 ASCII 字节 | `comex/rust-shlex` | 仅跨语言 | 代码 |
| [C130](cases/C130/ISSUE.md) | 对 Algernon 权限中间件的路径前缀校验执行大小写无关匹配 | `xyproto/algernon` | 仅跨平台 | 代码 |
| [C131](cases/C131/ISSUE.md) | 对自动更新 IPC 处理器的安装格式与重定向目标域名实施白名单校验 | `truelockmc/streambert` | 仅跨平台 | 代码 |
| [C132](cases/C132/ISSUE.md) | 加固字幕 ZIP 解压大小上限与 IPC 字幕路径校验 | `truelockmc/streambert` | 仅跨平台 | 代码 |
| [C133](cases/C133/ISSUE.md) | 安全保留并转义虚拟环境控制台脚本中的解释器路径 | `pypa/virtualenv` | 两者兼具 | 代码 |
| [C134](cases/C134/ISSUE.md) | 在进入 JNI 原生层前校验 Snappy 长度上限与数组切片范围 | `xerial/snappy-java` | 仅跨语言 | 代码 |
| [C135](cases/C135/ISSUE.md) | 阻断 Groovy 沙箱中绕过白名单检查的构造器调用 | `jenkinsci/script-security-plugin` | 仅跨语言 | 代码 |
| [C136](cases/C136/ISSUE.md) | 在 Wasmtime 组件借用资源提升时强制执行句柄数量上限 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C137](cases/C137/ISSUE.md) | 在组件模型 Flags 提升时校验位偏移不超过声明字段数 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C138](cases/C138/ISSUE.md) | 当路径不再是目录时从 dirCache 清除缓存以防止符号链接覆盖越界 | `isaacs/node-tar` | 仅跨平台 | 代码 |
| [C139](cases/C139/ISSUE.md) | 在 WAMR WASI poll_oneoff 中按订阅总数校验输入输出缓冲区边界 | `bytecodealliance/wasm-micro-runtime` | 仅跨语言 | 代码 |
| [C140](cases/C140/ISSUE.md) | 在 Zstd JNI 直接缓冲区边界校验中避免 32 位整数溢出 | `luben/zstd-jni` | 仅跨语言 | 代码 |
| [C141](cases/C141/ISSUE.md) | 在将 InBuffer 传入底层 C zstd 前强制校验 pos 不超过缓冲区长度 | `gyscos/zstd-rs` | 仅跨语言 | 代码 |
| [C142](cases/C142/ISSUE.md) | 在 Node 兼容层 child_process 启用 shell 选项时对独立参数列表执行安全转义 | `denoland/deno` | 仅跨语言 | 代码 |
| [C143](cases/C143/ISSUE.md) | 加固 ExifTool 任务参数与标签名校验以阻止换行符和选项注入 | `photostructure/exiftool-vendored.js` | 仅跨语言 | 代码 |
| [C144](cases/C144/ISSUE.md) | 在渲染 SVG Artifact 前使用 DOMPurify 清理脚本与事件处理器以防止 XSS | `lobehub/lobe-chat` | 仅跨平台 | 代码 |
| [C145](cases/C145/ISSUE.md) | 在解析组件文件路径前集中拦截 UNC 路径、驱动器前缀与空字节穿越模式 | `streamlit/streamlit` | 仅跨平台 | 代码 |
| [C146](cases/C146/ISSUE.md) | 限制 WASI OutputStream::check_write 返回额度以防止 guest 触发宿主超大内存分配 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C147](cases/C147/ISSUE.md) | 钳制 wasi-http 零值 between_bytes_timeout 以避免 Tokio interval 触发宿主 panic | `bytecodealliance/wasmtime` | 两者兼具 | 代码 |
| [C148](cases/C148/ISSUE.md) | 在 wasi-http 校验出站请求 path_with_query 必须为空或以斜杠/问号开头 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C149](cases/C149/ISSUE.md) | 在 wasi-http outgoing_handler::handle 中强制校验请求头 Content-Length | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C150](cases/C150/ISSUE.md) | 在 WASI 路径重命名原语中严格拒绝普通文件携带尾部斜杠 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 |
| [C151](cases/C151/ISSUE.md) | 为 Tauri IPC 请求引入运行时随机 Invoke Key 防止未授权 iframe 绕过来源检查 | `tauri-apps/tauri` | 两者兼具 | 代码 |
| [C152](cases/C152/ISSUE.md) | 在拼接 Stata ado 包安装命令前校验包名与源地址以防止跨语言命令注入 | `SepineTam/mcp-for-stata` | 仅跨语言 | 代码 |
| [C153](cases/C153/ISSUE.md) | 在 Zstd 上下文与流对象持有压缩/解压字典期间保持共享锁以防止释放后使用 | `luben/zstd-jni` | 仅跨语言 | 代码 |
| [C154](cases/C154/ISSUE.md) | 为 Vitest UI API 默认关闭文件写入与任意执行权限（allowWrite / allowExec） | `vitest-dev/vitest` | 仅跨平台 | 代码 |
