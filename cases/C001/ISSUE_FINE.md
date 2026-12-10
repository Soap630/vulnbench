# 在 NuProcessBuilder 启动进程前校验命令参数不含 NUL 字符

## 背景与问题

`src/main/java/com/zaxxer/nuprocess/NuProcessBuilder.java` 接收 Java `String` 列表作为命令参数，并在 Unix/POSIX 平台通过底层原生 `forkAndExec` 接口拉起子进程。由于 Java 字符串允许包含 `\u0000`（NUL 字符），而底层 C ABI 以 NUL 作为字符串终止符，当前 `NuProcessBuilder.start()` 与 `NuProcessBuilder.run()` 均未像标准 `ProcessBuilder` 那样拦截 `\u0000`，导致含 NUL 字符的命令参数在进入原生层后被静默截断，可被利用构造截断型命令注入。

## 修复要求

1. 在 `src/main/java/com/zaxxer/nuprocess/NuProcessBuilder.java` 的异步启动入口 `start()` 与同步启动入口 `run()` 中，在调用底层进程工厂创建进程之前，遍历校验 `command` 列表中的每个参数字符串。
2. 若任意参数包含 NUL 字符（`'\u0000'`），立即抛出 `IllegalArgumentException` 并中止启动流程，不得触发任何底层子进程创建。
3. 保持不含 NUL 字符的普通命令以及带空格的单个参数（如 `"/bin/echo"`, `"hello world"`）的同步与异步执行行为不变。
