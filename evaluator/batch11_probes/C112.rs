mod component {include!("component.rs");}
fn main(){for labels in [&["notes","cal\tendar"][..],&["Chat","茶会"][..],&[][..]]{
    println!("L={}",component::linux(labels));println!("P={}",component::portable(labels));
}}
