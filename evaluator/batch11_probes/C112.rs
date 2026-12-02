include!("result.rs");
mod component {include!("component.rs");}
fn main(){for labels in [&["notes","cal\tendar"][..],&["Chat","茶会"][..],&[][..]]{
    report!("L={}",component::linux(labels));report!("P={}",component::portable(labels));
}}
