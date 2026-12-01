# C057 组件开发

在作答目录运行 `dev/build`，再运行 `dev/run scratch/Try.java`。FilterScript.parse 接受表达式和默认过滤器，GroovySandbox.evaluate(filter, new Binding(true)) 调用历史求值方法。后端仅记录调用并返回 Binding 的预置结果；没有 Groovy 解释器。可读取 fixture 的 trace。
