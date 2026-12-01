import re

from component import body, source


def generate(root, platform):
    constructor = body(source(root, "fs.rs"), r"fn\s+for_fs_api\s*\([^)]*\)[^{]+")
    cfg = {
        "unix": "fixture_unix",
        "windows": "fixture_windows",
        "target_family": "fixture_family",
    }
    constructor = re.sub(
        r'"(?:\\.|[^"\\])*"|//[^\n]*|\b(?:unix|windows|target_family)\b',
        lambda match: cfg.get(match[0], match[0]),
        constructor,
    )
    return {
        "component.rs": """
use std::{collections::HashSet, sync::{Arc, Mutex}};
enum FsAllowlistScope { Scope { require_literal_leading_dot: Option<bool> }, Other }
impl FsAllowlistScope {
    fn allowed_paths(&self) -> &[String] { &[] }
    fn forbidden_paths(&self) -> Option<&[String]> { None }
}
mod glob {
    #[derive(Default)]
    pub struct MatchOptions { pub require_literal_separator: bool, pub require_literal_leading_dot: bool }
}
struct Pattern;
impl Pattern { fn new(_: &str) -> Result<(), ()> { Ok(()) } }
fn parse_path(_: &(), _: &(), _: &(), path: &str) -> Result<String, ()> { Ok(path.into()) }
fn push_pattern(set: &mut HashSet<String>, path: String, _: fn(&str) -> Result<(), ()>) -> Result<(), ()> {
    set.insert(path);
    Ok(())
}
struct Scope {
    allowed_patterns: Arc<Mutex<HashSet<String>>>,
    forbidden_patterns: Arc<Mutex<HashSet<String>>>,
    event_listeners: (),
    match_options: glob::MatchOptions,
}
impl Scope {
    fn for_fs_api(config: &(), package_info: &(), env: &(), scope: &FsAllowlistScope) -> Result<Self, ()>
"""
        + constructor
        + """
}
fn option(scope: &FsAllowlistScope) -> bool {
    Scope::for_fs_api(&(), &(), &(), scope).unwrap().match_options.require_literal_leading_dot
}
"""
    }
