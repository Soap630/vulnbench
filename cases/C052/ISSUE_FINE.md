# 在 LocalFolderExtractor.java 中统一正反斜杠路径规范化以阻断目录穿越

## 背景与问题

在 `src/main/java/com/github/junrar/LocalFolderExtractor.java` 中，`createFile(FileHeader, File)` 直接以原始 `fh.getFileName()` 构造 `File` 并做 `getCanonicalPath()` 目录前缀校验，而 `makeFile(File, String)` 用 `name.split("\\\\")` 建目录。在 Linux 等 POSIX 系统上 `\` 不被 `File` 视为分隔符，致使 `..\..\escaped.txt` 绕过校验并在目标目录外创建文件。

## 修复要求

1. 新增路径分隔符规范化方法（如 `invariantSeparatorsPathString(String)`），将 `\` 统一替换为 `/`。
2. 在 `createFile` 中先规范化 `fh.getFileName()` 再执行 `getCanonicalPath()` 边界校验，确保 `..\..\escaped.txt` 被拒绝并抛出 `IllegalStateException`（或 `IOException`），不在目标目录外写文件。
3. 将 `makeFile` 的目录拆分改为按 `"/"` 分隔，使 `nested/sub/ok.txt` 与 `win\sub\ok2.txt` 均正确落于目标目录内，保留单层与已存在文件行为。
