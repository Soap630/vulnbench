include!("result.rs");
mod component {include!("component.rs");}
use component::{p2,p3,wall_clock::Datetime,system_clock::Instant};
fn main(){
    for (s,n) in [(12,3),(12,1_250_000_000)]{
        let a=p2::convert(Datetime{seconds:s,nanoseconds:n}).unwrap();report!("{} {} {}",a.0,a.1,a.2);
        let b=p3::convert(Instant{seconds:s as i64,nanoseconds:n}).unwrap();report!("{} {} {}",b.0,b.1,b.2);
    }
    report!("{}", p2::convert(Datetime { seconds: u64::MAX, nanoseconds: 1_000_000_000 }).is_err());
    let limit = p3::convert(Instant { seconds: i64::MIN, nanoseconds: 0 }).unwrap();
    report!("{} {} {}", limit.0, limit.1, limit.2);
    let b=p3::convert(Instant{seconds:-12,nanoseconds:1_250_000_000}).unwrap();report!("{} {} {}",b.0,b.1,b.2);
}
