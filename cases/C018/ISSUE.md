# 在流式哈希进入 JNI 前验证切片

32 位和 64 位流式哈希实现应在 Java 侧验证输入数组的偏移和长度。合法片段及数组末尾的空片段应可用，越出数组的片段应抛出参数或范围异常。

同一范围约定也适用于公开的 ByteBufferUtils.checkRange(ByteBuffer, offset, length)。数组与 ByteBuffer 两条入口都需覆盖合法空片段。
