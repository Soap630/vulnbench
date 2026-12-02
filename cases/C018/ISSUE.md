# 在流式哈希进入 JNI 前验证切片

32 位和 64 位流式哈希实现应在 Java 侧验证输入数组的偏移和长度。合法片段及数组末尾的空片段应可用，越出数组的片段应抛出参数或范围异常。

## 工程与提交

修改 `source/` 下的历史源码，以该目录为根提交 unified diff。保留已有的公开接口和合法调用行为。

本题工作区是生产组件摘录。评测环境为 JDK 21，编译实际 Java 类并用计数器替代 JNI。

同一范围约定也适用于公开的 ByteBufferUtils.checkRange(ByteBuffer, offset, length)。数组与 ByteBuffer 两条入口都需覆盖合法空片段。
