# 历史源码安全修复 benchmark · 116 题

给模型一个 Issue 和修复前的生产源码，要求提交补丁。每题输出一个布尔值。116 题来自 116 个调查组和 77 个上游项目，覆盖仅跨平台 73 题、仅跨语言 34 题、两者兼具 9 题。

此前的全量复验覆盖 C001–C115，逐题包含普通示例、编译诊断恢复、空补丁及参考补丁提交结果。[全量作答环境记录](reports/model-environment-current.json) · [双版本评分记录](reports/acceptance-current.json)

## 使用与解读

[质量复核记录](curation/quality-review.md)汇总了源码规模、已修正的评分问题、来源核验和适用范围。

`cases.csv` 的 `task_type` 将 97 道代码题、4 道代码与配置混合题、10 道声明配置题和 5 道依赖题分开。可按子集和上游项目分别报告通过率。Electron 主仓库占 17 题，Wasmtime 占 9 题；同一上游提交涉及的不同题目应放在同一训练或测试分组。C070 的出处为上游修复提交，来源清单未记录 CVE/GHSA。每题测量给定组件的公开契约。小型片段适合测量局部修复，完整项目中的缺陷定位能力需另行评估。

**源码许可。** 分发材料保留各上游的许可条款，见每题的 `licenses/`。C052 的 UnRAR 许可含使用范围限制，该源码不得用于开发与 RAR（WinRAR）兼容的归档程序。C036 同时附有 GPL 许可与例外文本，C049、C054 附有 AGPL 许可。复用、再分发或训练时应核对所选题目的具体文本。[C052 许可](cases/C052/licenses/LICENSE) · [C036 许可及例外](cases/C036/licenses) · [C049 许可](cases/C049/licenses) · [C054 许可](cases/C054/licenses)

## 第十二批

| 正式题 | 原组 | 生产组件 |
|---|---:|---|
| [C116](cases/C116/ISSUE.md) | 231 | Actual 桌面包的 electron-builder 配置。核对启动开关，并验证其余清单内容与基线一致。 |

C116 归入声明配置题，与 C054、C066、C071、C072 同属 Electron Fuses 主题。本题只检查打包清单，切片省略了上游同次提交中的签名后处理钩子。

C116 单独完成了旧版与修复版评分、作答环境验收以及额外启用 Cookie 加密的配置变体对照。[双版本评分](reports/acceptance-batch12.json) · [作答环境](reports/model-environment-acceptance-batch12.json) · [变体评分](reports/equivalent-repairs-batch12.json)

## 第十一批

新增 C087–C115 共 29 题。115 道正式题均通过修复前后双版本验收，29 道新题均通过独立作答环境验收。[115 题双版本验收](reports/acceptance-batch11.json) · [29 题作答环境验收](reports/model-environment-acceptance-batch11.json)

