mod component {include!("component.rs");}
fn main() {
    println!("{}", component::command(std::path::Path::new("Notes"), "Meeting.txt").display());
}
