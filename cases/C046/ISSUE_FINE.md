# 在 dependencygraph.py 与 translate/api.py 中使用 find_binary 绝对路径执行 dot

## 背景与问题

在 `nltk/parse/dependencygraph.py` 中，`dot2img` 丢弃了 `find_binary("dot")` 的返回值并以裸名 `["dot", ...]` 调用 `subprocess.run`，且捕获 `OSError` 而非 `LookupError`；`nltk/translate/api.py` 的 `AlignedSent._repr_svg_` 也直接调用 `subprocess.Popen(["dot", ...])`。当 `PATH` 含 `.` 时，两者均会执行工作目录伪造的 `./dot`，引发跨平台路径劫持。

## 修复要求

1. 在 `dot2img` 与 `AlignedSent._repr_svg_` 中均先通过 `dot_binary = find_binary("dot")` 解析绝对路径，捕获 `LookupError` 并抛出提示 Graphviz `dot` 不可用的 `Exception`。
2. 分别向 `subprocess.run` 与 `subprocess.Popen` 传入 `[dot_binary, ...]` 而非裸名 `"dot"`。
3. `PATH` 含 `.` 且仅有 `./dot` 时两者均须抛异常且不执行 `./dot`；存在可信 `dot` 时保留原有编码、`-T` 参数与返回值。
