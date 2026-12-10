# 在 src/pycares/__init__.py 中通过句柄到 Channel 的映射修复异步查询关闭竞态

## 背景与问题

`src/pycares/__init__.py` 原先仅用 `_global_set` 存 CFFI 回调句柄，未持有对所属 `Channel` 的强引用且在 `_host_cb()` 入口即移除句柄；同时 `Channel.gethostbyname()` 未检查 `self._channel is None`。通道提前被 GC 或销毁会引发底层句柄释放后使用。

## 修复要求

1. 用 `_handle_to_channel: Dict[Any, "Channel"] = {}` 替代 `_global_set`。
2. 新增 `Channel._create_callback_handle(self, callback_data)`：`self._channel is None` 时抛 `RuntimeError`，否则创建 `_ffi.new_handle(callback_data)` 并记录 `_handle_to_channel[userdata] = self`。
3. `Channel.gethostbyname()` 保留非可调用回调的 `TypeError` 检查，改用 `_create_callback_handle(callback)` 创建句柄传入 `_lib.ares_gethostbyname`。
4. `_host_cb()` 入口校验 `_ffi is None or arg not in _handle_to_channel` 则返回，待 `callback(result, status)` 返回后再 `_handle_to_channel.pop(arg, None)`，确保在途查询保持 `Channel` 存活且正常查询/取消回调不变。
