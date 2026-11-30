
use std::{cell::RefCell, mem, ptr, process, num::NonZeroUsize};
thread_local! {static EVENTS: RefCell<Vec<&'static str>> = RefCell::new(Vec::new());}
fn record(event:&'static str){EVENTS.with(|v|v.borrow_mut().push(event));}

#[derive(Default)] struct THREADENTRY32 {dwSize:u32, th32OwnerProcessID:u32}
#[derive(Copy,Clone)] struct Handle;
impl Handle {fn is_invalid(self)->bool {false}}
struct Offset;
impl Offset {fn get_byte_offset(&self)->usize {0}}
macro_rules! offset_of {($($field:tt)*)=>{Offset};}
const TH32CS_SNAPTHREAD:u32=0;
thread_local! {static INDEX: std::cell::Cell<u8> = std::cell::Cell::new(0);}
fn CreateToolhelp32Snapshot(_:u32,_:u32)->Result<Handle,()> {record("snapshot"); Ok(Handle)}
fn Thread32First(_:Handle,_:*mut THREADENTRY32)->Result<(),()> {INDEX.with(|n|n.set(0));Ok(())}
fn Thread32Next(_:Handle,entry:*mut THREADENTRY32)->Result<(),()> {
    let n=INDEX.with(|n|n.replace(1));
    if n!=0{return Err(())}
    unsafe {(*entry).th32OwnerProcessID=process::id();}
    Ok(())
}
fn CloseHandle(_:Handle)->Result<(),()> {record("close");Ok(())}
