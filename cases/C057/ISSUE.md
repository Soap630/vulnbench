# 在矩阵过滤器求值时绑定当次上下文

解析非空表达式时保存文本，求值时用本次 Binding、安全类加载器和编译配置创建 shell，再将 shell、原文本和白名单一起交给 GroovySandbox.run。保留空白表达式的默认过滤器、布尔返回与拒绝回调，更新生产 POM 以使用历史维护线支持该调用约定的 script-security 1.54。

运行历史 parse、evaluate 与声明。内存后端记录普通表达式的生命周期，不解释 Groovy。修改 `source/` 中的生产组件，以该目录为根提交 unified diff。