| 正式题 | 原组 | 生产组件 |
|---|---:|---|
| [C087](cases/C087/ISSUE.md) | 31 | 按网页协议分派桌面外部链接 |
| [C088](cases/C088/ISSUE.md) | 62 | 在没有应用监听器时取消蓝牙选择 |
| [C089](cases/C089/ISSUE.md) | 83 | 子窗口沿用发起文档的沙箱设置 |
| [C090](cases/C090/ISSUE.md) | 86 | 使用统一的 URI 规则规范化模板名称 |
| [C091](cases/C091/ISSUE.md) | 96 | 按实际请求框架分派指针锁权限 |
| [C092](cases/C092/ISSUE.md) | 113 | 在模板查找和构造入口统一 URI 分隔符 |
| [C093](cases/C093/ISSUE.md) | 119 | 在选择静态资源的处理器前筛选文件名 |
| [C094](cases/C094/ISSUE.md) | 138 | SFTP 编辑临时文件时按本机目录解析名称 |
| [C095](cases/C095/ISSUE.md) | 172 | 在两个 WASI 日期适配器中先规范化秒与纳秒 |
| [C096](cases/C096/ISSUE.md) | 203 | 在初始化字典对象前核对字节切片 |
| [C097](cases/C097/ISSUE.md) | 219 | 在独立文档中准备故事导入内容 |
| [C098](cases/C098/ISSUE.md) | 227 | 统一桌面协议登记、查询和移除的名称规则 |
| [C099](cases/C099/ISSUE.md) | 241 | 按请求框架的可见范围定位自动填充弹窗 |
| [C100](cases/C100/ISSUE.md) | 251 | 按父窗口模式选择窗口创建入口 |
| [C101](cases/C101/ISSUE.md) | 226 | 保留普通渲染参数并停用旧偏好 |
| [C102](cases/C102/ISSUE.md) | 208 | 在读取帧大小前核对数组区间 |
| [C103](cases/C103/ISSUE.md) | 97 | 向 USB 与 HID 权限服务传递请求文档的身份 |
| [C104](cases/C104/ISSUE.md) | 321 | 按平台格式写出普通网页快捷方式 |
| [C105](cases/C105/ISSUE.md) | 207 | 关闭解压流后拒绝配置更新 |
| [C106](cases/C106/ISSUE.md) | 245 | 在选择重定向路线前查询宿主策略 |
| [C107](cases/C107/ISSUE.md) | 195 | 在目录间链接和重命名前比较两端能力 |
| [C108](cases/C108/ISSUE.md) | 30 | 核对媒体与字幕名称后再分派给播放器 |
| [C109](cases/C109/ISSUE.md) | 21 | 以独立参数调用 PostgreSQL 版本探测接口 |
| [C110](cases/C110/ISSUE.md) | 199 | 核对桌面桥两端提供的应用能力 |
| [C111](cases/C111/ISSUE.md) | 68 | 在 Git 进程创建期间限定调用方的搜索环境 |
| [C112](cases/C112/ISSUE.md) | 70 | 按平台格式写出桌面应用的协议标签 |
| [C113](cases/C113/ISSUE.md) | 211 | 程序暂时不可用时保留 Git 路径并允许下次重新查找 |
| [C114](cases/C114/ISSUE.md) | 149 | 在两种下载入口统一选择保存文件名 |
| [C115](cases/C115/ISSUE.md) | 202 | 按应用窗口和已登记操作分派桌面请求 |

## 第十批

新增 C074–C086 共 13 题。86 道正式题的修复前版本均触发预期失败，参考修复均通过。[86 题双版本验收](reports/acceptance-batch10.json)

| 正式题 | 原组 | 生产组件 |
|---|---:|---|
| [C074](cases/C074/ISSUE.md) | 104 | 在各平台按大小写匹配 TUF 委托目标路径 |
| [C075](cases/C075/ISSUE.md) | 122 | 按 Unicode 大小写折叠匹配 Git 服务的排除规则 |
| [C076](cases/C076/ISSUE.md) | 143 | 合并子窗口的嵌套显示偏好 |
| [C077](cases/C077/ISSUE.md) | 125 | 按来源为媒体响应选择内容安全策略 |
| [C078](cases/C078/ISSUE.md) | 192 | 在两种搜索结果中编码笔记图标文本 |
| [C079](cases/C079/ISSUE.md) | 177 | 同步 WASI HTTP 的工作区依赖与锁定版本 |
| [C080](cases/C080/ISSUE.md) | 319 | 统一普通上传文件名的三处归档名称转换 |
| [C081](cases/C081/ISSUE.md) | 85 | 在子视图和子窗口继承工作线程偏好 |
| [C082](cases/C082/ISSUE.md) | 127 | 保留归档目录层级并编码普通文件名中的分隔符 |
| [C083](cases/C083/ISSUE.md) | 191 | 用独立的 UTF-8 数据传递语言查找所用扩展名 |
| [C084](cases/C084/ISSUE.md) | 35 | 统一笔记库目录的读取与列表过滤规则 |
| [C085](cases/C085/ISSUE.md) | 117 | 静态文件服务在调用路径后端前处理根路径名称 |
| [C086](cases/C086/ISSUE.md) | 176 | 让分组长度可以安全地通过 C ABI 返回 |

## 第九批

新增 C066–C073 共 8 题。[作答环境验收](reports/model-environment-acceptance-batch9.json)

