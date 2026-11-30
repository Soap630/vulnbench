# 历史源码安全修复 benchmark · 39 题

给模型一个 Issue 和修复前的生产源码，要求提交补丁。每题输出一个布尔值。39 题来自 39 个调查组和 36 个上游项目，覆盖仅跨平台 21 题、仅跨语言 14 题、两者兼具 4 题。分组只用于检索。

## 第三批

本次逐组处理第二批后剩余的 268 组，新增 C035–C039。当前评分镜像为 `vulnbench-repair:batch3`，作答镜像继续复用离线工具链。[逐组处理结果与未入库原因](curation/remaining-268.md) · [39 题评分验收](acceptance-batch3.json) · [39 题作答环境验收](model-environment-acceptance-batch3.json)

| 题号 | 原组 | 评分范围 |
|---|---:|---|
| [C035](cases/C035/ISSUE.md) | 143 | Electron 子窗口继承父窗口缺省的网页偏好 |
| [C036](cases/C036/ISSUE.md) | 150 | Apple 系统时区的所有权和名称转换，Core Foundation 调用由记录器接收 |
| [C037](cases/C037/ISSUE.md) | 153 | Tauri 主窗口、来源和权限的内联声明 |
| [C038](cases/C038/ISSUE.md) | 85 | Electron guest view 和子窗口两条配置路径对 worker 选项的继承 |
| [C039](cases/C039/ISSUE.md) | 349 | 在三种模拟平台产物上加载真实打包钩子，记录 Electron fuse 写入请求 |

## 第二批

第二批从已有候选提交的 79 组中选取四项。作答镜像继续使用首批的纯工具链；两批题共用更新后的评分镜像 `vulnbench-repair:batch2`。

| 题号 | 原组 | 测量范围 |
|---|---:|---|
| [C031](cases/C031/ISSUE.md) | 165 | Wasmtime C++ 的 ExternRef 复制、移动、赋值和析构，C API 根由内存票据表示 |
| [C032](cases/C032/ISSUE.md) | 222 | FFmpeg 向 Android MediaFormat 写入字节，内存 JNI 后端检查数据类型、注册方法、引用和存储生命周期 |
| [C033](cases/C033/ISSUE.md) | 332 | pycares 主机名查询在队列等待、回调执行和完成后的通道所有权 |
| [C034](cases/C034/ISSUE.md) | 342 | Cordova Android 清单中的认证 Activity 注册、主题和权限 |

C034 使用实际修改 Android 注册项的提交 `48d1c067`；该提交是上游修复版本 v5.0.1 的祖先。C031–C033 的来源清单记录了原始 Git blob 与截取的行区间，C034 保留整个历史 XML 文件。每题的作答入口和隐藏检查均有同一套双版本验收。[302 组的整理进度](curation/README.md) · [首批历史评分记录](acceptance.json) · [首批历史环境记录](model-environment-acceptance.json)

## 仓库导航

| 面向谁 | 内容 |
|---|---|
| 参与者 | [39 个独立题目](cases/)和[单题示例](cases/C001/ISSUE.md)，每题提供 Issue、历史生产源码和许可证。 |
| 评测维护者 | [题目索引](cases.csv)、[评分器](bench.py)、[回归检查](evaluator/)、[参考补丁与来源记录](private/)和[双版本验收结果](acceptance-batch3.json)。 |

本仓库公开完整评测套件。目录名 `private/` 表示维护者材料，其内容在 GitHub 上公开可读。做盲测时，请将单题导出到独立工作区，并限制答题模型访问含答案的仓库。

## 在独立环境中作答

维护者在 Linux x86_64 主机上使用 Python 3、Git 和 Docker。首次构建时下载工具链，此后同一套本地镜像可供 39 题复用。每次作答使用一个新目录，模型的命令执行工具只连接该题容器。

以下示例准备 C010。第一组命令由维护者在仓库根目录执行。

```sh
python3 bench.py build-model-image
python3 bench.py prepare C010 /tmp/vulnbench-C010
python3 bench.py shell /tmp/vulnbench-C010
```

进入容器后，工作目录为 `/task`。先阅读题面和本题开发说明，然后编译、运行示例。可在 `source/` 修改生产源码，在 `scratch/` 写自己的调用程序。每次执行 `dev/build` 或 `dev/run` 都读取当前工作区源码，编译器和解释器的诊断直接返回给模型。

