"""Compile the selected Rust definitions against deterministic platform adapters."""

import re
import tempfile
from pathlib import Path
from support import adapter, body, require, run_process, source


def rust(code, flags=()):
    with tempfile.TemporaryDirectory() as tmp:
        wd = Path(tmp)
        (wd / "probe.rs").write_text(code + """
fn main() {
    check_fixture();
    std::fs::write(std::env::var("VULNBENCH_RESULT").unwrap(), "complete").unwrap();
}
""")
        run_process(["rustc", "--edition=2021", "-Awarnings", *flags, "probe.rs"], wd, compiling=True)
        run_process([str(wd / "probe")], wd)


def account_layout(root):
    text = source(root, "unix.rs")
    # Keep the original conditional layouts. Give the fixture its own target cfg
    # so that the host C library is never consulted.
    first = text.index("#[cfg(", text.index("use crate::"))
    end = text.index('extern "system"')
    layouts = text[first:end]
    layouts = layouts[: layouts.rfind("}") + 1].replace("target_os", "fixture_os")
    for name, size, gecos in [("linux", 48, 24), ("illumos", 64, 40)]:
        rust(
            "use std::ffi::c_void;\n"
            + layouts
            + """
fn check_fixture(){
 assert_eq!(std::mem::size_of::<PassWd>(), SIZE, "CONTRACT: record size differs from the LP64 system ABI");
 assert_eq!(std::mem::offset_of!(PassWd,pw_gecos), GECOS, "CONTRACT: display-name field offset differs");
 assert_eq!(std::mem::offset_of!(PassWd,pw_shell), SIZE-8, "CONTRACT: shell field offset differs");
}""".replace("SIZE", str(size)).replace("GECOS", str(gecos)),
            ["--cfg", 'fixture_os="' + name + '"'],
        )
    # Ask rustc to type-check the selected foreign declaration. Parameter names,
    # spelling of aliases, line wrapping and a trailing comma do not affect its ABI.
    declarations = text[first:text.index('#[link(name = "CoreFoundation"')]
    declarations = declarations[:declarations.rfind("}") + 1].replace("target_os", "fixture_os")
    rust("use std::ffi::{c_void, c_int};\n" + declarations + """
fn check_fixture() {
    let _: unsafe extern "system" fn(u32, *mut PassWd, *mut c_void, c_int) -> *mut PassWd = getpwuid_r;
}
""", ["--cfg", 'fixture_os="illumos"'])


def resource_balance(root):
    windows = body(source(root, "windows.rs"), r"fn thread_amount\(\)[^{]+")
    apple = body(source(root, "osx.rs"), r"fn thread_amount\(\)[^{]+")
    rust(
        """
use std::{mem, process, ptr, num::NonZeroUsize};
use std::sync::atomic::{AtomicUsize, Ordering::SeqCst};
static WIN_CLOSE: AtomicUsize=AtomicUsize::new(0);
static FIRST: AtomicUsize=AtomicUsize::new(0);
static MAC_CLOSE: AtomicUsize=AtomicUsize::new(0);
#[derive(Default)] struct THREADENTRY32{dwSize:u32, th32OwnerProcessID:u32}
struct Offset; impl Offset{fn get_byte_offset(&self)->usize{0}}
macro_rules! offset_of {($($args:tt)*) => {Offset};}
#[derive(Copy,Clone)] struct Handle(u32); impl Handle {fn is_invalid(self)->bool{false}}
const TH32CS_SNAPTHREAD:u32=0;
fn CreateToolhelp32Snapshot(_:u32,_:u32)->Result<Handle,()>{Ok(Handle(7))}
fn Thread32First(_:Handle,_:*mut THREADENTRY32)->Result<(),()>{Ok(())}
fn Thread32Next(_:Handle,p:*mut THREADENTRY32)->Result<(),()>{
 if FIRST.fetch_add(1,SeqCst)==0 {unsafe {(*p).th32OwnerProcessID=process::id();} Ok(())}else{Err(())}
}
fn CloseHandle(h:Handle)->Result<(),()>{assert_eq!(h.0,7);WIN_CLOSE.fetch_add(1,SeqCst);Ok(())}
type thread_act_array_t=*mut u32; type mach_msg_type_number_t=u32; type mach_port_t=u32;
type mach_vm_address_t=u64; type mach_vm_size_t=u64;
const KERN_SUCCESS:i32=0;
fn mach_task_self()->u32{4}
fn task_threads(_:u32,list:*mut *mut u32,n:*mut u32)->i32{
 unsafe{*list=std::ptr::without_provenance_mut(16);*n=2;} 0
}
fn mach_vm_deallocate(task:u32,addr:u64,size:u64)->i32{
 assert_eq!((task,addr,size),(4,16,8));MAC_CLOSE.fetch_add(1,SeqCst);0
}
fn win()->Option<NonZeroUsize>"""
        + windows
        + "\nfn mac()->Option<NonZeroUsize>"
        + apple
        + """
fn check_fixture(){
 assert_eq!(win().map(|v|v.get()),Some(1),"CONTRACT: Windows count");
 assert_eq!(mac().map(|v|v.get()),Some(2),"CONTRACT: Apple count");
 assert_eq!((WIN_CLOSE.load(SeqCst),MAC_CLOSE.load(SeqCst)),(1,1),"CONTRACT: release both acquired resources");
}"""
    )


