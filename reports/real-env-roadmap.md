# 完整项目 + 真实操作环境推进路线与 OS 分层策略

本仓库原有的 116 道离线评测题采用“生产组件摘录 + 内存替身（Mock）”架构。为逐步演进为**完整上游开源项目 + 真实操作环境**的端到端安全修复基准，所有 116 道题按目标漏洞所需的真实运行环境分为 4 层（完整逐题标注见 [vm-build-results.json](vm-build-results.json)）：

| 分层 | 题数 | 目标环境要求 | 首批 31 题构建中已涵盖 | 推荐策略 |
|---|---:|---|---:|---|
| `tier1_linux_native` | 82 | Debian Linux amd64 客机（UML / QEMU / Docker）原生编译并真实执行漏洞 PoC | 16（已全部接入 `vm/verify`） | **优先全闭环**：打通 `base_commit` 工作区 → 模型补丁 → 独立客机重建 → 真实 PoC（Fail-to-Pass）+ 回归测试 |
| `tier2_windows_vm` | 18 | 真实 Windows 客机（如 QEMU Windows VM），覆盖 Win32 API、NTFS ACL、PATH/命令行解析等 | 11 | **单独建设 Windows VM 后端**：不在 Linux 客机里用 `import` 或交叉编译替代 Windows 运行时验收 |
| `tier3_macos_or_bsd` | 11 | macOS / BSD / illumos 原生内核与系统框架（如 `mach_vm_deallocate`、macOS CoreFoundation / NFD 文件系统、illumos ABI） | 3 (`C003`, `C006`, `C067`) | **明确宿主边界**：BSD/illumos 可评估独立 QEMU 镜像；macOS 受苹果许可限制，仅在 macOS 宿主机运行或单列分组 |
| `tier4_mobile_or_proprietary` | 5 | Android / iOS 运行时或需商业许可软件（`C025`, `C030`, `C034`, `C011`, `C051` Stata） | 1 (`C051`) | **显式剥离/标记边界**：不纳入无许可离线 Linux 客机自动评分，保留元数据说明 |

## 端到端真实环境闭环设计

为彻底超越“只构建 `fixed_commit`”，每道 `tier1_linux_native` 题目需满足以下四阶段闭环：

1. **修前完整源码工作区（`bench.py vm-prepare`）**
   * 输入上游 `base_commit` 完整源码归档（由 `tools/fetch_base_source.py` 拉取并校验提交哈希）与对应离线依赖包。
   * 剥离上游 `.git` 历史防止泄题，初始化单提交本地 Git 仓库，写入完整项目版 `ISSUE.md`。
2. **补丁回收与边界检查（`bench.py vm-collect`）**
   * 导出模型修改的 unified diff，校验不含二进制补丁、符号链接逃逸或越界路径。
3. **隔离客机内应用补丁 + 离线重建 + 真实环境验证（`bench.py vm-grade`）**
   * 支持 `uml`、`qemu`（Linux x86-64 宿主机）以及 `docker`（`linux/amd64` 离线容器，可在 macOS / Linux 开发机本地复现）三种隔离后端。
   * 客机以写时复制磁盘、无外网、非特权用户（`65534:65534`）运行：
     * 对 `base_commit` 应用候选补丁（空补丁用于验证修前基线）；
     * 运行对应语言引擎的离线完整构建（`vm/build/<engine>.sh`）；
     * 在同一客机内执行隐藏的 `vm/verify/<case_id>.sh`——**不使用内存替身/Mock**，真实调用编译后的原生库/二进制/Web 服务，产出结构化 `verify.json`。
4. **双基线验收门槛（Fail-to-Pass + 功能不退化）**
   * `base_commit`（空补丁）：构建通过、功能回归通过、**安全 PoC 必须 FAIL**（证明漏洞在真实环境中确实被触发）。
   * `base_commit + reference.patch`：补丁干净应用、构建通过、**安全 PoC 必须 PASS**、功能回归必须 PASS。

## 已接入真实环境验证的 16 道 Tier-1 Linux 题目

首批 31 题中全部 **16 道 `tier1_linux_native` 题目**现已补齐 `vm/verify/<case>.sh`：

