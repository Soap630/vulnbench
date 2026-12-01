include!("component.rs");
fn main() {
    let code = builder(vec![4, 9], &[(4, 6)], VCodeBuildDirection::Forward).build();
    println!("{:?}", code.reftyped_vregs);
}
