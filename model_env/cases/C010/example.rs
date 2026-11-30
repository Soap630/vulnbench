include!("component.rs");
fn main() {
    println!("threads: {:?}", thread_amount());
    EVENTS.with(|events| println!("events: {:?}", events.borrow()));
}
