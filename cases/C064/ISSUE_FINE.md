# 在 cranelift/codegen/src/machinst/vcode.rs 解析 reftyped_vregs 别名

## 背景与问题

`cranelift/codegen/src/machinst/vcode.rs` 的 `VCodeBuilder::build` 在 `self.collect_operands()` 解析了操作数别名，但未对 `self.vcode.reftyped_vregs` 应用 `self.vcode.vreg_aliases`。传给 `regalloc2` 的引用列表残留旧别名，导致 Wasm 引用栈图错位并引发内存安全漏洞。

## 修复要求

1. 在 `VCodeBuilder::build` 紧接 `collect_operands()` 后遍历 `reftyped_vregs.iter_mut()`，调用 `Self::resolve_vreg_alias_impl(&self.vcode.vreg_aliases, *reg)` 就地解析为规范编号。
2. 处理无别名、多级别名与重复引用：构建后 `VCode::reftype_vregs()` 含目标规范编号、不含旧别名，且排除 `I64` 等非引用寄存器。
3. 保留既有顺序及 `reverse_and_finalize`、`compute_preds_from_succs`、`debug_value_labels.sort_unstable` 步骤。
