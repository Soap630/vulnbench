# 对 Algernon 权限中间件的路径前缀校验执行大小写无关匹配

## 背景与问题

Algernon 内置的四个权限后端（`vendor/github.com/xyproto/permissionbolt/v2/permissionbolt.go`、`vendor/github.com/xyproto/permissions/permissions.go`、`vendor/github.com/xyproto/permissionsql/v2/permissionsql.go`、`vendor/github.com/xyproto/permissionsqlite_noc/permissionsqlite.go`）在 `(*Permissions).Rejected` 中均用区分大小写的 `strings.HasPrefix(path, prefix)` 比对 `adminPathPrefixes`、`userPathPrefixes` 与 `publicPathPrefixes`，导致 `/Admin/panel`、`/USER/data` 等变体绕过拦截。

## 修复要求

1. 在上述四个文件的 `(*Permissions).Rejected` 中先计算 `lowerPath := strings.ToLower(path)`，并对三类前缀均用 `strings.HasPrefix(lowerPath, strings.ToLower(prefix))` 匹配。
2. 保持 `rootIsPublic`、公开路径放行及常规小写受保护路径拦截不变。