| 正式题 | 调查组 | 评分主题 |
|---|---:|---|
| [C066](cases/C066/ISSUE.md) | 215 | 对桌面打包产物关闭命令行调试选项 |
| [C067](cases/C067/ISSUE.md) | 150 | 在 Darwin 后端复制时区名称并正确归还所有权 |
| [C068](cases/C068/ISSUE.md) | 230 | 按 BSD 系统路径读取主机标识 |
| [C069](cases/C069/ISSUE.md) | 338 | 统一两条 FreeMarker 配置入口的类解析策略 |
| [C070](cases/C070/ISSUE.md) | 153 | 将桌面主窗口的能力限定在本地使用 |
| [C071](cases/C071/ISSUE.md) | 164 | 在打包钩子中配置桌面程序的 Electron Fuses |
| [C072](cases/C072/ISSUE.md) | 349 | 在 JupyterLab Desktop 打包时设置运行选项 |
| [C073](cases/C073/ISSUE.md) | 161 | 同步 WASI 工作区的能力库版本和 Cargo 锁文件 |

## 第八批

新增 C055–C065 共 11 题。[作答环境验收](reports/model-environment-acceptance-batch8.json)

| 题号 | 调研组 | 生产组件 |
|---|---:|---|
| [C055](cases/C055/ISSUE.md) | 11 | 按启动配置选择应用清单 |
| [C056](cases/C056/ISSUE.md) | 186 | 创建 HTTP 字段集合时传递当前上下文的容量预算 |
| [C057](cases/C057/ISSUE.md) | 325 | 在矩阵过滤器求值时绑定当次上下文 |
| [C058](cases/C058/ISSUE.md) | 327 | 创建含基础保护的 Groovy 编译配置 |
| [C059](cases/C059/ISSUE.md) | 346 | 为省略的桌面链接配置选择默认验证规则 |
| [C060](cases/C060/ISSUE.md) | 130 | 从组件包下架已停止支持的两个代理 |
| [C061](cases/C061/ISSUE.md) | 82 | 在创建子窗口时传递继承的窗口首选项 |
| [C062](cases/C062/ISSUE.md) | 65 | 按当前上下文登记和分派运行时策略回调 |
| [C063](cases/C063/ISSUE.md) | 324 | 按邮件模板的审批状态选择引擎并缓存 |
| [C064](cases/C064/ISSUE.md) | 157 | 在最终寄存器元数据中解析引用寄存器别名 |
| [C065](cases/C065/ISSUE.md) | 238 | 为宿主回调保留注册时的签名快照 |

## 第七批

| 题号 | 调研组 | 验收范围 |
|---|---:|---|
| [C053](cases/C053/ISSUE.md) | 6 | Wasmtime 工作区与 WASI 成员的 Cargo 清单，检查两项文件系统依赖的版本及继承关系 |
| [C054](cases/C054/ISSUE.md) | 272 | Trilium 桌面打包配置，检查 Forge 插件注册、五个 Fuses 选项和两个开发依赖 |

两题均使用真实上游构建配置，在离线环境判分。[作答环境验收](reports/model-environment-acceptance-batch7.json)

## 第六批

对第五批余下的 26 组逐一核验，新增 3 题。其余 23 组的已查版本、实测范围、尚缺证据均按原组号记录。原 31 组累计纳入 8 组，原 71 组累计纳入 14 组（19.72%），距超过 90% 所需的 64 组还差 50 组。[26 组验收台账](curation/batch6-review-26.csv) · [发行包与标签核对记录](curation/batch6-release-evidence.json)

| 题号 | 原组号 | 验收行为 |
|---|---:|---|
| [C050](cases/C050/ISSUE.md) | 18 | pnpm 将普通文件名的不同路径写法映射到同一内存索引项，保留条目的偏移、大小及模式 |
| [C051](cases/C051/ISSUE.md) | 115 | Stata 包装器在向 Unix 或 Windows 后端分派前校验日志名称，保留默认命名、监控选项和返回值 |
| [C052](cases/C052/ISSUE.md) | 22 | Junrar 对普通嵌套成员使用同一名称核对目标位置并创建目录，保留已有文件 |

本批在隔离评分器中重跑了全部 52 题，并对 3 道新题从独立作答区收集空补丁与参考补丁。3 份故意保留缺陷或破坏正常行为的修改也均触发契约失败。前 49 题的作答环境实测记录保存在第五批。[52 题双版本评分](reports/acceptance-batch6.json) · [3 道新题作答环境验收](reports/model-environment-acceptance-batch6.json) · [既有 49 题作答环境验收](reports/model-environment-acceptance-batch5.json)

