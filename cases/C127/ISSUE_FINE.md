# 收紧 Wails 来源校验器通配符正则以防止域名后缀与边界绕过

## 背景与问题

在 `v2/internal/frontend/originvalidator/originValidator.go` 中，`(*OriginValidator).wildcardPatternToRegex` 将所有 `*` 替换为 `.*` 并以 `^...$` 锚定。这使局部/后缀通配（如 `https://myapp.com*`）可匹配 `https://myapp.com.attacker.com` 或 `https://myapp.com@attacker.com`，且子域通配（如 `https://*.myapp.com`）可跨越 `.`、`:`、`/`、`@` 放行多级子域、userinfo 伪造或尾部路径 `/evil`。

## 修复要求

1. 重构 `wildcardPatternToRegex` 并新增 `isComponentWildcard`：使用 `\A` 与 `\z` 严格锚定整串，以 `regexp.QuoteMeta` 转义非通配字符。
2. 仅当 `*` 占据完整组件（左侧紧邻 `://`、`.` 或 `:`，右侧紧邻 `.`、`:`、`/` 或串尾）时展开为 `[^.:/@]+`，其余局部/后缀 `*` 按字面匹配。
3. 保持精确来源、单级子域通配（`https://*.myapp.com`）与端口通配（`http://localhost:*`）通过 `IsOriginAllowed`，拒绝上述后缀与跨边界绕过。