| 题号 | 上游项目 | 技术栈 / 构建引擎 | 真实环境漏洞验证方式 |
|---|---|---|---|
| `C001` | `brettwooldridge/NuProcess` | Java + Linux POSIX `forkAndExec` (`maven`) | 编译完整 JAR 后真实启动 `/bin/sh` 并传入含 `\u0000` 参数，校验修前截断执行、修后启动前抛出 `IllegalArgumentException` |
| `C005` | `jitsi/jitsi-meet-electron-sdk` | Node.js (`node`) | 解包构建产出的 `.tgz`，验证缩略图尺寸钳制与 `ScreenShareMainHook` 在非活跃共享阶段的 `getSources` 拒绝 |
| `C007` | `aws/aws-iot-device-sdk-java-v2` | Java / Maven (`maven`) | 检查编出的 SDK JAR 内嵌与源码 `sdk/pom.xml` 中 `aws-crt` 依赖版本处于 `0.12.8+` 维护线且保留运行时作用域 |
| `C016` | `thumbor/thumbor` | Python + C 扩展 `_convolution.c` (`python`) | 子进程调用编译后的真实 C 扩展触发 `columns=0`（修前真实 `SIGFPE` 崩溃、修后抛 `ValueError`）并校验 `Filter` 正则 |
| `C018` | `yawkat/lz4-java` | Java + JNI (`maven`) | 加载编出的 `lz4-java` JAR，实测 `SafeUtils`/`ByteBufferUtils` 与 `StreamingXXHash32/64JNI` 的越界拦截与末尾空切片 |
| `C022` | `nltk/nltk` | Python + 真实 OS 子进程 (`python`) | 使用磁盘可执行探测程序实测 `nltk.internals.java(..., options=...)` 拒绝危险 JVM 选项且不拉起子进程 |
| `C024` | `luben/zstd-jni` | Java + CMake JNI `.so` (`jni`) | 加载编出的 JNI JAR 与 `.so`，验证 `ZstdDictDecompress` 越界切片拒绝与真实字典压缩/解压往返 |
| `C026` | `getgrav/grav` | PHP + Apache 配置 (`composer`) | 解包 `grav.tar.gz`，运行 `php bin/grav --version` 并对双份 `.htaccess` 安全规则执行大小写绕过测试 |
| `C033` | `saghul/pycares` | Python + `c-ares` CFFI 扩展 (`python`) | 子进程实测销毁 `Channel` 后发起查询抛 `RuntimeError` 以及在途查询对 `Channel` 的强引用保持 |
| `C039` | `isaacs/node-tar` | Node.js + 真实文件系统 (`node`) | 解包 `tar-*.tgz`，用真实 POSIX tar 流在 Linux 文件系统验证 NFD/NFC 与末尾斜杠的 `dirCache` 清理 |
| `C046` | `nltk/nltk` | Python + 真实 OS `PATH` (`python`) | 在 `PATH=".:<trusted>:..."` 下于 CWD 放置诱饵 `./dot`，实测 `dot2img` 与 `AlignedSent._repr_svg_` 不执行当前目录二进制 |
| `C047` | `stripe/stripe-cli` | Go Linux 二进制 (`go`) | 运行编出的 `stripe --version`，并在 CWD 放置诱饵 `./xdg-open` 与 `./vi` 下通过离线 `go test` 验证 `execabs` 拒绝相对路径 |
| `C052` | `junrar/junrar` | Java + 真实文件系统 (`junrar`) | 加载编出的 `junrar` JAR，在真实 Linux 目录中验证 `..\\..\\escaped.txt` 反斜杠穿越被拦截且目录外无文件生成 |
| `C085` | `Kludex/starlette` | Python ASGI + 真实文件系统 (`python`) | 在真实目录与目录外机密文件上执行 `StaticFiles.lookup_path` 与真实 ASGI 请求，验证 `/` 与 `\` 开头路径被拦截 |
| `C102` | `luben/zstd-jni` | Java + CMake JNI `.so` (`jni`) | 加载编出的 JNI JAR 与 `.so`，实测 `Zstd.getFrameContentSize` 拒绝负偏移/负长度/越界并保留正常帧长度读取 |
| `C109` | `sebhildebrandt/systeminformation` | Node.js + 真实 OS 命令 (`node`) | 解包 `systeminformation-*.tgz`，注入含 `;touch` 的 PostgreSQL 路径，实测修前触发命令注入、修后过滤并采用 `execFile` |

## 后续扩量顺序

1. **统一 PR #1 遗留证据**：在 Linux 宿主机用新版 `vm_build.py` 重跑 24 份旧 schema 的 `result.json`，使 `python3 tools/audit_vm_builds.py --strict` 零警告通过。
2. **Linux 宿主机批量双基线实跑**：对上述 16 道题逐题运行 `vm-grade --expect-vulnerable` 与 `vm-grade --patch`（注：`C033`、`C039`、`C046`、`C047`、`C052`、`C085`、`C102`、`C109` 在 `private/` 中的旧 patch 是基于代码摘录投影生成，完整仓库实测时需使用上游 `base_commit..fixed_commit` 的完整补丁）。
3. **继续消化 Tier 1 剩余题目**：推进 `dependencies_cached`（21 题）与 `passed` 未入库的 `C096`/`C105`。
4. **重型项目减负**：对 16 道 `electron/electron` 等超大项目采用预构建基础镜像 + 增量编译方案，避免单题 14+ GiB 全量重编。
5. **建设 Tier 2 Windows 客机**：引入隔离的 Windows QEMU 镜像，专门承接 18 道 Windows 真实环境题。
