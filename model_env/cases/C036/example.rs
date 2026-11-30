include!("component.rs");
fn main() {
    fixture::start(fixture::Mode::Direct);
    println!("{:?}", get_timezone_inner());
}
