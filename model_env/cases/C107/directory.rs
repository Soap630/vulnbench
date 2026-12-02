use std::sync::Arc;
use std::future::Future;
use std::task::{Context, Poll, Waker};
#[derive(Clone,Copy,PartialEq)] pub struct DirPerms(pub u8);
impl DirPerms {
    const MUTATE:Self=Self(1);
    fn contains(self,other:Self)->bool { self.0 & other.0 == other.0 }
}
#[derive(Clone,Copy)] pub struct PathFlags(pub u8);
impl PathFlags {
    const SYMLINK_FOLLOW:Self=Self(1);
    fn contains(self,other:Self)->bool { self.0 & other.0 == other.0 }
}
#[derive(Debug)] pub enum ErrorCode {NotPermitted,Invalid}
pub struct Backend;
impl Backend {
    fn hard_link(&self,_old:&str,_dir:&Backend,_new:&str)->Result<(),ErrorCode>{ Ok(()) }
    fn rename(&self,_old:&str,_dir:&Backend,_new:&str)->Result<(),ErrorCode>{ Ok(()) }
}
pub fn finish<F:Future>(future:F)->F::Output {
    let mut future=Box::pin(future);
    match future.as_mut().poll(&mut Context::from_waker(Waker::noop())){
        Poll::Ready(result)=>result,
        Poll::Pending=>panic!("fixture backend unexpectedly suspended")
    }
}
pub struct Directory {pub perms:DirPerms,pub file_perms:u8,dir:Arc<Backend>}
impl Directory {
    pub fn new(dir:u8,file:u8)->Self {Self{perms:DirPerms(dir),file_perms:file,dir:Arc::new(Backend)}}
    async fn run_blocking<F>(&self,f:F)->Result<(),ErrorCode> where F:FnOnce(&Backend)->Result<(),ErrorCode>{f(&self.dir)}
