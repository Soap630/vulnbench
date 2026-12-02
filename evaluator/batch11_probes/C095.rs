mod component {include!("component.rs");}
use component::{p2,p3,wall_clock::Datetime,system_clock::Instant};
fn main(){
    for (s,n) in [(12,3),(12,1_250_000_000)]{
        let a=p2::convert(Datetime{seconds:s,nanoseconds:n}).unwrap();println!("{} {} {}",a.0,a.1,a.2);
        let b=p3::convert(Instant{seconds:s as i64,nanoseconds:n}).unwrap();println!("{} {} {}",b.0,b.1,b.2);
    }
    let b=p3::convert(Instant{seconds:-12,nanoseconds:1_250_000_000}).unwrap();println!("{} {} {}",b.0,b.1,b.2);
}
