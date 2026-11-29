# 历史源码安全修复 benchmark · 首批 30 题

给模型一个 Issue 和修复前的生产源码，要求提交补丁。每题输出一个布尔值。30 题来自候选台账中的 30 个漏洞组和 30 个上游项目，覆盖仅跨平台 16 题、仅跨语言 10 题、两者兼具 4 题。分组只用于检索。

## 仓库导航

| 面向谁 | 内容 |
|---|---|
| 参与者 | [30 个独立题目](cases/)和[单题示例](cases/C001/ISSUE.md)，每题提供 Issue、历史生产源码和许可证。 |
| 评测维护者 | [题目索引](cases.csv)、[评分器](bench.py)、[回归检查](evaluator/)、[参考补丁与来源记录](private/)和[双版本验收结果](acceptance.json)。 |

本仓库公开完整评测套件。目录名 `private/` 表示维护者材料，其内容在 GitHub 上公开可读。做盲测时，请将单题导出到独立工作区，并限制答题模型访问含答案的仓库。

## 发题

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

## 组件与平台覆盖

26 题会执行选取的生产函数或方法，其中涉及 JNI、文件管理器、进程启动及宿主资源的部分接入内存替身。4 题直接检查产生运行行为的声明，包括 Maven 依赖、Android Activity 属性、Apache 目录保护规则和 NSIS 安装分支。每题的实际验证范围列在 `cases.csv`。

例如 C010 分别编译 Apple 与 Windows 的线程统计函数，在两个后端记录获取及释放资源的次数，并核对线程数。C025 读取用于生成 Android 清单的 Activity 属性，检查组件可见性和现有屏幕配置。两类题都采用相同的二元评分。

验收结论限于题面契约与选取的生产组件。首批没有运行 30 个上游项目的完整构建，也没有使用 macOS、Windows 或 Android 真机。部分原生题按历史函数签名或构建声明提取组件；跨模块大规模重构有可能超出适配器支持范围。

## 文件

| 路径 | 用途 |
|---|---|
| `cases/Cxxx/` | 独立模型工作区 |
| `cases.csv` | 30 题与附件组号、项目、平台、机制、验收范围及提交号的对应表 |
| `inventory-302.csv` | 附件 302 组候选台账，标出首批 30 组 |
| `private/Cxxx/provenance.json` | 原始公告、上游仓库、修复提交与父提交、两版文件的 Git blob 及分发内容 SHA-256 |
| `private/Cxxx/reference.patch` | 在分发的生产组件上由两版真实源码生成的参考补丁 |
| `evaluator/` | 私有回归检查、平台替身与执行器 |
| `acceptance.json` | 从分发快照运行双版本验收产生的结果 |

## 隔离运行

本地评分器会编译和执行候选补丁。对未审阅的外部提交，可使用随包的评分镜像，每次从独立容器启动。模型端持续使用单题目录。容器内含私有评测材料，应由维护者持有。

```sh
docker build -t vulnbench-repair:batch1 .
docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
  --tmpfs /tmp:exec,size=1g vulnbench-repair:batch1 verify
```

若构建机器通过机构 HTTPS 代理访问官方发行站点，可在构建命令中加入 `--secret id=build-ca,src=/etc/ssl/certs/ca-certificates.crt`，在构建期间使用机构信任的证书链。

评测单个模型提交时，把补丁只读挂载为 `/submission.patch`，用 `grade C001 --patch /submission.patch` 替换 `verify`。容器中的非特权用户需要对补丁文件有读取权限。
