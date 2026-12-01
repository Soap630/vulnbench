# 桌面链接仅转交已配置的产品主页

桌面预加载组件应仅将清单中的完整地址 `https://akashrajpurohit.com` 转交给宿主。其他普通网页和该站点的其他路径均不在清单中。保留剪贴板的读取、写入和清空操作。

修改 `source/preload.js` 并以 `source/` 为根提交 unified diff。链接接口在内存中记录收到的地址。
