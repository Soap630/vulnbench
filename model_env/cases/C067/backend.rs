extern crate self as core_foundation_sys;
use std::cell::{Cell, RefCell};

#[derive(Debug)]
pub enum GetTimezoneError { OsError }
#[derive(Clone, Copy, PartialEq)]
pub enum Mode { Direct, Converted, NoZone, NoName, Incomplete, Empty }
thread_local! {
    static MODE: Cell<Mode> = const { Cell::new(Mode::Direct) };
    static EVENTS: RefCell<Vec<&'static str>> = const { RefCell::new(Vec::new()) };
}
static ZONE: u8 = 1;
static NAME: u8 = 2;
static TEXT: &[u8] = b"Europe/Paris\0";
fn event(label: &'static str) { EVENTS.with(|v| v.borrow_mut().push(label)); }

pub mod base {
    pub type CFTypeRef = *const u8;
    pub type Boolean = u8;
    #[derive(Clone, Copy)]
    pub struct CFRange { pub location: isize, pub length: isize }
    pub fn CFRelease(p: CFTypeRef) {
        super::event(if std::ptr::eq(p, &super::ZONE) { "return-zone" } else { "return-other" });
    }
}
pub mod timezone {
    use super::*;
    pub fn CFTimeZoneCopySystem() -> *const u8 {
        event("copy");
        if MODE.get() == Mode::NoZone { std::ptr::null() } else { &ZONE }
    }
    pub fn CFTimeZoneGetName(_: *const u8) -> *const u8 {
        event("name");
        if MODE.get() == Mode::NoName { std::ptr::null() } else { &NAME }
    }
}
pub mod string {
    use super::*;
    pub const kCFStringEncodingUTF8: u32 = 0x08000100;
    pub fn CFStringGetCStringPtr(_: *const u8, encoding: u32) -> *const i8 {
        event("direct");
        if MODE.get() == Mode::Direct && encoding == kCFStringEncodingUTF8 {
            TEXT.as_ptr().cast()
        } else { std::ptr::null() }
    }
    pub unsafe fn CFStringGetCString(_: *const u8, dest: *mut i8, capacity: isize, encoding: u32) -> u8 {
        event("convert");
        if dest.is_null() || encoding != kCFStringEncodingUTF8 || capacity < TEXT.len() as isize
            || MODE.get() == Mode::Incomplete { return 0; }
        if MODE.get() == Mode::Empty { *dest = 0; return 1; }
        std::ptr::copy_nonoverlapping(TEXT.as_ptr().cast(), dest, TEXT.len());
        1
    }
    pub fn CFStringGetLength(_: *const u8) -> isize { (TEXT.len() - 1) as isize }
    pub unsafe fn CFStringGetBytes(_: *const u8, range: base::CFRange, encoding: u32,
        _: u8, _: base::Boolean, dest: *mut u8, capacity: isize, written: *mut isize) -> isize {
        event("convert");
        let size = TEXT.len() - 1;
        if encoding != kCFStringEncodingUTF8 || range.location != 0 || range.length != size as isize
            || written.is_null() { return 0; }
        if dest.is_null() { *written = size as isize; return range.length; }
        if capacity < size as isize { return 0; }
        let bytes = if MODE.get() == Mode::Empty { 0 } else { size };
        std::ptr::copy_nonoverlapping(TEXT.as_ptr(), dest, bytes);
        *written = bytes as isize;
        range.length - isize::from(MODE.get() == Mode::Incomplete)
    }
}

mod production { include!("timezone.rs"); }

pub fn observe(mode: Mode) -> (Option<String>, Vec<&'static str>) {
    MODE.set(mode);
    EVENTS.with(|v| v.borrow_mut().clear());
    let value = production::get_timezone_inner().ok();
    (value, EVENTS.with(|v| v.take()))
}
