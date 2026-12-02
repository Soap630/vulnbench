include!("result.rs");
include!("component.rs");
fn main() {
    for mode in [Mode::Direct, Mode::Converted, Mode::NoZone, Mode::NoName, Mode::Incomplete, Mode::Empty] {
        let (name, events) = observe(mode);
        report!("{}|{}", name.as_deref().unwrap_or("none"), events.join(","));
    }
}
