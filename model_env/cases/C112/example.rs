mod component { include!("component.rs"); }

fn main() {
    println!("{}", component::portable(&["contacts", "meetings"]));
}