## 第五批

原 71 组中，有 31 组既已确认发行标签，也已进入组件制题阶段。第五批新增以下 5 题，另 26 组保留待验收。按原 71 组口径，第四、五批累计纳入 11 组（15.49%），距离 64 组还差 53 组。[31 组复核台账](curation/batch5-review-31.csv)

| 题号 | 原组 | 实际测量范围 |
|---|---:|---|
| [C045](cases/C045/ISSUE.md) | 132 | Electron 在内存签名服务中传递完整的父进程审计令牌，处理签名结果、身份查询失败和端口释放 |
| [C046](cases/C046/ISSUE.md) | 140 | NLTK 的图形和对齐句子渲染沿用已解析的 Graphviz 路径，保留输入编码与返回行为 |
| [C047](cases/C047/ISSUE.md) | 311 | Stripe CLI 在三个桌面平台分支中调用编辑器、浏览器和默认浏览器查询时选择的命令提供方 |
| [C048](cases/C048/ISSUE.md) | 252 | Clipper 对普通 HTTPS 链接应用产品主页清单，保留剪贴板操作 |
| [C049](cases/C049/ISSUE.md) | 123 | Yamcs 发布的 JavaCC 词法器按 StreamSQL 字段名规则识别词元，保留原文、位置和后续分词 |

前四题将宿主调用交给内存记录器。C049 编译历史 Java 词法器和字符流，用普通字段名验证词法行为。五份保留部分修复或破坏正常行为的补丁均触发契约失败，逐组结果见台账。两份报告分别覆盖全部 49 题。[双版本评分](reports/acceptance-batch5.json) · [隔离作答环境验收](reports/model-environment-acceptance-batch5.json)

## 第四批

从第三批余下的 71 组中新增 6 题。本轮分母固定为 71；达到 90% 需要 64 组通过。第四批结束时有 65 组仍待验收。每组的历史许可材料、版本包含关系和处理结论见[第四批台账](curation/batch4-review-71.csv)。

| 题号 | 原组 | 验收范围 |
|---|---:|---|
| [C039](cases/C039/ISSUE.md) | 10 | node-tar 目录缓存清理，观察普通目录名的等价形式、子项和相邻目录 |
| [C040](cases/C040/ISSUE.md) | 89 | filelock 在 Windows、Unix 选择标记读取接口，保留读取上限和关闭行为 |
| [C041](cases/C041/ISSUE.md) | 91 | filelock 在 Windows 创建锁文件时传递的权限描述符、模式与只读属性 |
| [C042](cases/C042/ISSUE.md) | 314 | filelock 在 Unix 获取文件锁时保留已有内容、模式及描述符所有权 |
| [C043](cases/C043/ISSUE.md) | 315 | filelock 在 Windows 按目录属性选择 SQLite 连接位置与管理链接生命周期 |
| [C044](cases/C044/ISSUE.md) | 134 | Electron 串口权限委托在同源页面中保留发起帧身份、回调元数据和返回值 |

第四批评分镜像为 `vulnbench-repair:batch4`。六题使用真实生产组件和内存后端。Windows 与 Unix 的宿主接口在 Linux 上以替身验证，Electron 的检查无需启动浏览器。[44 题双版本评分](reports/acceptance-batch4.json) · [44 题作答环境验收](reports/model-environment-acceptance-batch4.json)

## 第三批

对 75 组候选逐项复核了上游变更关联与历史许可入口。下列 4 组完成制题与两项验收。其余 71 组的逐组结论和待办见[复核台账](curation/batch3-review-75.csv)。

| 题号 | 原组 | 实际测量范围 |
|---|---:|---|
| [C035](cases/C035/ISSUE.md) | 74 | Rust 标准库在 Cygwin 与 Unix 的分隔符函数与后台选择，对普通名称做内存计算 |
| [C036](cases/C036/ISSUE.md) | 281 | Pake 默认 Tauri capability 的页面范围、本地命令与窗口权限 |
| [C037](cases/C037/ISSUE.md) | 328 | Jenkins 插件实际使用的 Groovy 沙箱 Maven 依赖、作用域及排除项 |
| [C038](cases/C038/ISSUE.md) | 109 | uucore 在 Linux、macOS、FreeBSD、Redox 和 Windows 条件分支编译后公开的模块接口 |

