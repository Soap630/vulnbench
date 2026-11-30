include!("component.rs");
fn main() {
    let mut state = State {descriptors: Descriptors{
        used:[(7,"photo".into()), (8,"text".into())].into(), free:BTreeSet::new()
    }, closed:vec![]};
    let mut memory=GuestMemory(&());
    let result= {
        let mut op=std::pin::pin!(state.fd_renumber(&mut memory,7,8));
        op.as_mut().poll(&mut Context::from_waker(Waker::noop()))
    };
    println!("{:?} {:?}",result,state.descriptors.used);
}
