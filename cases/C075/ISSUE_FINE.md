# 在 jupyterlab_git/handlers.py 的 GitHandler.prepare 中按大小写折叠匹配排除路径

## 背景与问题

在 `packages/jupyterlab/jupyterlab_git/handlers.py` 中，`GitHandler.prepare` 使用 `fnmatch.fnmatchcase(path, excluded_path)` 校验 `self.git.excluded_paths`。由于未做大小写折叠，在跨平台大小写不敏感文件系统或 Unicode 等价大小写场景（如 `SECRET`/`secret`、`STRASSE`/`straße`）下可绕过路径排除控制。

## 修复要求

1. 将 `GitHandler.prepare` 中的 `fnmatch.fnmatchcase(path, excluded_path)` 改为 `fnmatch.fnmatchcase(path.casefold(), excluded_path.casefold())`。
2. 确保精确匹配、ASCII 混合大小写（如 `repo/SECRET/token.txt` 匹配 `*/secret/*`）及 Unicode 大小写折叠路径（如 `repo/STRASSE/key.pem` 匹配 `*/straße/*`）均抛出 `tornado.web.HTTPError(404)`。
3. 保留非排除路径正常放行，以及 `path is None` 时沿用父类 `prepare()` 的流程。
