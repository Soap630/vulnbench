from component import body, source
import re


def generate(root, platform):
    text = source(root, "p1.rs")
    m = re.search(
        r"(?:async\s+)?fn fd_renumber\s*\([^)]*\)\s*->\s*Result<\(\), types::Error>\s*",
        text,
    )
    if not m:
        raise ValueError("Cannot locate fd_renumber in p1.rs")
    method = m[0] + body(text[m.start() :], re.escape(m[0]))
    shim_text = source(root, "p0.rs")
    signature = r"(?:async\s+)?fn fd_renumber\s*\([^)]*\)\s*->\s*Result<\(\), Error>\s*"
    shim_signature = re.search(signature, shim_text)
    if not shim_signature:
        raise ValueError("Cannot locate fd_renumber in p0.rs")
    shim = shim_signature[0] + body(shim_text, signature)
    # Preserve both historical implementations and their sync/async boundary.
    method = method.replace("fn fd_renumber", "fn fd_renumber_p1", 1)
    shim = shim.replace("Snapshot1::fd_renumber", "State::fd_renumber_p1")
    if not shim.startswith("async"):
        shim = "async " + shim
    code = (
        """
use std::collections::{BTreeMap,BTreeSet,btree_map};
use std::future::Future;
use std::task::{Context,Poll,Waker};
struct GuestMemory<'a>(&'a ());
mod types{pub type Fd=u32; #[derive(Debug)] pub enum Errno{Badf} pub type Error=Errno;}
type Error = types::Error;
struct Descriptors {used:BTreeMap<u32,String>,free:BTreeSet<u32>}
struct State{descriptors:Descriptors,closed:Vec<String>}
impl State{
 fn transact(&mut self)->Result<&mut Self,types::Error>{Ok(self)}
 async fn fd_close(&mut self,_:&mut GuestMemory<'_>,fd:u32)->Result<(),types::Error>{
  self.closed.push(self.descriptors.used.remove(&fd).ok_or(types::Errno::Badf)?);Ok(())
 }
"""
        + method
        + "\n"
        + shim
        + """
}
"""
    )
    return {"component.rs": code}
