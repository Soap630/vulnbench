include!("component.rs");
fn main() {
    for dir in [VCodeBuildDirection::Forward, VCodeBuildDirection::Backward] {
        let output = builder(vec![1, 4, 9, 1], &[(1,4),(4,8)], dir).build();
        println!("{:?} {:?} {:?}", output.reftyped_vregs, output.debug_value_labels, output.stages);
    }
    println!("{:?}", builder(vec![], &[], VCodeBuildDirection::Forward).build().reftyped_vregs);
}
