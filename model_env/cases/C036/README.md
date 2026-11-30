# Apple 时区组件

`get_timezone_inner()` 返回时区名称。开发后端提供 `fixture::Mode::{Direct, Convert, Missing}` 三种状态，`fixture::start(mode)` 开始一次新查询。对象与示例数据常驻内存，`fixture::counts()` 依次返回拥有者释放次数、借用名称释放次数和失去拥有者后的访问次数。

```sh
dev/build
dev/run scratch/Try.rs
```