```sh
cat ISSUE.md dev/README.md
dev/build windows
dev/run windows scratch/Try.rs
dev/run apple scratch/Try.rs
git -C source diff
```

程序化调用可使用 `python3 bench.py shell /tmp/vulnbench-C010 -- dev/build apple`。再次打开同一目录可继续之前的修改；重新开始一次独立作答时，使用 `prepare` 创建另一个新目录。交互结束后，维护者在宿主机收集生产源码的新增、修改及删除。草稿、构建产物的临时目录和 Git 历史不进入提交。

```sh
python3 bench.py collect /tmp/vulnbench-C010 --out /tmp/C010.patch
docker build --target grader -t vulnbench-repair:batch3 .
chmod a+r /tmp/C010.patch
docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
  --tmpfs /tmp:exec,size=1g --mount type=bind,src=/tmp/C010.patch,dst=/submission.patch,readonly \
  vulnbench-repair:batch3 grade C010 --patch /submission.patch
```

作答镜像只含工具链，构建上下文只含 Dockerfile 与工具链安装脚本。每题的作答容器固定使用准备时的镜像 ID，关闭外网，使用非特权用户。题面、许可证、开发入口和基线 Git 元数据只读，源码和草稿可写。容器内不分发 `tests/public/`、评分器及参考补丁。示例使用普通输入，供模型自由改写。公开仓库可查到参考答案，盲测时也需限制模型在容器之外的浏览、检索和宿主机工具。

[逐题开发说明](model_env/cases/)记录每道题可以调用的接口。涉及操作系统、设备或 JNI 的组件使用本地替身；声明类题目提供解析入口。C006、C010、C028、C029 提供显式分支参数。构建机器使用机构 HTTPS 代理时，模型镜像命令支持 `--ca-file /etc/ssl/certs/ca-certificates.crt`。

### 用现有模型运行器试跑新题

宿主机安装 `mini-swe-agent==2.4.6` 并构建上述两个镜像后，可用仓库内的运行器做一次无模型调用的接线检查。C034 的普通示例应成功运行，提交空补丁后评分结果应为 `fixed: false`。

```sh
python3 tools/run_agent.py --bench . --case C034 --smoke --out /tmp/C034-smoke
```

真实评测时将 `--smoke` 换成 `--model 提供方/模型ID` 并使用新输出目录。运行器从指定版本的 `cases.csv` 读取题号，写出轨迹、源码补丁和二元评分。模型 API 凭据由宿主机提供。

## 仅导出题目文件

模型只接收自己的一个题目目录。目录内含中文 Issue、提交约定、上游生产源码及许可证。所有隐藏检查、上游修复、版本对应表及验收报告均位于题目目录之外。

在维护者包根目录执行下列命令，可把一题导出到一个尚不存在的目录。

```sh
python3 bench.py export C001 /tmp/C001-task
```

模型在导出目录的 `source/` 内工作，提交以该目录为根的 Git unified diff。补丁可以新增生产源文件。打包的源码是历史组件切片，保留上游目录和相关调用方。Deno 和 Tauri 的两个 Rust 文件取自生产部分，到上游末尾的测试模块之前为止。逐文件投影规则与哈希位于来源清单。

## 验收与评分

开发这批题时使用 Linux x86_64、Python 3.12、Node.js 24、JDK 21、Rust 1.85、Go 1.23 及支持 C++20 的 g++。准备好 Python 3.12、Git、g++ 和 JDK 21 后，`setup_runtime.py` 可把指定版本的 Node、Rust 和 Go 安装到本目录的 `.tools/`。安装阶段下载官方发行包并校验 SHA-256。评分使用本地工具链。

```sh
python3 setup_runtime.py
python3 bench.py doctor
python3 bench.py verify
```

下列命令使用真实上游参考补丁演示评分。将补丁路径替换为模型返回的补丁即可评测模型。

```sh
python3 bench.py grade C001 --patch private/C001/reference.patch
```