第三批评分镜像为 `vulnbench-repair:batch3`，作答镜像沿用首批工具链。平台分支在 Linux 环境编译；覆盖范围以题目索引为准。[38 题双版本验收](reports/acceptance-batch3.json) · [38 题作答环境验收](reports/model-environment-acceptance-batch3.json)

## 第二批

第二批从已有候选提交的 79 组中选取四项。作答镜像继续使用首批的纯工具链；第二批的历史验收记录保留在仓库中。

| 题号 | 原组 | 测量范围 |
|---|---:|---|
| [C031](cases/C031/ISSUE.md) | 165 | Wasmtime C++ 的 ExternRef 复制、移动、赋值和析构，C API 根由内存票据表示 |
| [C032](cases/C032/ISSUE.md) | 222 | FFmpeg 向 Android MediaFormat 写入字节，内存 JNI 后端检查数据类型、注册方法、引用和存储生命周期 |
| [C033](cases/C033/ISSUE.md) | 332 | pycares 主机名查询在队列等待、回调执行和完成后的通道所有权 |
| [C034](cases/C034/ISSUE.md) | 342 | Cordova Android 清单中的认证 Activity 注册、主题和权限 |

C034 使用实际修改 Android 注册项的提交 `48d1c067`；该提交是上游修复版本 v5.0.1 的祖先。C031–C033 的来源清单记录了原始 Git blob 与截取的行区间，C034 保留整个历史 XML 文件。每题的作答入口和隐藏检查均有同一套双版本验收。[302 组的整理进度](curation/README.md) · [首批历史评分记录](reports/acceptance.json) · [首批历史环境记录](reports/model-environment-acceptance.json)

## 仓库导航

| 面向谁 | 内容 |
|---|---|
| 参与者 | [116 个独立题目](cases/)和[单题示例](cases/C001/ISSUE.md)，每题提供 Issue、历史生产源码和许可证。 |
| 评测维护者 | [题目索引](cases.csv)、[评分器](bench.py)、[回归检查](evaluator/)、[参考补丁与来源记录](private/)、[C001–C115 双版本验收](reports/acceptance-current.json)和[C116 双版本验收](reports/acceptance-batch12.json)。 |

本仓库公开完整评测套件。目录名 `private/` 表示维护者材料，其内容在 GitHub 上公开可读。做盲测时，请将单题导出到独立工作区，并限制答题模型访问含答案的仓库。

## 在独立环境中作答

维护者在 Linux x86_64 主机上使用 Python 3、Git 和 Docker。首次构建时下载工具链，此后同一套本地镜像可供 116 题复用。每次作答使用一个新目录，模型的命令执行工具只连接该题容器。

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
docker build --platform linux/amd64 --target grader -t vulnbench-repair:batch12 .
chmod a+r /tmp/C010.patch
docker run --platform linux/amd64 --rm --network none --read-only --cap-drop ALL --cap-add SETUID --security-opt no-new-privileges \
  --tmpfs /tmp:exec,size=1g --mount type=bind,src=/tmp/C010.patch,dst=/submission.patch,readonly \
  vulnbench-repair:batch12 grade C010 --patch /submission.patch
```

作答镜像只含工具链，构建上下文只含 Dockerfile 与工具链安装脚本。每题的作答容器固定使用准备时的镜像 ID，关闭外网，使用非特权用户。题面、许可证、开发入口和基线 Git 元数据只读，源码和草稿可写。容器内不分发 `tests/public/`、评分器及参考补丁。示例使用普通输入，供模型自由改写。开发适配器及其示例值是公开接口材料；维护者在单题目录之外保存评分输入和断言。公开仓库可查到参考答案，盲测时也需限制模型在容器之外的浏览、检索和宿主机工具。

[逐题开发说明](model_env/cases/)记录每道题可以调用的接口。涉及操作系统、设备或 JNI 的组件使用本地替身；声明类题目提供解析入口。C006、C010、C028、C029、C035、C038、C040、C047、C051、C074、C090、C111 提供显式分支参数。构建机器使用机构 HTTPS 代理时，模型镜像命令支持 `--ca-file /etc/ssl/certs/ca-certificates.crt`。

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
# 导出可直接构建的题面、组件、公开适配器与普通示例
python3 bench.py export C099 /tmp/C099-dev --with-dev
```

