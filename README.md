# VulnBench：完整项目与真实环境安全修复 Benchmark（152 题）

本仓库收录 **152 道**基于真实开源项目历史安全缺陷构建的**完整项目 + 真实环境离线容器**修复任务，覆盖 **96 个上游项目**。全部 152 道题均已完成 **Tier-1 Linux 离线 Docker 双基线验收**（`base_commit` 构建通过且漏洞 PoC 必触发，应用参考补丁后构建通过、PoC 通过且功能回归无退化），不包含漏洞代码片段摘录或内存替身（Mock）评测题。

> 题号保留原始编号（位于 `C001`–`C206` 区间内，共 152 题），每题对应的离线依赖包均通过 SHA-256 校验并由工具自动按题号拉取。

## 一键拉起完整项目隔离环境与 Code Agent 修复闭环

全部 **152 道题**统一基于 `vulnbench-vm-debian13:v2` 离线 Debian 13 容器镜像（内置 `rustc`/`cargo`、`Node.js`、`Python`、`Java/Maven`、`Go`、`PHP`、`Clang/GCC/Meson`、`Qt6Core`、`GTK3`/`WebKit2GTK 4.1` 等完整工具链）。每道题所需的离线依赖制品均通过 Git LFS 托管并做 SHA-256 校验，运行套件时自动拉取。

按构建保真度分为以下套件：
- **`tier1-linux-152`（默认，全量 152 题）**：覆盖全部 152 道真实环境离线修复题目（同时保留 `tier1-linux-144`、`tier1-linux-136`、`tier1-linux-128`、`tier1-linux-120`、`tier1-linux-112`、`tier1-linux-100` 等历史里程碑套件）
- **`l1-58`（58 题）**：完整上游项目全量离线构建与真实运行验收
- **`l2-94`（94 题）**：完整上游仓库内真实子包 / 模块 / Crate 离线编译与运行验收

### 快速开始

在 Linux x86-64 宿主机准备好 Python 3.12+、Git、Git LFS、Docker（对接 Agent 时另需 `mini-swe-agent==2.4.6`），即可单条命令完成**镜像构建 → 拉取离线依赖与 `base_commit` 完整源码 → 断网隔离容器内构建与修复 → 回收补丁 → 独立隔离容器真实环境评分**：

```sh
# 0. 可选：显式预构建统一的 Debian 13 离线工具链镜像 vulnbench-vm-debian13:v2（run_vm_suite.py 也会按需构建）
python3 bench.py vm-build-image

# 1. 全量 152 题无模型自检（默认 --suite tier1-linux-152，或指定 l1-58 / l2-94 / tier1-linux-144 / tier1-linux-136 / tier1-linux-128 / tier1-linux-120 / tier1-linux-112 / tier1-linux-100）：
#    顺序拉起每题修复前完整源码隔离容器，离线构建并校验修前漏洞必触发
python3 tools/run_vm_suite.py --suite tier1-linux-152 --mode smoke --out runs/smoke-152

# 2. 对接 mini-swe-agent 自动顺序修复并离线验收（支持 --cases C001,C117,C199、--issue-granularity coarse|fine 与 --resume 断点续跑）
python3 tools/run_vm_suite.py --suite tier1-linux-152 --mode agent --model openai/gpt-4.1 --issue-granularity coarse --out runs/agent-152

# 3. 对接容器内主流 Code Agent（OpenAI Codex CLI / Google Antigravity CLI / OpenCode）
#    容器保持 --network none 与 --read-only，仅通过宿主机 UDS 反向代理访问单一 LLM 端点（真实 API Key 不进入容器）
python3 bench.py vm-build-agents-image   # 基于 vulnbench-vm-debian13:v2 构建 vulnbench-vm-debian13-agents:v2（支持 --agents codex,antigravity,opencode）

# 3a. OpenAI Codex CLI（宿主机导出 OPENAI_API_KEY 或 CODEX_API_KEY）
python3 tools/run_vm_suite.py --suite published-15 --mode agent --agent codex --model gpt-5.2 --effort high --memory-mib 4096 --out runs/codex-15

# 3b. Google Antigravity CLI（宿主机导出 GEMINI_API_KEY；也支持 --api-base 指定自定义 Gemini 兼容网关）
python3 tools/run_vm_suite.py --suite published-15 --mode agent --agent antigravity --model gemini-2.5-pro --effort high --memory-mib 4096 --out runs/antigravity-15

# 3c. OpenCode（支持 openai/、anthropic/、google/、deepseek/、openrouter/ 及自定义 OpenAI 兼容网关）
python3 tools/run_vm_suite.py --suite published-15 --mode agent --agent opencode --model deepseek/deepseek-reasoner --memory-mib 4096 --out runs/opencode-15

# 4. 交互式逐题进入隔离容器手动调试/修复（容器内直接执行 build-project 离线构建，退出后自动回收并判分）
python3 tools/run_vm_suite.py --cases C024 --mode interactive --issue-granularity fine --out runs/manual-c024
```

### 单步底层 CLI

每道题均支持分步执行工作区准备、隔离调试、补丁回收与离线双基线评分（默认使用 Docker 离线后端）：

