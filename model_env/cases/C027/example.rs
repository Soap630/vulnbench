include!("component.rs");
fn main(){ let mut p=Permission{all:true}; println!("{:?}",p.check_all()); }
