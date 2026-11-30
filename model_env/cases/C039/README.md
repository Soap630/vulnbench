# 桌面应用打包

`manifest` 是历史 package.json。`pack(context, binaries)` 按构建配置加载 afterPack，返回发送给 fuse 写入器的请求。传入的文件名列表模拟打包输出目录。普通示例可在两版源码上运行。

```sh
dev/build
dev/run scratch/Try.cjs
```
