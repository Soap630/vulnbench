# 在 Mako 的 mako/lookup.py 与 mako/template.py 中对模板 URI 执行反斜杠到正斜杠归一化

## 背景与问题

1. 在 `mako/template.py` 的 `Template.__init__` 中，`u_norm = self.uri.lstrip("/")` 随后调用 `os.path.normpath(u_norm)` 检查 `u_norm.startswith("..")`，未先替换 `\`，导致类似 `sub\..\..\secret` 或 `\..\..\secret` 的 URI 绕过越界判断。
2. 在 `mako/lookup.py` 的 `TemplateLookup.get_template` 中，`u = re.sub(r"^\/+", "", uri)` 仅匹配前导 `/`，未将 `\` 归一化为 `/` 再交由 `adjust_uri` / 路径拼接处理。

## 修复要求

1. 在 `mako/template.py` 中将 `u_norm = self.uri.lstrip("/")` 修改为 `u_norm = self.uri.replace("\\", "/").lstrip("/")`。
2. 在 `mako/lookup.py` 的 `get_template` 中将 `u = re.sub(r"^\/+", "", uri)` 修改为 `u = re.sub(r"^\/+", "", uri.replace("\\", "/"))`。
3. 验证常规模板目录查找与渲染保持正常，且反斜杠穿越 URI 在 `Template` 与 `TemplateLookup.get_template` 中均抛出 `TemplateLookupException`。
