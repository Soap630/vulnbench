include!("component.rs");
fn main() {
    let mut host = Host::with_budget(512);
    let first = host.new().unwrap().0;
    host.ctx.field_size_limit = 3072;
    let second = host.new().unwrap().0;
    println!("{first} {second} {:?}", host.table.budgets);
    host.table.fail = true;
    println!("{}", host.new().err().unwrap_or_default());
    println!("{}", host.table.budgets.len());
}
