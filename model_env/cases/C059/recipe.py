def generate(root, platform):
    package = root / "plugins/shell/src"
    config = (package / "config.rs").read_text()
    scope = (package / "lib.rs").read_text()
    fixture = """
#[derive(Debug)]
struct Regex(String);
impl Regex {
    fn new(pattern: &str) -> Result<Self, String> { Ok(Self(pattern.to_owned())) }
}
mod scope { pub struct OpenScope { pub(super) open: Option<super::Regex> } }
"""
    return {"component.rs": "mod config {\n" + config + "\n}\n" + fixture + scope}