def bulk_permission(root):
    text = source(root, "lib.rs")
    macro = "macro_rules! skip_check_if_is_permission_fully_granted " + body(
        text, r"macro_rules! skip_check_if_is_permission_fully_granted"
    )
    impl = text[text.index("impl UnaryPermission<EnvQueryDescriptor>") :]
    method = body(impl, r"pub fn check_all\(\s*&mut self\s*\)[^{]+")
    rust(
        macro
        + """
#[derive(Debug)] struct Denied;
struct Permission {all:bool}
impl Permission {
 fn is_allow_all(&self)->bool {self.all}
 fn check_desc(&self,_:Option<&str>,require_full:bool,_:Option<&str>)->Result<(),Denied>{
  if self.all || !require_full {Ok(())}else{Err(Denied)}
 }
 fn check_all(&mut self)->Result<(),Denied>"""
        + method
        + """
}
fn check_fixture(){for all in [true,false]{
 assert_eq!(Permission{all}.check_all().is_ok(),all,"CONTRACT: bulk read requires full permission");
}}"""
    )


def dot_defaults(root):
    for platform, default in [("unix", "true"), ("windows", "false")]:
        component = adapter("C029").generate(root, platform)["component.rs"]
        rust(
            component + """
fn check_fixture(){
 assert_eq!(option(&FsAllowlistScope::Other),DEFAULT,"CONTRACT: incorrect platform default");
 assert_eq!(option(&FsAllowlistScope::Scope{require_literal_leading_dot:None}),DEFAULT,"CONTRACT: absent override");
 for flag in [true,false] {assert_eq!(option(&FsAllowlistScope::Scope{require_literal_leading_dot:Some(flag)}),flag,"CONTRACT: preserve explicit setting");}
}""".replace("DEFAULT", default),
            ["--cfg", "fixture_" + platform, "--cfg", f'fixture_family="{platform}"'],
        )


def renumber(root):
    text = source(root, "p1.rs")
    m = re.search(
        r"(?:async\s+)?fn fd_renumber\s*\([^)]*\)\s*->\s*Result<\(\), types::Error>\s*",
        text,
    )
    require(m, "Missing descriptor operation")
    method = m[0] + body(text[m.start() :], re.escape(m[0]))
    adapter = source(root, "p0.rs")
    shim = re.search(r"(?:async\s+)?fn\s+fd_renumber\b", adapter)
    require(
        shim and shim[0].startswith("async") == method.startswith("async"),
        "Preview adapters must use a compatible calling convention",
    )
    if method.startswith("async"):
        require(
            ".await" in body(adapter[shim.start() :], re.escape(shim[0])),
            "Preview 0 adapter must complete the delegated operation",
        )
    if not method.startswith("async"):
        method = "async " + method
    rust(
        """
use std::collections::{BTreeMap,BTreeSet,btree_map};
use std::future::Future;
use std::task::{Context,Poll,Waker};
struct GuestMemory<'a>(&'a ());
mod types{pub type Fd=u32; #[derive(Debug)] pub enum Errno{Badf} pub type Error=Errno;}
struct Descriptors {used:BTreeMap<u32,String>,free:BTreeSet<u32>}
struct State{descriptors:Descriptors,closed:Vec<String>}
impl State{
 fn transact(&mut self)->Result<&mut Self,types::Error>{Ok(self)}
 async fn fd_close(&mut self,_:&mut GuestMemory<'_>,fd:u32)->Result<(),types::Error>{
  self.closed.push(self.descriptors.used.remove(&fd).ok_or(types::Errno::Badf)?);Ok(())
 }
"""
        + method
        + """
}
fn check_fixture(){
 let fut=async{
 let mut s=State{descriptors:Descriptors{used:[(1,"red".into()),(2,"blue".into())].into(),free:BTreeSet::new()},closed:vec![]};
 let mut m=GuestMemory(&());
 assert!(s.fd_renumber(&mut m,9,2).await.is_err());
 assert!(s.fd_renumber(&mut m,1,1).await.is_ok());
 assert!(s.closed.is_empty(),"CONTRACT: invalid or identical descriptors must preserve ownership");
 s.fd_renumber(&mut m,1,2).await.unwrap();
 assert_eq!(s.descriptors.used.get(&2).map(String::as_str),Some("red"));
 assert!(!s.descriptors.used.contains_key(&1));
 assert_eq!(s.closed,vec!["blue"],"CONTRACT: release previous destination resource once");
 };
 let mut f=std::pin::pin!(fut); assert!(matches!(f.as_mut().poll(&mut Context::from_waker(Waker::noop())),Poll::Ready(())));
}"""
    )
