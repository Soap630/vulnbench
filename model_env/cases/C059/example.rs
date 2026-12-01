include!("component.rs");
fn main() {
    let setting = config::ShellAllowlistOpen::default();
    println!("{:?}", open_scope(&setting).open);
}
