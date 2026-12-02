mod component { include!("component.rs"); }
use component::{Directory, finish};

fn main() {
    let source = Directory::new(1, 2);
    let destination = Directory::new(1, 2);
    println!("{:?}", finish(source.rename_at("Draft".into(), &destination, "Final".into())));
}
