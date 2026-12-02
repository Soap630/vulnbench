include!("result.rs");
mod component {include!("component.rs");}
use component::{Directory,PathFlags,finish};
fn main(){
    for (a,b,c,d) in [(1,2,1,2),(1,2,1,3),(3,2,1,2),(1,2,0,2)] {
        let source=Directory::new(a,b); let target=Directory::new(c,d);
        report!("{:?}", finish(source.link_at(PathFlags(0),"Notes".into(),&target,"Agenda".into())));
        report!("{:?}", finish(source.rename_at("Notes".into(),&target,"Agenda".into())));
    }
}
