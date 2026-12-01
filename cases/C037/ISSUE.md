# 更新 Jenkins 插件使用的 Groovy 沙箱依赖

这条历史维护分支需要 groovy-sandbox 1.20 提供的安全修正。请更新插件实际使用的直接依赖，保留 HPI 打包方式，让该库在编译和运行时均可用，并继续排除由宿主提供的 Groovy。

修改 `source/` 中的历史 Maven POM，以该目录为根提交 unified diff。本题评测插件的依赖声明。