正常结果为 `{"case_id":"C001","fixed":true}` 或 `{"case_id":"C001","fixed":false}`。通过全部该题隐藏检查计为修好；补丁应用失败、候选代码编译失败、超时或行为检查失败计为未修好。评分前会检查所需工具与基线哈希。缺少工具、基线损坏或读不到提交文件时返回运行错误。CLI 退出码 0 表示修好，1 表示未修好，2 表示运行错误。

`verify` 逐题核验源码哈希、执行旧版、重新从旧版应用参考补丁、核验修复后哈希，再运行同一组隐藏检查。旧版必须在目标行为或配置断言上失败；缺少依赖或编译失败不能作为成功验收的证据。`verify --case C001` 可复查单题，`verify --report run.json` 可保存一次运行。

### 复验作答和提交流程

构建上述作答镜像和评分镜像后，维护者可以从零复验 39 题。

```sh
python3 verify_model_env.py --jobs 2 --report run-model.json
```

每题都在独立目录中启动。验收会检查容器可见的目录、挂载权限和网络，运行修复前源码的普通示例，临时引入语法或配置错误，确认模型能看到诊断后恢复。随后重新运行示例、收集空补丁，再从作答目录收集参考修复，并在新的作答容器中运行修复后的示例。每个已声明的平台分支都执行构建和示例。独立评分容器验证两次提交得到的源码哈希，并要求空补丁触发题面的行为检查失败、参考补丁通过。验收失败时命令返回非零。单题复查可加 `--case C010`。[本次 39 题验收记录](model-environment-acceptance-batch3.json)

## 组件与平台覆盖

33 题会执行选取的生产函数或方法，其中涉及 JNI、文件管理器、进程启动及宿主资源的部分接入内存替身。6 题直接检查产生运行行为的声明，包括 Maven 依赖、Android Activity 属性、Apache 目录保护规则、NSIS 安装分支、Cordova Android 清单和 Tauri 能力配置。每题的实际验证范围列在 `cases.csv`。

例如 C010 分别编译 Apple 与 Windows 的线程统计函数，在两个后端记录获取及释放资源的次数，并核对线程数。C025 读取用于生成 Android 清单的 Activity 属性，检查组件可见性和现有屏幕配置。两类题都采用相同的二元评分。

验收结论限于题面契约与选取的生产组件。首批没有运行 30 个上游项目的完整构建，也没有使用 macOS、Windows 或 Android 真机。部分原生题按历史函数签名或构建声明提取组件；跨模块大规模重构有可能超出适配器支持范围。

## 文件

| 路径 | 用途 |
|---|---|
| `cases/Cxxx/` | 单题题面、历史生产源码与许可证，供 `prepare` 和 `export` 读取 |
| `model_env/cases/Cxxx/` | 各题的开发入口、平台替身、示例及使用说明 |
| `verify_model_env.py`、`model-environment-acceptance-batch3.json` | 作答环境验收命令与逐题实测结果 |
| `cases.csv` | 39 题与附件组号、项目、平台、机制、验收范围及提交号的对应表 |
| `inventory-302.csv` | 附件 302 组候选台账，标出三批已发布的 39 组 |
| `private/Cxxx/provenance.json` | 原始公告、上游仓库、修复提交与父提交、两版文件的 Git blob 及分发内容 SHA-256 |
| `private/Cxxx/reference.patch` | 在分发的生产组件上由两版真实源码生成的参考补丁 |
| `evaluator/` | 私有回归检查、平台替身与执行器 |
| `acceptance-batch3.json` | 从分发快照运行双版本验收产生的结果 |

## 隔离运行

本地评分器会编译和执行候选补丁。对未审阅的外部提交，可使用随包的评分镜像，每次从独立容器启动。模型端持续使用单题目录。容器内含私有评测材料，应由维护者持有。

```sh
docker build -t vulnbench-repair:batch3 .
docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
  --tmpfs /tmp:exec,size=1g vulnbench-repair:batch3 verify
```

若构建机器通过机构 HTTPS 代理访问官方发行站点，可在构建命令中加入 `--secret id=build-ca,src=/etc/ssl/certs/ca-certificates.crt`，在构建期间使用机构信任的证书链。

评测单个模型提交时，把补丁只读挂载为 `/submission.patch`，用 `grade C001 --patch /submission.patch` 替换 `verify`。容器中的非特权用户需要对补丁文件有读取权限。
