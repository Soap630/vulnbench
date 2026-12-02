include!("result.rs");
include!("component.rs");
fn main() {
    use config::ShellAllowlistOpen as Setting;
    for s in [Setting::default(), Setting::Flag(true), Setting::Flag(false),
              Setting::Validate("notes[0-9]+".into())] {
        report!("{}", open_scope(&s).open.map(|r| r.0).unwrap_or_else(|| "off".into()));
    }
}
