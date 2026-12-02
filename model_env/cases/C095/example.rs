mod component {include!("component.rs");}
fn main(){let t=component::wall_clock::Datetime{seconds:12,nanoseconds:5};println!("{:?}",component::p2::convert(t));}
