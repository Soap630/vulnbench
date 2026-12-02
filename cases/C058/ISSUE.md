# 创建含基础保护的 Groovy 编译配置

使 createSecureCompilerConfiguration 每次返回独立配置。基础配置安装 RejectASTTransformsCustomizer，并登记禁用的全局转换 GrabAnnotationTransformation。安全配置在此基础上另外安装 SandboxTransformer，保留独立可调用的基础配置工厂。

编译两个历史配置工厂，对内存编译器记录注册顺序、禁用集合和配置独立性。修改 `source/` 中的生产组件，以该目录为根提交 unified diff。

调用方使用静态无参入口 createBaseCompilerConfiguration() 获取基础配置，使用 createSecureCompilerConfiguration() 获取安全配置。
