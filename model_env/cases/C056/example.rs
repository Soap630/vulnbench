include!("component.rs");
fn main() {
    let mut host = Host::with_budget(512);
    println!("resource {}: {:?}", host.new().unwrap().0, host.table.budgets);
}
