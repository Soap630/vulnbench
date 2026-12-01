include!("component.rs");

fn main() {
    let labels: Vec<_> = b"albums/May/notes".split(|&b| is_sep_byte(b)).collect();
    println!("{} components, preferred separator {}", labels.len(), MAIN_SEP);
}
