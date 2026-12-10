# 在 StreamSqlParserTokenManager.java 中限制双引号标识符字符集与非空约束

## 背景与问题

在 `yamcs-core/src/main/java/org/yamcs/yarch/streamsql/StreamSqlParserTokenManager.java` 中，`jjMoveNfa_0`（状态 `25`/`26`/`27`）匹配 `StreamSqlParserConstants.S_DOUBLE_QUOTED_IDENTIFIER` 时允许空引号 `""` 及 `/`、空格、`;`、非 ASCII 字符。该标识符流入 StreamSQL 到 Java 的代码生成链路，存在代码注入与路径穿越风险。

## 修复要求

1. 修改 `jjMoveNfa_0` 对应状态转移与位掩码，强制引号内非空（拒绝 `""`），仅允许 ASCII 字母、数字及 `$`、`_`、`#`、`.`，移除非 ASCII 及其他字符的放行分支。
2. 对 `"telemetry_table1"`、`"my.table_2"` 等合法输入继续产出 `S_DOUBLE_QUOTED_IDENTIFIER` 并保留原文 `image` 与位置。
3. 对 `"../../etc/passwd"`、`"bad table;drop"`、`""` 拒绝识别为单个双引号标识符（抛 `TokenMgrError` 或分词失败），不影响未加引号字段名。