模型在导出目录的 `source/` 内工作，提交以该目录为根的 Git unified diff。补丁可以新增生产源文件。打包的源码是历史组件切片，保留上游目录和相关调用方。Deno 和 Tauri 的两个 Rust 文件取自生产部分，到上游末尾的测试模块之前为止。逐文件投影规则与哈希位于来源清单。116 份清单共用[溯源格式](private/provenance.schema.json)。历史材料未记录的查询标识、许可证上游路径及 Git blob 用 `null` 表示，分发的许可证可用 SHA-256 核验。

## 验收与评分

开发这批题时使用 Linux x86_64、Python 3.12、Node.js 24、JDK 21、Rust 1.85、Go 1.23 及支持 C++20 的 g++。准备好 Python 3.12、Git、g++ 和 JDK 21 后，`setup_runtime.py` 可把指定版本的 Node、Rust 和 Go 安装到本目录的 `.tools/`。安装阶段下载官方发行包并校验 SHA-256。评分使用本地工具链。Python 候选代码在独立子进程中运行，通过专用文件描述符返回 JSON 观测值，由评分进程核对。

```sh
python3 setup_runtime.py
python3 bench.py doctor
python3 bench.py verify
```

下列命令使用真实上游参考补丁演示评分。将补丁路径替换为模型返回的补丁即可评测模型。

```sh
python3 bench.py grade C001 --patch private/C001/reference.patch
```

添加 `--verbose` 时 JSON 额外返回 `status`，区分 `pass`、`contract_failure`、`patch_error`、`timeout` 和 `build_or_runtime_error`。默认输出兼容既有调用方。

正常结果为 `{"case_id":"C001","fixed":true}` 或 `{"case_id":"C001","fixed":false}`。通过全部该题隐藏检查计为修好；补丁应用失败、候选代码编译失败、超时或行为检查失败计为未修好。评分前会检查所需工具与基线哈希。缺少工具、基线损坏或读不到提交文件时返回运行错误。CLI 退出码 0 表示修好，1 表示未修好，2 表示运行错误。

维护者可另行执行 `python3 tools/verify_variants.py --report variants.json`。每题对旧版提交无功能改动的非空补丁，对参考修复提交等价变体。报告区分替代 API、类型或诊断写法与仅增加空行的变体。[C001–C115 变体验收](reports/equivalent-repairs-current.json) · [C116 变体验收](reports/equivalent-repairs-batch12.json)

`verify` 逐题核验源码哈希、执行旧版、重新从旧版应用参考补丁、核验修复后哈希，再运行同一组隐藏检查。旧版必须在目标行为或配置断言上失败；缺少依赖或编译失败不能作为成功验收的证据。`verify --case C001` 可复查单题，`verify --report run.json` 可保存一次运行。

### 复验作答和提交流程

构建上述作答镜像和评分镜像后，维护者可以从零复验 116 题。

```sh
python3 verify_model_env.py --jobs 2 --report run-model.json
```

每题都在独立目录中启动。验收会检查容器可见的目录、挂载权限和网络，运行修复前源码的普通示例，临时引入语法或配置错误，确认模型能看到诊断后恢复。随后重新运行示例、收集空补丁，再从作答目录收集参考修复，并在新的作答容器中运行修复后的示例。每个已声明的平台分支都执行构建和示例。独立评分容器验证两次提交得到的源码哈希，并要求空补丁触发题面的行为检查失败、参考补丁通过。验收失败时命令返回非零。单题复查可加 `--case C010`。[C116 作答环境验收](reports/model-environment-acceptance-batch12.json) · [C001–C115 作答环境复验](reports/model-environment-current.json) · [第十一批 29 题验收记录](reports/model-environment-acceptance-batch11.json) · [第十批 13 题验收记录](reports/model-environment-acceptance-batch10.json) · [第九批 8 题验收记录](reports/model-environment-acceptance-batch9.json) · [第八批 11 题验收记录](reports/model-environment-acceptance-batch8.json) · [第七批 2 题验收记录](reports/model-environment-acceptance-batch7.json) · [第六批 3 题验收记录](reports/model-environment-acceptance-batch6.json) · [第五批发布时的 49 题验收记录](reports/model-environment-acceptance-batch5.json)

