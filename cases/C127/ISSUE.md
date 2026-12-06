# 收紧 Wails 来源校验器通配符正则以防止域名后缀与边界绕过

## 背景与问题

Wails v2 的来源校验器（`v2/internal/frontend/originvalidator/originValidator.go`）通过 `wildcardPatternToRegex` 将配置的通配符模式转换为正则表达式来匹配请求 `Origin`。旧实现将 `*` 宽泛地展开为 `.*` 并仅使用 `^...$` 锚定，存在多类来源校验绕过：

1. 后缀或局部通配（如 `https://myapp.com*`）可匹配 `https://myapp.com.evil.com` 或 `https://myapp.com@evil.com`。
2. 子域或端口通配符（如 `https://*.example.com`）中的 `.*` 可跨越 `/`、`@`、`:` 等 URI 边界，甚至因 `$` 在含换行符输入上的语义产生绕过。

## 修复要求

1. 在 `wildcardPatternToRegex` 中使用严格整串锚定（`\A` 与 `\z`），并仅当 `*` 占据完整来源组件（左侧为 `://`、`.` 或 `:` 且右侧为 `.`、`:`、`/` 或串尾）时展开为不可跨越组件分隔符（`[^.:/@]+`）的匹配；其余局部通配符按字面字符处理。
2. 保持精确来源匹配、标准子域通配（如 `https://*.example.com`）及端口通配（如 `http://localhost:*`）等合法配置正常工作。
