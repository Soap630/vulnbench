#[derive(Debug, PartialEq)]
pub enum GetTimezoneError { OsError }

pub mod fixture {
    use std::cell::RefCell;
    #[derive(Clone, Copy, PartialEq)]
    pub enum Mode { Direct, Convert, Missing }
    pub struct State {
        pub mode: Mode,
        pub releases: usize,
        pub borrowed_releases: usize,
        pub late_reads: usize,
    }
    impl State {
        fn new(mode: Mode) -> Self {
            Self { mode, releases: 0, borrowed_releases: 0, late_reads: 0 }
        }
    }
    thread_local! { pub static STATE: RefCell<State> = RefCell::new(State::new(Mode::Direct)); }
    pub fn start(mode: Mode) { STATE.with(|state| *state.borrow_mut() = State::new(mode)); }
    pub fn counts() -> (usize, usize, usize) {
        STATE.with(|state| {
            let state = state.borrow();
            (state.releases, state.borrowed_releases, state.late_reads)
        })
    }
    pub static ZONE: u8 = 1;
    pub static NAME: u8 = 2;
    pub static TEXT: &[u8] = b"Europe/Paris\0";
    pub fn read() {
        STATE.with(|state| {
            let mut state = state.borrow_mut();
            if state.releases != 0 { state.late_reads += 1; }
        });
    }
}
mod core_foundation_sys {
    pub mod base {
        use crate::fixture;
        pub type CFTypeRef = *const u8;
        pub type Boolean = u8;
        #[derive(Clone, Copy)]
        pub struct CFRange { pub location: isize, pub length: isize }
        pub fn CFRelease(value: CFTypeRef) {
            fixture::STATE.with(|s| {
                let mut s = s.borrow_mut();
                if std::ptr::eq(value, &fixture::ZONE) { s.releases += 1; }
                else if std::ptr::eq(value, &fixture::NAME) { s.borrowed_releases += 1; }
            });
        }
    }
    pub mod timezone {
        use crate::fixture::*;
        pub fn CFTimeZoneCopySystem() -> *const u8 {
            STATE.with(|state| if state.borrow().mode == Mode::Missing {
                std::ptr::null()
            } else { &ZONE })
        }
        pub fn CFTimeZoneGetName(zone: *const u8) -> *const u8 {
            read();
            if std::ptr::eq(zone, &ZONE) { &NAME } else { std::ptr::null() }
        }
    }
    pub mod string {
        use crate::fixture::*;
        use super::base::{Boolean, CFRange};
        pub const kCFStringEncodingUTF8: u32 = 0x08000100;
        pub fn CFStringGetCStringPtr(name: *const u8, encoding: u32) -> *const std::ffi::c_char {
            read();
            let direct = STATE.with(|s| s.borrow().mode == Mode::Direct);
            if direct && std::ptr::eq(name, &NAME) && encoding == kCFStringEncodingUTF8 {
                TEXT.as_ptr().cast()
            } else { std::ptr::null() }
        }
        pub fn CFStringGetLength(_: *const u8) -> isize {
            read();
            (TEXT.len() - 1) as isize
        }
        pub unsafe fn CFStringGetBytes(name: *const u8, range: CFRange, encoding: u32,
            _: u8, _: Boolean, buf: *mut u8, capacity: isize, used: *mut isize) -> isize {
            read();
            if !std::ptr::eq(name, &NAME) || encoding != kCFStringEncodingUTF8 ||
                range.location < 0 || range.length < 0 || buf.is_null() || used.is_null() {
                return 0;
            }
            let data = &TEXT[..TEXT.len()-1];
            let start = (range.location as usize).min(data.len());
            let count = (range.length as usize).min(data.len()-start).min(capacity.max(0) as usize);
            std::ptr::copy_nonoverlapping(data[start..].as_ptr(), buf, count);
            *used = count as isize;
            count as isize
        }
    }
}
