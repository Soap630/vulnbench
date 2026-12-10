# 为 .htaccess 与 webserver-configs/htaccess.txt 安全重写规则添加 NC 标志

## 背景与问题

`.htaccess` 与 `webserver-configs/htaccess.txt` 的 `## Begin - Security` 至 `## End - Security` 区块中，禁止直接访问内部目录、敏感用户目录、元数据文件与受限扩展名的 Apache `RewriteRule` 仅配置 `[F]` 而缺少 `NC` 标志。在大小写不敏感文件系统上，`USER/ACCOUNTS/admin.yaml`、`.GIT/config`、`COMPOSER.JSON` 等变体可绕过拦截。

## 修复要求

1. 在 `.htaccess` 安全区块中，将拦截内部目录（`.git|cache|bin|logs|backup|webserver-configs|tests`）、`user/(accounts|config|data|env)`、`system|vendor` 与 `user` 受限扩展名、`.md` 及根目录元数据文件的 `RewriteRule` 从 `[F]` 改为 `[F,NC]`。
2. 同步将 `webserver-configs/htaccess.txt` 安全区块中对应各条拦截规则（含 `user/(accounts|config|env)` 及带媒体 `RewriteCond` 的 `user/data/` 规则）从 `[F]` 改为 `[F,NC]`。
3. 保持公开 CSS、图片及 `htaccess.txt` 中 `user/data/` 公开媒体正常放行，且 Grav CLI 正常运行。