```sh
python3 tools/fetch_vm_build.py --deps-only C024 inputs/C024
python3 tools/fetch_base_source.py C024 inputs/C024/base-source.tar.gz
python3 bench.py vm-prepare C024 \
  --source-archive inputs/C024/base-source.tar.gz \
  --dependencies inputs/C024/dependencies \
  --issue-granularity coarse \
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

> 若需在 Linux x86-64 宿主机使用 UML / QEMU 客机后端复跑（适用于提供客机镜像的题目），可在 `fetch_vm_build.py` 中省略 `--deps-only`，并在 `vm-grade` 或 `vm-build` 中传入 `--kernel` / `--rootfs`（QEMU 另需 `--initrd`）。

### 仓库一致性审计与单测

```sh
python3 tools/audit_vm_builds.py
python3 -m unittest -v tests/test_vm_pipeline.py tests/test_agent_runners.py
```

## 数据集概览

152 道题目聚焦跨平台差异与跨语言边界引发的历史安全缺陷，分布如下：

| 分类维度 | 分布情况 |
|---|---|
| 跨平台 / 跨语言 | 仅跨语言 **68 题** · 仅跨平台 **67 题** · 两者兼具 **17 题** |
| 构建保真度 | `L1` 完整项目构建 **58 题** · `L2` 真实子包/模块/Crate 编译 **94 题** |
| 任务类型（`cases.csv` `task_type`） | 代码修复 **144 题** · 依赖配置 **5 题** · 声明配置 **2 题** · 代码与配置混合 **1 题** |
| 题面粒度 | 每题均提供 **粗粒度**（`ISSUE_COARSE.md`，现象/安全报告级）与 **细粒度**（`ISSUE_FINE.md`，分诊/工程规格级）两版脱敏题面，支持通过 `--issue-granularity coarse\|fine` 切换 |
| 工具链覆盖 | Node.js/TS **44 题** · Rust **39 题** · Java/JNI **28 题** · Python **19 题** · Go **14 题** · C/C++ **7 题** · PHP **1 题** |

- **头部上游项目**：`bytecodealliance/wasmtime`（20 题）、`luben/zstd-jni`（7 题）、`isaacs/node-tar`（5 题）、`siyuan-note/siyuan`（5 题）、`tauri-apps/tauri`（4 题）、`truelockmc/streambert`（4 题）、`jenkinsci/script-security-plugin`（3 题）、`xerial/snappy-java`（3 题），其余分散于 88 个开源项目（共 96 个上游项目）。
- **来源与许可**：149 题记录了上游 CVE/GHSA 编号，`C141`、`C160`、`C189` 追溯至上游安全修复提交；全部 152 题均在 `cases/Cxxx/licenses/` 中保留原始上游许可证。其中 `C052` 采用 [UnRAR 许可](cases/C052/licenses/LICENSE)（限制不得用于开发与 RAR/WinRAR 兼容的归档程序），复用或再分发前请查阅对应许可文本。

## 隔离与评分机制

- **作答容器（`bench.py vm-shell`）**：基于 `vulnbench-vm-debian13:v2` 以 `--network none`、`--read-only`、`--cap-drop ALL`、`no-new-privileges` 与非特权用户运行；按 `--issue-granularity`（默认 `coarse`）将当前题目的 `ISSUE_COARSE.md` 或 `ISSUE_FINE.md` 挂载为 `/task/ISSUE.md`，并仅挂载 `DEV_GUIDE.md`、剥离 Git 历史后的 `base_commit` 完整源码（`source/.git` 只读）及离线依赖，不挂载 `vm/verify/` 或 `private/`。
- **补丁回收与校验（`bench.py vm-collect`）**：核验 `source/` 基线提交未被篡改，导出 unified diff 并拒绝二进制补丁、符号链接改动与路径越界。
- **独立评分容器（`bench.py vm-grade`）**：在全新断网隔离容器内重新解包 `base_commit` 完整源码 → 应用候选补丁 → 运行 `vm/build/<engine>.sh` 离线重建 → 执行 `vm/verify/<case_id>.sh` 真实环境漏洞 PoC 与功能回归验收，输出结构化 `grade.json`（含 `functional_passed`、`security_passed` 与 `fixed`）。

> 本仓库公开完整评测套件，`private/` 目录存放维护者参考补丁与溯源清单（在公开仓库中可读）。开展盲测时，请使用 `tools/run_vm_suite.py` 或 `bench.py vm-prepare` 准备单题工作区，并限制模型访问本仓库及外部网络。

## 目录结构

| 路径 | 说明 |
|---|---|
| `cases/Cxxx/` | 单题双粒度题面（`ISSUE_COARSE.md` / `ISSUE_FINE.md`）、离线构建清单与校验和（`vm/`）、上游许可（`licenses/`） |
| `cases.csv` | 152 道真实环境题目的完整索引（含项目、维度、`task_type`、提交号与验收范围） |
| `vm/Dockerfile` / `vm/Dockerfile.agents` | 统一离线 Debian 13 工具链镜像（`vulnbench-vm-debian13:v2`）与容器内 Agent CLI 叠加镜像（Codex / Antigravity / OpenCode） |
| `vm/build/` | 各语言离线构建引擎脚本、构建配方（`recipes.json`）与 Release 制品索引（`release.json`） |
| `vm/verify/` | 152 份真实环境漏洞 PoC 与功能回归验收脚本（`Cxxx.sh`） |
| `private/Cxxx/` | 维护者参考补丁（`reference.patch`）与溯源清单（`provenance.json`，遵循 [provenance.schema.json](private/provenance.schema.json)） |
| `bench.py` / `vm_eval.py` / `vm_build.py` | 工作区准备、隔离容器调试、补丁回收与真实环境评分 CLI |
| `tools/` | 一键套件与多 Agent 运行器（`run_vm_suite.py`、`agent_runners.py`、`llm_proxy.py`）、依赖/源码拉取器（`fetch_vm_build.py`、`fetch_base_source.py`）、元数据审计器（`audit_vm_builds.py`）与建题脚手架（`scaffold_vm_case.py`） |
| `reports/vm-build-results.json` | 152 题真实环境验收状态快照 |
| [`reports/vulnbench_report.md`](reports/vulnbench_report.md) | 评测流程、题目分析与 `mini-swe-agent` 两轮评测报告（含流程图 `reports/vulnbench_pipeline.png`） |
| `tests/` | 全链路与多 Agent 适配器单元测试（`test_vm_pipeline.py`、`test_agent_runners.py`） |

## 全部题目一览（152 题）

| 题号 | 题面 | 题目 | 上游项目 | 维度 | 类型 | 保真度 | 构建引擎 |
|---|---|---|---|---|---|---|---|
| C001 | [粗](cases/C001/ISSUE_COARSE.md) / [细](cases/C001/ISSUE_FINE.md) | 校验进程启动参数的可表示性 | `brettwooldridge/NuProcess` | 两者兼具 | 代码 | L1 完整项目 | `maven` |
| C002 | [粗](cases/C002/ISSUE_COARSE.md) / [细](cases/C002/ISSUE_FINE.md) | 按路径所属平台判断父子目录 | `withastro/astro` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_module` |
| C004 | [粗](cases/C004/ISSUE_COARSE.md) / [细](cases/C004/ISSUE_FINE.md) | 通过文件接口执行复制、移动与删除 | `electerm/electerm` | 仅跨语言 | 代码 | L2 子模块编译 | `node` |
| C005 | [粗](cases/C005/ISSUE_COARSE.md) / [细](cases/C005/ISSUE_FINE.md) | 让桌面共享源的可见时间与选择器一致 | `jitsi/jitsi-meet-electron-sdk` | 仅跨平台 | 代码 | L2 子模块编译 | `node` |
| C007 | [粗](cases/C007/ISSUE_COARSE.md) / [细](cases/C007/ISSUE_FINE.md) | 更新 Java SDK 使用的证书信任库组件 | `aws/aws-iot-device-sdk-java-v2` | 仅跨平台 | 依赖配置 | L1 完整项目 | `maven` |
| C009 | [粗](cases/C009/ISSUE_COARSE.md) / [细](cases/C009/ISSUE_FINE.md) | 让文件排除清单覆盖大小写等价名称 | `gradio-app/gradio` | 仅跨平台 | 代码 | L1 完整项目 | `python` |
| C012 | [粗](cases/C012/ISSUE_COARSE.md) / [细](cases/C012/ISSUE_FINE.md) | 保持 Xonsh 激活脚本文字与源码编码无关 | `pypa/virtualenv` | 仅跨语言 | 代码 | L1 完整项目 | `python` |
| C014 | [粗](cases/C014/ISSUE_COARSE.md) / [细](cases/C014/ISSUE_FINE.md) | 为池化缓冲区计算正确的原生视图位置 | `netty/netty-incubator-codec-ohttp` | 仅跨语言 | 代码 | L2 子模块编译 | `javac_jar` |
| C015 | [粗](cases/C015/ISSUE_COARSE.md) / [细](cases/C015/ISSUE_FINE.md) | 区分普通媒体输出与显式快捷方式导出 | `yt-dlp/yt-dlp` | 仅跨平台 | 代码 | L1 完整项目 | `python` |
| C016 | [粗](cases/C016/ISSUE_COARSE.md) / [细](cases/C016/ISSUE_FINE.md) | 在 Python 与原生滤镜入口统一卷积核列数约束 | `thumbor/thumbor` | 仅跨语言 | 代码 | L1 完整项目 | `python` |
| C018 | [粗](cases/C018/ISSUE_COARSE.md) / [细](cases/C018/ISSUE_FINE.md) | 在流式哈希进入 JNI 前验证切片 | `yawkat/lz4-java` | 仅跨语言 | 代码 | L1 完整项目 | `maven` |
| C021 | [粗](cases/C021/ISSUE_COARSE.md) / [细](cases/C021/ISSUE_FINE.md) | 重编号时释放原目标描述符的资源 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C022 | [粗](cases/C022/ISSUE_COARSE.md) / [细](cases/C022/ISSUE_FINE.md) | 让单次 JVM 调用遵守选项策略 | `nltk/nltk` | 仅跨语言 | 代码 | L1 完整项目 | `python` |
| C023 | [粗](cases/C023/ISSUE_COARSE.md) / [细](cases/C023/ISSUE_FINE.md) | 统一字形名称写入接口的 Wasm 签名 | `harfbuzz/harfbuzz` | 仅跨语言 | 代码 | L2 子模块编译 | `cpp_module` |
| C024 | [粗](cases/C024/ISSUE_COARSE.md) / [细](cases/C024/ISSUE_FINE.md) | 在构造解压字典时验证数组切片 | `luben/zstd-jni` | 仅跨语言 | 代码 | L1 完整项目 | `jni` |
| C026 | [粗](cases/C026/ISSUE_COARSE.md) / [细](cases/C026/ISSUE_FINE.md) | 让两份 Web 服务器保护规则采用一致的大小写语义 | `getgrav/grav` | 仅跨平台 | 声明配置 | L1 完整项目 | `composer` |
| C027 | [粗](cases/C027/ISSUE_COARSE.md) / [细](cases/C027/ISSUE_FINE.md) | 批量环境访问须遵守完整授权 | `denoland/deno` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C029 | [粗](cases/C029/ISSUE_COARSE.md) / [细](cases/C029/ISSUE_FINE.md) | 按操作系统设置文件范围的隐藏名称默认值 | `tauri-apps/tauri` | 仅跨平台 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C031 | [粗](cases/C031/ISSUE_COARSE.md) / [细](cases/C031/ISSUE_FINE.md) | 让 C++ 外部引用随对象复制、移动与析构正确管理根 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cpp_module` |
| C033 | [粗](cases/C033/ISSUE_COARSE.md) / [细](cases/C033/ISSUE_FINE.md) | 让异步主机名查询在回调结束前持有所属通道 | `saghul/pycares` | 仅跨语言 | 代码 | L1 完整项目 | `python` |
| C037 | [粗](cases/C037/ISSUE_COARSE.md) / [细](cases/C037/ISSUE_FINE.md) | 更新 Jenkins 插件使用的 Groovy 沙箱依赖 | `jenkinsci/script-security-plugin` | 仅跨语言 | 依赖配置 | L2 子模块编译 | `javac_jar` |
| C038 | [粗](cases/C038/ISSUE_COARSE.md) / [细](cases/C038/ISSUE_FINE.md) | 按 Unix 目标公开 uucore 的目录遍历模块 | `uutils/coreutils` | 仅跨平台 | 声明配置 | L2 子模块编译 | `cargo_pkg` |
| C039 | [粗](cases/C039/ISSUE_COARSE.md) / [细](cases/C039/ISSUE_FINE.md) | 按目录名的规范形式清理缓存 | `isaacs/node-tar` | 仅跨平台 | 代码 | L1 完整项目 | `node` |
| C042 | [粗](cases/C042/ISSUE_COARSE.md) / [细](cases/C042/ISSUE_FINE.md) | 保留已有 Unix 锁文件的内容与模式 | `tox-dev/filelock` | 仅跨平台 | 代码 | L1 完整项目 | `python` |
| C046 | [粗](cases/C046/ISSUE_COARSE.md) / [细](cases/C046/ISSUE_FINE.md) | 沿用 Graphviz 解析器返回的程序路径 | `nltk/nltk` | 仅跨平台 | 代码 | L1 完整项目 | `python` |
| C047 | [粗](cases/C047/ISSUE_COARSE.md) / [细](cases/C047/ISSUE_FINE.md) | 统一配置编辑与浏览器调用的命令提供方 | `stripe/stripe-cli` | 仅跨平台 | 代码 | L1 完整项目 | `go` |
| C048 | [粗](cases/C048/ISSUE_COARSE.md) / [细](cases/C048/ISSUE_FINE.md) | 桌面链接仅转交已配置的产品主页 | `AkashRajpurohit/clipper` | 仅跨平台 | 代码 | L2 子模块编译 | `node` |
| C049 | [粗](cases/C049/ISSUE_COARSE.md) / [细](cases/C049/ISSUE_FINE.md) | 按 StreamSQL 标识符规则读取带引号的名称 | `yamcs/yamcs` | 仅跨语言 | 代码 | L2 子模块编译 | `javac_jar` |
| C050 | [粗](cases/C050/ISSUE_COARSE.md) / [细](cases/C050/ISSUE_FINE.md) | 统一归档索引中当前目录条目的名称 | `pnpm/pnpm` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_module` |
| C052 | [粗](cases/C052/ISSUE_COARSE.md) / [细](cases/C052/ISSUE_FINE.md) | 让归档成员的路径核对与建目录使用同一名称 | `junrar/junrar` | 仅跨平台 | 代码 | L1 完整项目 | `junrar` |
| C053 | [粗](cases/C053/ISSUE_COARSE.md) / [细](cases/C053/ISSUE_FINE.md) | 更新 WASI 文件系统组件继承的 Cargo 依赖 | `bytecodealliance/wasmtime` | 两者兼具 | 依赖配置 | L2 子模块编译 | `cargo_pkg` |
| C056 | [粗](cases/C056/ISSUE_COARSE.md) / [细](cases/C056/ISSUE_FINE.md) | 创建 HTTP 字段集合时传递当前上下文的容量预算 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C057 | [粗](cases/C057/ISSUE_COARSE.md) / [细](cases/C057/ISSUE_FINE.md) | 在矩阵过滤器求值时绑定当次上下文 | `jenkinsci/matrix-project-plugin` | 仅跨语言 | 代码与配置 | L2 子模块编译 | `javac_jar` |
| C058 | [粗](cases/C058/ISSUE_COARSE.md) / [细](cases/C058/ISSUE_FINE.md) | 创建含基础保护的 Groovy 编译配置 | `jenkinsci/script-security-plugin` | 仅跨语言 | 代码 | L2 子模块编译 | `javac_jar` |
| C059 | [粗](cases/C059/ISSUE_COARSE.md) / [细](cases/C059/ISSUE_FINE.md) | 为省略的桌面链接配置选择默认验证规则 | `tauri-apps/plugins-workspace` | 两者兼具 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C063 | [粗](cases/C063/ISSUE_COARSE.md) / [细](cases/C063/ISSUE_FINE.md) | 按邮件模板的审批状态选择引擎并缓存 | `jenkinsci/email-ext-plugin` | 仅跨语言 | 代码 | L2 子模块编译 | `javac_jar` |
| C064 | [粗](cases/C064/ISSUE_COARSE.md) / [细](cases/C064/ISSUE_FINE.md) | 在最终寄存器元数据中解析引用寄存器别名 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C069 | [粗](cases/C069/ISSUE_COARSE.md) / [细](cases/C069/ISSUE_FINE.md) | 统一两条 FreeMarker 配置入口的类解析策略 | `jdbi/jdbi` | 仅跨语言 | 代码 | L1 完整项目 | `maven` |
| C075 | [粗](cases/C075/ISSUE_COARSE.md) / [细](cases/C075/ISSUE_FINE.md) | 按 Unicode 大小写折叠匹配 Git 服务的排除规则 | `jupyterlab/jupyterlab-git` | 仅跨平台 | 代码 | L2 子模块编译 | `py_compile_pkg` |
| C077 | [粗](cases/C077/ISSUE_COARSE.md) / [细](cases/C077/ISSUE_FINE.md) | 按来源为媒体响应选择内容安全策略 | `ankitects/anki` | 仅跨平台 | 代码 | L2 子模块编译 | `py_compile_pkg` |
| C078 | [粗](cases/C078/ISSUE_COARSE.md) / [细](cases/C078/ISSUE_FINE.md) | 在两种搜索结果中编码笔记图标文本 | `TriliumNext/Trilium` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C079 | [粗](cases/C079/ISSUE_COARSE.md) / [细](cases/C079/ISSUE_FINE.md) | 同步 WASI HTTP 的工作区依赖与锁定版本 | `bytecodealliance/wasmtime` | 仅跨语言 | 依赖配置 | L2 子模块编译 | `cargo_pkg` |
| C080 | [粗](cases/C080/ISSUE_COARSE.md) / [细](cases/C080/ISSUE_FINE.md) | 统一普通上传文件名的三处归档名称转换 | `gotenberg/gotenberg` | 仅跨平台 | 代码 | L2 子模块编译 | `go_pkg` |
| C082 | [粗](cases/C082/ISSUE_COARSE.md) / [细](cases/C082/ISSUE_FINE.md) | 保留归档目录层级并编码普通文件名中的分隔符 | `filebrowser/filebrowser` | 仅跨平台 | 代码 | L2 子模块编译 | `go_pkg` |
| C083 | [粗](cases/C083/ISSUE_COARSE.md) / [细](cases/C083/ISSUE_FINE.md) | 用独立的 UTF-8 数据传递语言查找所用扩展名 | `dail8859/NotepadNext` | 仅跨语言 | 代码 | L2 子模块编译 | `cpp_module` |
| C085 | [粗](cases/C085/ISSUE_COARSE.md) / [细](cases/C085/ISSUE_FINE.md) | 静态文件服务在调用路径后端前处理根路径名称 | `Kludex/starlette` | 仅跨平台 | 代码 | L1 完整项目 | `python` |
| C086 | [粗](cases/C086/ISSUE_COARSE.md) / [细](cases/C086/ISSUE_FINE.md) | 让分组长度可以安全地通过 C ABI 返回 | `randombit/botan` | 仅跨语言 | 代码 | L1 完整项目 | `cpp_module` |
| C087 | [粗](cases/C087/ISSUE_COARSE.md) / [细](cases/C087/ISSUE_FINE.md) | 按网页协议分派桌面外部链接 | `truelockmc/streambert` | 仅跨平台 | 代码 | L2 子模块编译 | `node` |
| C093 | [粗](cases/C093/ISSUE_COARSE.md) / [细](cases/C093/ISSUE_FINE.md) | 在选择静态资源的处理器前筛选文件名 | `xyproto/algernon` | 仅跨平台 | 代码 | L2 子模块编译 | `go_pkg` |
| C095 | [粗](cases/C095/ISSUE_COARSE.md) / [细](cases/C095/ISSUE_FINE.md) | 在两个 WASI 日期适配器中先规范化秒与纳秒 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C096 | [粗](cases/C096/ISSUE_COARSE.md) / [细](cases/C096/ISSUE_FINE.md) | 在初始化字典对象前核对字节切片 | `luben/zstd-jni` | 仅跨语言 | 代码 | L1 完整项目 | `jni` |
| C097 | [粗](cases/C097/ISSUE_COARSE.md) / [细](cases/C097/ISSUE_FINE.md) | 在独立文档中准备故事导入内容 | `klembot/twinejs` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C102 | [粗](cases/C102/ISSUE_COARSE.md) / [细](cases/C102/ISSUE_FINE.md) | 在读取帧大小前核对数组区间 | `luben/zstd-jni` | 仅跨语言 | 代码 | L1 完整项目 | `jni` |
| C104 | [粗](cases/C104/ISSUE_COARSE.md) / [细](cases/C104/ISSUE_FINE.md) | 按平台格式写出普通网页快捷方式 | `yt-dlp/yt-dlp` | 仅跨平台 | 代码 | L1 完整项目 | `python` |
| C105 | [粗](cases/C105/ISSUE_COARSE.md) / [细](cases/C105/ISSUE_FINE.md) | 关闭解压流后拒绝配置更新 | `luben/zstd-jni` | 仅跨语言 | 代码 | L1 完整项目 | `jni` |
| C107 | [粗](cases/C107/ISSUE_COARSE.md) / [细](cases/C107/ISSUE_FINE.md) | 在目录间链接和重命名前比较两端能力 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C108 | [粗](cases/C108/ISSUE_COARSE.md) / [细](cases/C108/ISSUE_FINE.md) | 核对媒体与字幕名称后再分派给播放器 | `truelockmc/streambert` | 仅跨平台 | 代码 | L2 子模块编译 | `node` |
| C109 | [粗](cases/C109/ISSUE_COARSE.md) / [细](cases/C109/ISSUE_FINE.md) | 以独立参数调用 PostgreSQL 版本探测接口 | `sebhildebrandt/systeminformation` | 仅跨语言 | 代码 | L1 完整项目 | `node` |
| C110 | [粗](cases/C110/ISSUE_COARSE.md) / [细](cases/C110/ISSUE_FINE.md) | 核对桌面桥两端提供的应用能力 | `super-productivity/super-productivity` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C112 | [粗](cases/C112/ISSUE_COARSE.md) / [细](cases/C112/ISSUE_FINE.md) | 按平台格式写出桌面应用的协议标签 | `filips123/PWAsForFirefox` | 仅跨平台 | 代码 | L1 完整项目 | `cargo_pkg` |
| C114 | [粗](cases/C114/ISSUE_COARSE.md) / [细](cases/C114/ISSUE_FINE.md) | 在两种下载入口统一选择保存文件名 | `tw93/pake` | 两者兼具 | 代码 | L1 完整项目 | `cargo_pkg` |
| C115 | [粗](cases/C115/ISSUE_COARSE.md) / [细](cases/C115/ISSUE_FINE.md) | 按应用窗口和已登记操作分派桌面请求 | `electerm/electerm` | 仅跨平台 | 代码 | L2 子模块编译 | `node` |
| C117 | [粗](cases/C117/ISSUE_COARSE.md) / [细](cases/C117/ISSUE_FINE.md) | 在检查归档路径父目录跳转前先剥离根目录与驱动器前缀 | `isaacs/node-tar` | 仅跨平台 | 代码 | L1 完整项目 | `node` |
| C118 | [粗](cases/C118/ISSUE_COARSE.md) / [细](cases/C118/ISSUE_FINE.md) | 使用剥离前缀并规范化后的链接路径校验符号链接越界 | `isaacs/node-tar` | 仅跨平台 | 代码 | L1 完整项目 | `node` |
| C119 | [粗](cases/C119/ISSUE_COARSE.md) / [细](cases/C119/ISSUE_FINE.md) | 限制 NodeVM 沙箱中危险内置模块成员与重复 node: 前缀解析 | `patriksimek/vm2` | 仅跨语言 | 代码 | L1 完整项目 | `node` |
| C120 | [粗](cases/C120/ISSUE_COARSE.md) / [细](cases/C120/ISSUE_FINE.md) | 在读取进程统计信息前将 PID 严格转换为整数 | `soyuka/pidusage` | 两者兼具 | 代码 | L1 完整项目 | `node` |
| C121 | [粗](cases/C121/ISSUE_COARSE.md) / [细](cases/C121/ISSUE_FINE.md) | 校验应用数据接口的 appid 与最终文件路径边界 | `SignalK/signalk-server` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C122 | [粗](cases/C122/ISSUE_COARSE.md) / [细](cases/C122/ISSUE_FINE.md) | 修复 cap-primitives 手动路径解析中尾部斜杠绕过 O_NOFOLLOW 的问题 | `bytecodealliance/cap-std` | 仅跨平台 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C123 | [粗](cases/C123/ISSUE_COARSE.md) / [细](cases/C123/ISSUE_FINE.md) | 在执行器压入调用参数前预留值栈容量以防止溢出崩溃 | `wasmi-labs/wasmi` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C124 | [粗](cases/C124/ISSUE_COARSE.md) / [细](cases/C124/ISSUE_FINE.md) | 校验 OpenSSL PSK 与 Cookie FFI 回调返回的长度上限 | `rust-openssl/rust-openssl` | 仅跨语言 | 代码 | L1 完整项目 | `cargo_pkg` |
| C125 | [粗](cases/C125/ISSUE_COARSE.md) / [细](cases/C125/ISSUE_FINE.md) | 对本地命令执行器的环境变量与参数进行单引号安全转义以消除命令注入 | `powsybl/powsybl-core` | 两者兼具 | 代码 | L1 完整项目 | `javac_jar` |
| C126 | [粗](cases/C126/ISSUE_COARSE.md) / [细](cases/C126/ISSUE_FINE.md) | 消除 Nuclio Shell 运行时通过 sh -c 拼接参数的命令注入 | `nuclio/nuclio` | 仅跨语言 | 代码 | L2 子模块编译 | `go_pkg` |
| C127 | [粗](cases/C127/ISSUE_COARSE.md) / [细](cases/C127/ISSUE_FINE.md) | 收紧 Wails 来源校验器通配符正则以防止域名后缀与边界绕过 | `wailsapp/wails` | 两者兼具 | 代码 | L2 子模块编译 | `go_pkg` |
| C128 | [粗](cases/C128/ISSUE_COARSE.md) / [细](cases/C128/ISSUE_FINE.md) | 阻止 FileBrowser 通过越界符号链接读取或覆盖用户作用域外文件 | `filebrowser/filebrowser` | 仅跨平台 | 代码 | L2 子模块编译 | `go_pkg` |
| C129 | [粗](cases/C129/ISSUE_COARSE.md) / [细](cases/C129/ISSUE_FINE.md) | 在 POSIX Shell 引号转义中覆盖花括号与非 ASCII 字节 | `comex/rust-shlex` | 仅跨语言 | 代码 | L1 完整项目 | `cargo_pkg` |
| C130 | [粗](cases/C130/ISSUE_COARSE.md) / [细](cases/C130/ISSUE_FINE.md) | 对 Algernon 权限中间件的路径前缀校验执行大小写无关匹配 | `xyproto/algernon` | 仅跨平台 | 代码 | L2 子模块编译 | `go_pkg` |
| C131 | [粗](cases/C131/ISSUE_COARSE.md) / [细](cases/C131/ISSUE_FINE.md) | 对自动更新 IPC 处理器的安装格式与重定向目标域名实施白名单校验 | `truelockmc/streambert` | 仅跨平台 | 代码 | L2 子模块编译 | `node` |
| C132 | [粗](cases/C132/ISSUE_COARSE.md) / [细](cases/C132/ISSUE_FINE.md) | 加固字幕 ZIP 解压大小上限与 IPC 字幕路径校验 | `truelockmc/streambert` | 仅跨平台 | 代码 | L2 子模块编译 | `node` |
| C133 | [粗](cases/C133/ISSUE_COARSE.md) / [细](cases/C133/ISSUE_FINE.md) | 安全保留并转义虚拟环境控制台脚本中的解释器路径 | `pypa/virtualenv` | 两者兼具 | 代码 | L1 完整项目 | `python` |
| C134 | [粗](cases/C134/ISSUE_COARSE.md) / [细](cases/C134/ISSUE_FINE.md) | 在进入 JNI 原生层前校验 Snappy 长度上限与数组切片范围 | `xerial/snappy-java` | 仅跨语言 | 代码 | L1 完整项目 | `javac_jar` |
| C135 | [粗](cases/C135/ISSUE_COARSE.md) / [细](cases/C135/ISSUE_FINE.md) | 阻断 Groovy 沙箱中绕过白名单检查的构造器调用 | `jenkinsci/script-security-plugin` | 仅跨语言 | 代码 | L2 子模块编译 | `javac_jar` |
| C136 | [粗](cases/C136/ISSUE_COARSE.md) / [细](cases/C136/ISSUE_FINE.md) | 在 Wasmtime 组件借用资源提升时强制执行句柄数量上限 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C137 | [粗](cases/C137/ISSUE_COARSE.md) / [细](cases/C137/ISSUE_FINE.md) | 在组件模型 Flags 提升时校验位偏移不超过声明字段数 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C138 | [粗](cases/C138/ISSUE_COARSE.md) / [细](cases/C138/ISSUE_FINE.md) | 当路径不再是目录时从 dirCache 清除缓存以防止符号链接覆盖越界 | `isaacs/node-tar` | 仅跨平台 | 代码 | L1 完整项目 | `node` |
| C139 | [粗](cases/C139/ISSUE_COARSE.md) / [细](cases/C139/ISSUE_FINE.md) | 在 WAMR WASI poll_oneoff 中按订阅总数校验输入输出缓冲区边界 | `bytecodealliance/wasm-micro-runtime` | 仅跨语言 | 代码 | L1 完整项目 | `cpp_module` |
| C140 | [粗](cases/C140/ISSUE_COARSE.md) / [细](cases/C140/ISSUE_FINE.md) | 在 Zstd JNI 直接缓冲区边界校验中避免 32 位整数溢出 | `luben/zstd-jni` | 仅跨语言 | 代码 | L1 完整项目 | `jni` |
| C141 | [粗](cases/C141/ISSUE_COARSE.md) / [细](cases/C141/ISSUE_FINE.md) | 在将 InBuffer 传入底层 C zstd 前强制校验 pos 不超过缓冲区长度 | `gyscos/zstd-rs` | 仅跨语言 | 代码 | L1 完整项目 | `cargo_pkg` |
| C142 | [粗](cases/C142/ISSUE_COARSE.md) / [细](cases/C142/ISSUE_FINE.md) | 在 Node 兼容层 child_process 启用 shell 选项时对独立参数列表执行安全转义 | `denoland/deno` | 仅跨语言 | 代码 | L2 子模块编译 | `ts_transpile` |
| C143 | [粗](cases/C143/ISSUE_COARSE.md) / [细](cases/C143/ISSUE_FINE.md) | 加固 ExifTool 任务参数与标签名校验以阻止换行符和选项注入 | `photostructure/exiftool-vendored.js` | 仅跨语言 | 代码 | L2 子模块编译 | `ts_transpile` |
| C144 | [粗](cases/C144/ISSUE_COARSE.md) / [细](cases/C144/ISSUE_FINE.md) | 在渲染 SVG Artifact 前使用 DOMPurify 清理脚本与事件处理器以防止 XSS | `lobehub/lobe-chat` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C145 | [粗](cases/C145/ISSUE_COARSE.md) / [细](cases/C145/ISSUE_FINE.md) | 在解析组件文件路径前集中拦截 UNC 路径、驱动器前缀与空字节穿越模式 | `streamlit/streamlit` | 仅跨平台 | 代码 | L2 子模块编译 | `py_compile_pkg` |
| C146 | [粗](cases/C146/ISSUE_COARSE.md) / [细](cases/C146/ISSUE_FINE.md) | 限制 WASI OutputStream::check_write 返回额度以防止 guest 触发宿主超大内存分配 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C147 | [粗](cases/C147/ISSUE_COARSE.md) / [细](cases/C147/ISSUE_FINE.md) | 钳制 wasi-http 零值 between_bytes_timeout 以避免 Tokio interval 触发宿主 panic | `bytecodealliance/wasmtime` | 两者兼具 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C148 | [粗](cases/C148/ISSUE_COARSE.md) / [细](cases/C148/ISSUE_FINE.md) | 在 wasi-http 校验出站请求 path_with_query 必须为空或以斜杠/问号开头 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C149 | [粗](cases/C149/ISSUE_COARSE.md) / [细](cases/C149/ISSUE_FINE.md) | 在 wasi-http outgoing_handler::handle 中强制校验请求头 Content-Length | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C150 | [粗](cases/C150/ISSUE_COARSE.md) / [细](cases/C150/ISSUE_FINE.md) | 在 WASI 路径重命名原语中严格拒绝普通文件携带尾部斜杠 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C151 | [粗](cases/C151/ISSUE_COARSE.md) / [细](cases/C151/ISSUE_FINE.md) | 为 Tauri IPC 请求引入运行时随机 Invoke Key 防止未授权 iframe 绕过来源检查 | `tauri-apps/tauri` | 两者兼具 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C152 | [粗](cases/C152/ISSUE_COARSE.md) / [细](cases/C152/ISSUE_FINE.md) | 在拼接 Stata ado 包安装命令前校验包名与源地址以防止跨语言命令注入 | `SepineTam/mcp-for-stata` | 仅跨语言 | 代码 | L2 子模块编译 | `py_compile_pkg` |
| C153 | [粗](cases/C153/ISSUE_COARSE.md) / [细](cases/C153/ISSUE_FINE.md) | 在 Zstd 上下文与流对象持有压缩/解压字典期间保持共享锁以防止释放后使用 | `luben/zstd-jni` | 仅跨语言 | 代码 | L1 完整项目 | `jni` |
| C154 | [粗](cases/C154/ISSUE_COARSE.md) / [细](cases/C154/ISSUE_FINE.md) | 为 Vitest UI API 默认关闭文件写入与任意执行权限（allowWrite / allowExec） | `vitest-dev/vitest` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C155 | [粗](cases/C155/ISSUE_COARSE.md) / [细](cases/C155/ISSUE_FINE.md) | 在 Zstd JNI 直接缓冲区字典训练前校验样本长度非负与总大小上限 | `luben/zstd-jni` | 仅跨语言 | 代码 | L1 完整项目 | `jni` |
| C156 | [粗](cases/C156/ISSUE_COARSE.md) / [细](cases/C156/ISSUE_FINE.md) | 在调用 Snappy 原生压缩解压前全量校验缓冲区边界与声明长度 | `xerial/snappy-java` | 仅跨语言 | 代码 | L1 完整项目 | `javac_jar` |
| C157 | [粗](cases/C157/ISSUE_COARSE.md) / [细](cases/C157/ISSUE_FINE.md) | 在 esbuild 本地开发服务器中拒绝包含反斜杠的请求路径 | `evanw/esbuild` | 仅跨平台 | 代码 | L2 子模块编译 | `go_pkg` |
| C158 | [粗](cases/C158/ISSUE_COARSE.md) / [细](cases/C158/ISSUE_FINE.md) | 限制 CycloneDX npm 运行器仅以无 Shell 方式经由 Node 执行合法 JS 脚本 | `CycloneDX/cyclonedx-node-npm` | 两者兼具 | 代码 | L2 子模块编译 | `ts_transpile` |
| C159 | [粗](cases/C159/ISSUE_COARSE.md) / [细](cases/C159/ISSUE_FINE.md) | 强化 Dulwich NTFS 路径校验并在全平台默认启用 protectNTFS 防护 | `jelmer/dulwich` | 仅跨平台 | 代码 | L2 子模块编译 | `py_compile_pkg` |
| C160 | [粗](cases/C160/ISSUE_COARSE.md) / [细](cases/C160/ISSUE_FINE.md) | 修复 pam-rs 中 PamHandle::get_user 向 C FFI 传入不可变引用导致的未定义行为 | `lvkv/pam-rs` | 仅跨语言 | 代码 | L1 完整项目 | `cargo_pkg` |
| C161 | [粗](cases/C161/ISSUE_COARSE.md) / [细](cases/C161/ISSUE_FINE.md) | 在 aws-lambda-nodejs 本地打包中改用参数数组直接执行以消除命令注入 | `aws/aws-cdk` | 仅跨语言 | 代码 | L2 子模块编译 | `ts_transpile` |
| C162 | [粗](cases/C162/ISSUE_COARSE.md) / [细](cases/C162/ISSUE_FINE.md) | 校验 JupyterLab Desktop 服务器信息 IPC 请求来源并限制 LabView 跨源导航 | `jupyterlab/jupyterlab-desktop` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C163 | [粗](cases/C163/ISSUE_COARSE.md) / [细](cases/C163/ISSUE_FINE.md) | 在 OpenAM Groovy 沙箱值过滤器中前置拦截进程执行扩展方法 | `OpenIdentityPlatform/OpenAM` | 仅跨语言 | 代码 | L2 子模块编译 | `javac_jar` |
| C164 | [粗](cases/C164/ISSUE_COARSE.md) / [细](cases/C164/ISSUE_FINE.md) | 在 rustls-ffi 创建客户端连接时复制 server_name 消除跨语言 FFI 释放后使用 | `rustls/rustls-ffi` | 仅跨语言 | 代码 | L1 完整项目 | `cargo_pkg` |
| C165 | [粗](cases/C165/ISSUE_COARSE.md) / [细](cases/C165/ISSUE_FINE.md) | 加固 Legcord 主题管理路径边界校验与附加启动参数/配置键白名单过滤 | `Legcord/Legcord` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C166 | [粗](cases/C166/ISSUE_COARSE.md) / [细](cases/C166/ISSUE_FINE.md) | 在未配置 AppManifest 时仍对远程来源的 Tauri 自定义 IPC 命令强制执行 ACL 校验 | `tauri-apps/tauri` | 两者兼具 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C167 | [粗](cases/C167/ISSUE_COARSE.md) / [细](cases/C167/ISSUE_FINE.md) | 对 JupyterLab Desktop 远程服务器连接对话框与欢迎页模板中的用户输入执行 HTML 转义 | `jupyterlab/jupyterlab-desktop` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C168 | [粗](cases/C168/ISSUE_COARSE.md) / [细](cases/C168/ISSUE_FINE.md) | 加固 Readest 的 OPDS 代理重定向 SSRF 校验与对象存储上传文件名穿越过滤 | `readest/readest` | 两者兼具 | 代码 | L2 子模块编译 | `ts_transpile` |
| C169 | [粗](cases/C169/ISSUE_COARSE.md) / [细](cases/C169/ISSUE_FINE.md) | 加固 EdgeEver 桌面端本地资源响应头、窗口导航凭据拦截、归档解压边界与可信 ACP 路径校验 | `tianma-if/edgeever` | 仅跨平台 | 代码 | L2 子模块编译 | `node` |
| C170 | [粗](cases/C170/ISSUE_COARSE.md) / [细](cases/C170/ISSUE_FINE.md) | 在 Joplin 桌面端通过 shell 打开本地附件与链接前强制执行安全扩展名校验与确认 | `laurent22/joplin` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C171 | [粗](cases/C171/ISSUE_COARSE.md) / [细](cases/C171/ISSUE_FINE.md) | 在 SiYuan Mermaid SVG 渲染管线中执行 DOMPurify 净化以阻断 javascript: 链接 XSS | `siyuan-note/siyuan` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C172 | [粗](cases/C172/ISSUE_COARSE.md) / [细](cases/C172/ISSUE_FINE.md) | 加固 ArcadeDB GraalVM 多语言脚本引擎的 HostAccess 反射沙箱与管理员权限校验 | `ArcadeData/arcadedb` | 仅跨语言 | 代码 | L2 子模块编译 | `javac_jar` |
| C173 | [粗](cases/C173/ISSUE_COARSE.md) / [细](cases/C173/ISSUE_FINE.md) | 为 Floci VTL 模板引擎启用 Apache Velocity SecureUberspector 与执行预算沙箱以阻断反射 RCE | `floci-io/floci` | 仅跨语言 | 代码 | L2 子模块编译 | `javac_jar` |
| C174 | [粗](cases/C174/ISSUE_COARSE.md) / [细](cases/C174/ISSUE_FINE.md) | 修复 Cloudflare Quiche 中 quiche_connection_id_iter_next 返回悬垂指针导致的释放后使用 | `cloudflare/quiche` | 仅跨语言 | 代码 | L1 完整项目 | `cargo_pkg` |
| C175 | [粗](cases/C175/ISSUE_COARSE.md) / [细](cases/C175/ISSUE_FINE.md) | 统一 node-tar 路径预约队列的 Unicode 折叠规范化以阻断 ß/ss 并发竞争绕过 | `isaacs/node-tar` | 仅跨平台 | 代码 | L1 完整项目 | `node` |
| C176 | [粗](cases/C176/ISSUE_COARSE.md) / [细](cases/C176/ISSUE_FINE.md) | 阻断 app-builder ZIP 解压中的符号链接目标越界与经由符号链接写文件 | `develar/app-builder` | 仅跨平台 | 代码 | L1 完整项目 | `go_pkg` |
| C177 | [粗](cases/C177/ISSUE_COARSE.md) / [细](cases/C177/ISSUE_FINE.md) | 收窄 Pake 的 Tauri 原生 IPC 远程来源能力至已配置源并声明命令权限白名单 | `tw93/pake` | 两者兼具 | 代码 | L1 完整项目 | `cargo_pkg` |
| C178 | [粗](cases/C178/ISSUE_COARSE.md) / [细](cases/C178/ISSUE_FINE.md) | 在 Cordova HTTP 桥接层接管重定向并剥离跨源凭据请求头与隔离 Cookie | `silkimen/cordova-plugin-advanced-http` | 两者兼具 | 代码 | L1 完整项目 | `node` |
| C179 | [粗](cases/C179/ISSUE_COARSE.md) / [细](cases/C179/ISSUE_FINE.md) | 校验 mcp-for-stata 执行 do 文件时的 log_file_name 以阻断 Stata 命令注入与路径穿越 | `SepineTam/mcp-for-stata` | 仅跨语言 | 代码 | L2 子模块编译 | `py_compile_pkg` |
| C180 | [粗](cases/C180/ISSUE_COARSE.md) / [细](cases/C180/ISSUE_FINE.md) | 校验 Tabby Electron SFTP 下载与远程编辑路径边界以防止目录穿越写入 | `Eugeny/tabby` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C181 | [粗](cases/C181/ISSUE_COARSE.md) / [细](cases/C181/ISSUE_FINE.md) | 在 Snappy.uncompress 进入 JNI 原生解压前校验目标数组与 ByteBuffer 剩余容量 | `xerial/snappy-java` | 仅跨语言 | 代码 | L2 子模块编译 | `javac_jar` |
| C182 | [粗](cases/C182/ISSUE_COARSE.md) / [细](cases/C182/ISSUE_FINE.md) | 移除 ArcadeDB 触发器脚本的 java.lang.* 宿主包放行并禁用 GraalJS 引擎 I/O 与跨语言访问 | `ArcadeData/arcadedb` | 仅跨语言 | 代码 | L2 子模块编译 | `javac_jar` |
| C183 | [粗](cases/C183/ISSUE_COARSE.md) / [细](cases/C183/ISSUE_FINE.md) | 限制 draw.io Desktop 渲染进程只读文件 IPC 仅访问用户授权路径以阻断任意本地文件读取 | `jgraph/drawio-desktop` | 仅跨平台 | 代码 | L1 完整项目 | `node` |
| C184 | [粗](cases/C184/ISSUE_COARSE.md) / [细](cases/C184/ISSUE_FINE.md) | 对 SiYuan 属性视图名称在前端渲染与内核模板替换中执行 HTML 转义以阻断存储型 XSS | `siyuan-note/siyuan` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C185 | [粗](cases/C185/ISSUE_COARSE.md) / [细](cases/C185/ISSUE_FINE.md) | 在 WAMR uvwasi 的 wasi_path_symlink 入口校验符号链接目标路径以防止沙箱逃逸 | `bytecodealliance/wasm-micro-runtime` | 两者兼具 | 代码 | L1 完整项目 | `cpp_module` |
| C186 | [粗](cases/C186/ISSUE_COARSE.md) / [细](cases/C186/ISSUE_FINE.md) | 在 Wasmtime WASI Preview 0 的 poll_oneoff 中扣减订阅数组宿主燃料以阻断燃料绕过 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C187 | [粗](cases/C187/ISSUE_COARSE.md) / [细](cases/C187/ISSUE_FINE.md) | 加固 Wasmtime wasi-http p3 响应体 Content-Length 帧校验与禁止尾部头过滤 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C188 | [粗](cases/C188/ISSUE_COARSE.md) / [细](cases/C188/ISSUE_FINE.md) | 修复 Wasmtime 组件模型字符串转码跳板在 32 位字节长度左移时缺少边界校验导致的越界写入 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C189 | [粗](cases/C189/ISSUE_COARSE.md) / [细](cases/C189/ISSUE_FINE.md) | 收紧 FH6-HorizonTuner 桌面端 Tauri 覆盖窗口能力配置并强制特权 IPC 仅限主窗口调用 | `eddie772tw/FH6-HorizonTuner` | 仅跨平台 | 代码 | L1 完整项目 | `cargo_pkg` |
| C190 | [粗](cases/C190/ISSUE_COARSE.md) / [细](cases/C190/ISSUE_FINE.md) | 禁用 time crate 在 Unix 平台调用非线程安全 libc::localtime_r/tzset 以消除跨语言 FFI 数据竞争崩溃 | `time-rs/time` | 两者兼具 | 代码 | L1 完整项目 | `cargo_pkg` |
| C191 | [粗](cases/C191/ISSUE_COARSE.md) / [细](cases/C191/ISSUE_FINE.md) | 修复 Checkmarx AST CLI 在 Linux 解压 tar.gz 安装包时的路径穿越与过宽文件权限缺陷 | `Checkmarx/ast-cli` | 仅跨平台 | 代码 | L1 完整项目 | `go_pkg` |
| C192 | [粗](cases/C192/ISSUE_COARSE.md) / [细](cases/C192/ISSUE_FINE.md) | 在 SiYuan 集市包展示字段清洗中对包作者名执行 HTML 转义以阻断 XSS | `siyuan-note/siyuan` | 仅跨平台 | 代码 | L2 子模块编译 | `go_pkg` |
| C193 | [粗](cases/C193/ISSUE_COARSE.md) / [细](cases/C193/ISSUE_FINE.md) | 在 NiceGUI 文件上传处理中同时剥离正斜杠与反斜杠路径组件以阻断跨平台文件名路径穿越 | `zauberzeug/nicegui` | 仅跨平台 | 代码 | L2 子模块编译 | `py_compile_pkg` |
| C194 | [粗](cases/C194/ISSUE_COARSE.md) / [细](cases/C194/ISSUE_FINE.md) | 修复 pillow_heif C 扩展编码平面校验中的 32 位整数溢出导致的越界读与段错误 | `bigcat88/pillow_heif` | 仅跨语言 | 代码 | L1 完整项目 | `cpp_module` |
| C195 | [粗](cases/C195/ISSUE_COARSE.md) / [细](cases/C195/ISSUE_FINE.md) | 限制 Bruno Electron 主进程窗口打开处理器仅对 http/https 协议调用 shell.openExternal | `usebruno/bruno` | 仅跨平台 | 代码 | L2 子模块编译 | `node` |
| C196 | [粗](cases/C196/ISSUE_COARSE.md) / [细](cases/C196/ISSUE_FINE.md) | 修复 Wasmtime WASIp1 fd_renumber 重复分配或 u32::MAX 重编号引发的宿主 Panic 漏洞 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C197 | [粗](cases/C197/ISSUE_COARSE.md) / [细](cases/C197/ISSUE_FINE.md) | 在 Tauri 文件系统作用域授权中转义路径内的 glob 通配符以阻断作用域扩大越权访问 | `tauri-apps/tauri` | 仅跨平台 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C198 | [粗](cases/C198/ISSUE_COARSE.md) / [细](cases/C198/ISSUE_FINE.md) | 为 Wasmtime WASI 宿主读取与随机数接口实施单次分配上限以阻断客户机触发的宿主内存耗尽 | `bytecodealliance/wasmtime` | 仅跨语言 | 代码 | L2 子模块编译 | `cargo_pkg` |
| C199 | [粗](cases/C199/ISSUE_COARSE.md) / [细](cases/C199/ISSUE_FINE.md) | 限制 Conductor GraalJS 脚本评估器宿主类访问并关闭 Python 评估器全权访问以阻断远程代码执行 | `conductor-oss/conductor` | 仅跨语言 | 代码 | L2 子模块编译 | `javac_jar` |
| C200 | [粗](cases/C200/ISSUE_COARSE.md) / [细](cases/C200/ISSUE_FINE.md) | 在 Mako 模板构造与查找中统一归一化反斜杠 URI 分隔符以阻断跨平台路径穿越 | `sqlalchemy/mako` | 仅跨平台 | 代码 | L1 完整项目 | `python` |
| C201 | [粗](cases/C201/ISSUE_COARSE.md) / [细](cases/C201/ISSUE_FINE.md) | 对 Vitest 手动模拟模块源码生成参数执行 JSON.stringify 转义并归一化浏览器 RPC 与拦截器路径 | `vitest-dev/vitest` | 仅跨平台 | 代码 | L2 子模块编译 | `ts_transpile` |
| C202 | [粗](cases/C202/ISSUE_COARSE.md) / [细](cases/C202/ISSUE_FINE.md) | 在 SiYuan 通知推送接口中引入 bluemonday HTML 净化以阻断桌面端通知 XSS | `siyuan-note/siyuan` | 仅跨平台 | 代码 | L2 子模块编译 | `go_pkg` |
| C203 | [粗](cases/C203/ISSUE_COARSE.md) / [细](cases/C203/ISSUE_FINE.md) | 升级 SiYuan 内核 Lute Markdown 引擎以净化表格标题与 Kramdown IAL 属性阻断存储型 XSS | `siyuan-note/siyuan` | 仅跨平台 | 依赖配置 | L2 子模块编译 | `go_pkg` |
| C204 | [粗](cases/C204/ISSUE_COARSE.md) / [细](cases/C204/ISSUE_FINE.md) | 在 Mattermost Desktop 打包后钩子中禁用 Electron EnableNodeCliInspectArguments 熔丝 | `mattermost/desktop` | 仅跨平台 | 代码 | L2 子模块编译 | `node` |
| C205 | [粗](cases/C205/ISSUE_COARSE.md) / [细](cases/C205/ISSUE_FINE.md) | 为 ElectronCapture 配置 afterPack 熔丝加固钩子以禁用 RunAsNode 与 Node 注入熔丝 | `steveseguin/electroncapture` | 仅跨平台 | 代码 | L1 完整项目 | `node` |
| C206 | [粗](cases/C206/ISSUE_COARSE.md) / [细](cases/C206/ISSUE_FINE.md) | 在 MCPVault PathFilter 中引入路径规范化与大小写不敏感匹配以阻断受限目录黑名单绕过 | `bitbonsai/mcpvault` | 仅跨平台 | 代码 | L1 完整项目 | `ts_transpile` |
