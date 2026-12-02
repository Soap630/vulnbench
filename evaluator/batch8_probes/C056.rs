include!("result.rs");
include!("component.rs");
fn main() {
    let mut host = Host::with_budget(512);
    let first = host.new().unwrap().0;
    host.ctx.field_size_limit = 3072;
    let second = host.new().unwrap().0;
    report!("{first} {second} {:?}", host.table.budgets);
    host.table.fail = true;
    report!("{}", host.new().err().unwrap_or_default());
    report!("{}", host.table.budgets.len());
}
