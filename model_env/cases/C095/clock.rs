#[derive(Debug, PartialEq)] pub enum ErrorCode {Overflow}
pub mod wall_clock {pub struct Datetime {pub seconds:u64,pub nanoseconds:u32}}
pub mod system_clock {pub struct Instant {pub seconds:i64,pub nanoseconds:u32}}
pub mod core {pub mod time {
    #[derive(Debug,Clone,Copy)] pub struct Duration(pub u64,pub u32);
    impl Duration {pub fn new(s:u64,n:u32)->Self{Self(s,n)}}
}}
pub mod std {pub mod time {
    use super::super::core::time::Duration;
    #[derive(Debug,Clone,Copy)] pub struct SystemTime(pub i32,pub u64,pub u32);
    impl SystemTime {
        pub const UNIX_EPOCH:Self=Self(0,0,0);
        pub fn checked_add(&self,d:Duration)->Option<Self>{Some(Self(1,d.0,d.1))}
        pub fn checked_sub(&self,d:Duration)->Option<Self>{Some(Self(-1,d.0,d.1))}
    }
}}
