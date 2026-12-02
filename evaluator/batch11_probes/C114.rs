include!("result.rs");
mod component {include!("component.rs");}
use std::path::Path;
fn main() {
    let root=Path::new("Downloads");
    for name in ["Agenda.txt",r"Meeting\Notes.txt","Reports/Q1.pdf","  Plan  ",""] {
        report!("{}",component::command(root,name).display());
    }
    for (name,url) in [(r"Meeting\Notes.txt","/Files/Event"),("","/Files/Agenda"),("","/")] {
        report!("{}",component::window(root,Path::new(name),url).display());
    }
}
