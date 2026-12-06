# 对 Algernon 权限中间件的路径前缀校验执行大小写无关匹配

## 背景与问题

Algernon 通过 `permissions` / `permissionbolt` / `permissionsql` / `permissionsqlite_noc` 中间件的 `Rejected` 方法检查 HTTP 请求路径是否命中 `adminPathPrefixes` 或 `userPathPrefixes`。当前实现使用区分大小写的 `strings.HasPrefix(path, prefix)`，在大小写不敏感路由或文件系统场景下，未认证请求访问 `/Admin/...` 或 `/USER/...` 会绕过 `/admin`、`/user` 的权限拦截。

## 修复要求

1. 在各权限后端的 `Rejected` 方法中，将请求路径与配置前缀统一转为小写后再做前缀匹配。
2. 保持公开路径（含 `rootIsPublic` 时的 `/`）、已授权管理员/用户访问以及普通非受限路径的行为不变。
