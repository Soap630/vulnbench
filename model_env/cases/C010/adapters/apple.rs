
use std::{cell::RefCell, mem, ptr, process, num::NonZeroUsize};
thread_local! {static EVENTS: RefCell<Vec<&'static str>> = RefCell::new(Vec::new());}
fn record(event:&'static str){EVENTS.with(|v|v.borrow_mut().push(event));}

type thread_act_array_t=*mut u32; type mach_msg_type_number_t=u32; type mach_port_t=u32;
type mach_vm_address_t=u64; type mach_vm_size_t=u64;
const KERN_SUCCESS:i32=0;
fn mach_task_self()->u32{1}
fn task_threads(_:u32,_:*mut *mut u32,count:*mut u32)->i32{
    record("enumerate");
    unsafe{*count=3;}
    KERN_SUCCESS
}
fn mach_vm_deallocate(_:u32,_:u64,_:u64)->i32{record("deallocate");0}