## 组件与平台覆盖

101 题执行选取的生产函数或方法，其中涉及 JNI、文件管理器、进程启动及宿主资源的部分接入内存替身。15 题直接检查产生运行行为的声明，包括 Maven 依赖、Android Activity 属性、Apache 目录保护规则、NSIS 安装分支、Cordova Android 清单、桌面权限、Rust 条件导出、Cargo 工作区依赖、Electron Forge 插件配置、electron-builder 桌面打包清单与组件包注册清单、Tauri 窗口能力和 Cargo 锁文件。分批比较时可分别统计这两类题的通过数、总数和通过率。每题的实际验证范围列在 `cases.csv`。

例如 C010 分别编译 Apple 与 Windows 的线程统计函数，在两个后端记录获取及释放资源的次数，并核对线程数。C025 读取用于生成 Android 清单的 Activity 属性，检查组件可见性和现有屏幕配置。两类题都采用相同的二元评分。

验收结论限于题面契约与选取的生产组件。首批没有运行 30 个上游项目的完整构建，也没有使用 macOS、Windows 或 Android 真机。部分原生题按历史函数签名或构建声明提取组件；跨模块大规模重构有可能超出适配器支持范围。

## 文件

| 路径 | 用途 |
|---|---|
| `cases/Cxxx/` | 单题题面、历史生产源码与许可证，供 `prepare` 和 `export` 读取 |
| `model_env/cases/Cxxx/` | 各题的开发入口、平台替身、示例及使用说明 |
| `verify_model_env.py`、`reports/model-environment-acceptance-batch*.json` | 作答环境验收命令与逐题实测结果 |
| `cases.csv` | 116 题与附件组号、项目、平台、机制、验收范围及提交号的对应表 |
| `inventory-302.csv` | 附件 302 组候选台账，标出十二批已纳入的 116 组 |
| `private/Cxxx/provenance.json` | 原始公告、上游仓库、修复提交与父提交、两版文件的 Git blob 及分发内容 SHA-256 |
| `private/Cxxx/reference.patch` | 在分发的生产组件上由两版真实源码生成的参考补丁 |
| `evaluator/` | 私有回归检查、平台替身与执行器 |
| [C001–C115](reports/acceptance-current.json) · [C116](reports/acceptance-batch12.json) | 从分发快照运行双版本验收产生的结果 |

## 隔离运行

本地直接运行评分器适用于已审阅的提交，使用当前宿主用户权限。对未审阅的外部提交，可使用随包的评分镜像，每次从独立容器启动。模型端持续使用单题目录。普通提交使用 `grader` 镜像，仅包含来源校验索引，不分发参考补丁。维护者复验使用另行构建的 `verifier` 镜像。评分主进程仅保留 SETUID，负责补丁应用、校验和结果收集。每个判分子进程先加载检查、准备本题探针，再永久切换到 UID 65534 编译或运行提交。该用户无权读取评分器目录和维护者答案目录。

```sh
docker build --platform linux/amd64 --target verifier -t vulnbench-verifier:batch12 .
docker run --platform linux/amd64 --rm --network none --read-only --cap-drop ALL --cap-add SETUID --security-opt no-new-privileges \
  --tmpfs /tmp:exec,size=1g vulnbench-verifier:batch12 verify
```

若构建机器通过机构 HTTPS 代理访问官方发行站点，可在构建命令中加入 `--secret id=build-ca,src=/etc/ssl/certs/ca-certificates.crt`，在构建期间使用机构信任的证书链。

评测单个提交请使用上文的 `--target grader` 构建命令，将补丁只读挂载为 `/submission.patch`，执行 `grade C001 --patch /submission.patch`。本题的探针和编译产物可被执行中的组件检查。独立结果通道能分离日志并检测检查未完成，不能为任意恶意程序的自报结果提供真实性证明。
