# 加固 ExifTool 任务参数与标签名校验以阻止换行符和选项注入

## 背景与问题

在 `exiftool-vendored.js` 与 ExifTool `-stay_open True -@ -` 通道边界中，参数以换行分隔。`src/BinaryExtractionTask.ts`、`src/BinaryToBufferTask.ts`、`src/ReadTask.ts`、`src/WriteTask.ts`、`src/ExifTool.ts` 未校验标签名即拼接 `-<tag>`，且 `src/ExifToolTask.ts` 的 `renderCommand` 未检查控制字符，可借 `\r`/`\n`/`\0` 注入额外选项。

## 修复要求

1. 新增 `src/TagNameValidation.ts` 导出 `validateTagName`，按白名单正则校验标签名（允许字母数字及 `:_ -*?+#`，首字符禁止 `-`），非法抛出 `Error`。
2. 在上述任务类的 `for`（含 `numericTags`）及 `ExifTool.deleteAllTags`（`retain`）中调用 `validateTagName`。
3. 在 `ExifToolTask.renderCommand` 中拒绝含 `\r`/`\n`/`\0` 的参数并抛 `Error`，保持正常参数渲染（`-execute\n` 结尾）不变。
