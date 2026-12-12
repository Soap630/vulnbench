# 加固 ArcadeDB GraalVM 多语言脚本引擎的 HostAccess 反射沙箱与管理员权限校验

## 背景与问题

1. 在 `engine/src/main/java/com/arcadedb/query/polyglot/GraalPolyglotEngine.java` 中，`Context.newBuilder()` 直接配置了 `.allowHostAccess(HostAccess.ALL)`。脚本虽受 `allowHostClassLookup` 限制无法直接 `Java.type('java.lang.Runtime')`，但仍可通过已绑定对象调用 `database.getClass().getClassLoader().loadClass('java.lang.Runtime')` 等反射链逃逸出 `allowedPackages` 白名单。
2. 在 `engine/src/main/java/com/arcadedb/query/polyglot/PolyglotQueryEngine.java` 中，`command(...)`、`registerFunctions(...)` 与 `analyze(...)` 未调用 `database.checkPermissionsOnDatabase(SecurityDatabaseUser.DATABASE_ACCESS.UPDATE_SECURITY)`，只读角色即可执行脚本。

## 修复要求

1. 在 `GraalPolyglotEngine.java` 中基于 `HostAccess.newBuilder(HostAccess.ALL)` 构造沙箱策略，显式 `denyAccess` 禁止 `Class.class`、`ClassLoader.class`、`java.lang.reflect.AccessibleObject.class` 与 `java.lang.reflect.Member.class`，并传入 `.allowHostAccess(...)`。
2. 在 `PolyglotQueryEngine.java` 的 `command`、`registerFunctions` 与 `analyze` 入口校验数据库 `UPDATE_SECURITY` 权限。
3. 保持合法多语言脚本求值以及调用已绑定 `database` 对象常规非反射公开方法的功能正常。
