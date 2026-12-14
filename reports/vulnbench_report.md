# VulnBench 评测流程、题目分析与 mini-swe-agent 两轮评测报告

## 一、环境拉起、Code Agent 答题与独立评判流程

![VulnBench 环境拉起、Code Agent 答题与最终评判流程图](./vulnbench_pipeline.png)

| 阶段 | 核心入口与脚本 | 关键操作 | 隔离与校验机制 |
|---|---|---|---|
| **1. 环境拉起** | [run_vm_suite.py](../tools/run_vm_suite.py)<br>[fetch_vm_build.py](../tools/fetch_vm_build.py)<br>[fetch_base_source.py](../tools/fetch_base_source.py)<br>[`prepare_workspace`](../vm_eval.py#L892-L1004) | 构建 Debian 13 离线多语言镜像 `vulnbench-vm-debian13:v2`；从 Git LFS 预发行版拉取离线依赖；拉取上游 `base_commit` 完整源码并单提交 `git init`，生成 `ISSUE.md`、`DEV_GUIDE.md`、`build-project`。 | 依赖与基线源码 SHA-256 校验；剥离上游 Git 历史；**不挂载 `vm/verify/` 与 `private/`**。 |
| **2. Agent 答题** | [`run_minisweagent`](../tools/run_vm_suite.py#L254-L321)<br>[`VmCaseEnvironment`](../tools/run_vm_suite.py#L148-L251)<br>[`docker_shell_command`](../vm_eval.py#L1007-L1102) | `mini-swe-agent==2.4.6`（LiteLLM）经 `bench.py vm-shell` 在断网容器内读题、运行 `build-project`、在 `scratch/` 编写 PoC、修改 `source/` 并回归验证，输出 `trajectory.json`。 | `--network none`、`--read-only`、`--cap-drop ALL`、`no-new-privileges`、非 root、`source/.git` 只读；默认 40 步 / 1800s / 单命令 600s / 3072 MiB。 |
| **3. 回收评判** | [`collect_patch`](../vm_eval.py#L1130-L1181)<br>[`grade_case`](../vm_eval.py#L1316-L1572)<br>[eval_boot.sh](../vm/build/eval_boot.sh) | 导出 unified diff 并在**全新断网容器**内重新解包 `base_commit` → `patch -p1` → 离线重建 → 执行 `vm/verify/Cxxx.sh`（功能回归 + 真实漏洞 PoC），输出 `grade.json` 与 `summary.json`。 | 核验 `HEAD == base_head_commit`；拒绝二进制/符号链接/路径越界；评分容器 `UID 65534` 执行；需同时满足 `patch ∧ build ∧ func ∧ sec`。 |

---

## 二、题目分类与统计总览（`tier1-linux-100` 评测快照）

> 注：本报告二、三节记录基于 **`tier1-linux-100`（100 题里程碑套件）** 开展的题目统计与 `mini-swe-agent` 两轮基线评测结果；当前仓库已扩展至 **152 题**（详见 [README.md](../README.md)）。

### 1. 任务类型与非代码题明细（`tier1-linux-100` 共 100 题）

该 100 题套件主体为**代码安全修复（93 题）**，同时包含 **7 道依赖升级 / 声明配置 / 混合类题目**：

| 任务类型（`task_type`） | 题数 | 占比 | 具体题号与核心内容 |
|---|---:|---:|---|
| **代码修复（`code`）** | 93 | 93% | 路径穿越、命令注入、JNI/FFI 越界与整数溢出、UAF/锁生命周期、沙箱逃逸、WASI 资源上限、XSS/IPC 来源校验等 |
| **依赖升级（`dependency`）** | 4 | 4% | [C007](../cases/C007/ISSUE_FINE.md)（`aws-crt` `0.12.6→0.12.8`）、[C037](../cases/C037/ISSUE_FINE.md)（`groovy-sandbox` `1.19→1.20`）、[C053](../cases/C053/ISSUE_FINE.md)（`cap-std`/`cap-fs-ext` `4.0.2→4.0.3`）、[C079](../cases/C079/ISSUE_FINE.md)（`http` `1.3.1→1.5.0` 并同步 `Cargo.lock` 校验和） |
| **声明配置（`configuration`）** | 2 | 2% | [C026](../cases/C026/ISSUE_FINE.md)（Grav 两份 `.htaccess` 补加 `[F,NC]` 大小写无关标志）、[C038](../cases/C038/ISSUE_FINE.md)（`uutils/coreutils` Rust `#[cfg]` 目标条件调整） |
| **代码与配置混合（`code+configuration`）** | 1 | 1% | [C057](../cases/C057/ISSUE_FINE.md)（Jenkins `matrix-project-plugin` 改写 `FilterScript.java` 上下文绑定 + 升级 `script-security` 至 `1.54`） |

### 2. 语言工具链 × 构建保真度（L1 / L2）统计

| 语言工具链 | 总题数 | L1 完整项目构建 | L2 子模块/Crate 编译 | 涉及构建引擎（`vm/build/*.sh`） |
|---|---:|---:|---:|---|
| **Rust** | 26 | 5 | 21 | `cargo_pkg` (26) |
| **Node.js / TypeScript** | 25 | 7 | 18 | `node` (15)、`ts_transpile` (8)、`ts_module` (2) |
| **Java / JNI** | 20 | 13 | 7 | `javac_jar` (9)、`jni` (6)、`maven` (4)、`junrar` (1) |
| **Python** | 15 | 11 | 4 | `python` (11)、`py_compile_pkg` (4) |
| **Go** | 8 | 1 | 7 | `go_pkg` (7)、`go` (1) |
| **C / C++** | 5 | 2 | 3 | `cpp_module` (5) |
| **PHP** | 1 | 1 | 0 | `composer` (1) |
| **合计** | **100** | **40** | **60** | 共 14 种离线构建引擎 |

### 3. 缺陷来源维度与高频机制

| 维度 | 题数 | 高频具体机制（出现次数） |
|---|---:|---|
| **仅跨语言** | 49 | 多语言运行时与组件接口（24）、原生函数接口与 ABI（17）、生成代码或命令并解释（12）、通信与网页原生桥（6） |
| **仅跨平台** | 41 | 文件路径与资源定位（25）、网页与宿主权限（14）、进程启动与外部程序调用（9）、身份沙箱/资源管理（2） |
| **两者兼具** | 10 | 同时跨越操作系统与语言/运行时边界（如 Tauri/Wails IPC、Java/Python 调用 Shell 等） |

---

## 三、mini-swe-agent 两轮作答评测总结（20 步 vs 40 步）

### 1. 两轮核心指标总览

| 指标 | 第 1 轮（20 步 / 1200s） | 第 2 轮（40 步 / 450s） | 变化 / 备注 |
|---|---:|---:|---|
| **总通过数 / 通过率** | **26 / 100（26.0%）** | **54 / 100（54.0%）** | **+28 题（+28.0 pp，翻倍以上）** |
| **非空补丁产出 / 命中率** | 32 题 / **81.2%**（26/32） | 63 题 / **85.7%**（54/63） | 只要落盘修改，修复准确率极高 |
| **空补丁（未修改源码）** | **68 题**（67 步数耗尽 + 1 超时） | **37 题**（26 超时 + 11 步数耗尽） | 主瓶颈从“20 步不够”转为“450s 超时” |
| **非空补丁但未通过** | 6 题（4 安全未过 / 1 功能 / 1 构建） | 9 题（5 安全未过 / 3 双未过 / 1 构建） | 实际“修错”比例始终低于 10% |
| **停止原因（`agent_stop`）** | `LimitsExceeded` 92 · `Submitted` 7 · `TimeExceeded` 1 | `TimeExceeded` 43 · `LimitsExceeded` 43 · `Submitted` 14 | 多数通过题系耗尽步数/时间时已改好源码但未显式提交 |
| **中位步数 / 中位耗时** | 20.0 步 / 189.7s | 38.0 步 / 468.2s | R2 受 450s `wall_time_limit` 强截断 |

### 2. 分维度通过率对比

| 分组维度 | 子类（题数） | 第 1 轮（20 步） | 第 2 轮（40 步） | 两轮并集 |
|---|---|---:|---:|---:|
| **语言工具链** | Node.js / TS（25） | 11（44.0%） | **20（80.0%）** | 20（80.0%） |
| | Java / JNI（20，含 JNI 6） | 7（35.0%） | **14（70.0%）**（JNI 6/6） | 15（75.0%） |
| | Python（15） | 4（26.7%） | **10（66.7%）** | 10（66.7%） |
| | Go（8） | 1（12.5%） | 2（25.0%） | 2（25.0%） |
| | Rust（26） | 3（11.5%） | 6（23.1%） | 8（30.8%） |
| | C / C++（5） / PHP（1） | 0（0%） / 0（0%） | 1（20.0%） / 1（100%） | 1 / 1 |
| **构建保真度** | L1 完整项目（40） | 15（37.5%） | **26（65.0%）** | 27（67.5%） |
| | L2 子模块编译（60） | 11（18.3%） | **28（46.7%）** | 30（50.0%） |
| **任务类型** | 代码修复（93） | 26（28.0%） | **50（53.8%）** | 53（57.0%） |
| | 依赖 / 配置 / 混合（7） | 0（0.0%） | **4（57.1%）**（`C026/37/38/53` 通过） | 4（57.1%） |
| **改动规模** | 单文件（58） / 多文件（42） | 37.9% / 9.5% | **62.1% / 42.9%** | 65.5% / 45.2% |
| **缺陷维度** | 仅跨平台（41） / 仅跨语言（49） / 兼具（10） | 26.8% / 20.4% / 50.0% | **63.4% / 44.9% / 60.0%** | 63.4% / 49.0% / 70.0% |