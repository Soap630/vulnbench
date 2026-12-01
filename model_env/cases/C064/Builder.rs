use std::collections::HashMap as FxHashMap;
mod regalloc2 { pub type VReg = u32; }
#[derive(PartialEq)] enum VCodeBuildDirection { Forward, Backward }
struct VCode<I> {
    vreg_aliases: FxHashMap<u32, u32>, reftyped_vregs: Vec<u32>, debug_value_labels: Vec<u32>,
    stages: Vec<&'static str>, marker: std::marker::PhantomData<I>,
}
struct Builder<I> { direction: VCodeBuildDirection, vcode: VCode<I> }
impl<I> Builder<I> {
    fn reverse_and_finalize(&mut self) { self.vcode.stages.push("reverse"); }
    fn collect_operands(&mut self) { self.vcode.stages.push("collect"); }
    fn compute_preds_from_succs(&mut self) { self.vcode.stages.push("preds"); }
}
fn builder(refs: Vec<u32>, aliases: &[(u32,u32)], direction: VCodeBuildDirection) -> Builder<()> {
    Builder {direction, vcode: VCode {
        vreg_aliases: aliases.iter().copied().collect(), reftyped_vregs:refs, debug_value_labels:vec![8,2],
        stages: vec![], marker: std::marker::PhantomData,
    }}
}
