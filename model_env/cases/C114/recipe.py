def generate(root, platform):
    folder = root / "src-tauri/src"
    common = (folder / "util.rs").read_text()
    command = (folder / "app/invoke.rs").read_text()
    window = (folder / "app/window.rs").read_text()
    host = """
struct Params {filename: String}
struct Url<'a>(&'a str);
impl<'a> Url<'a> {
    fn path_segments(&self) -> Option<std::str::Split<'a,char>> { Some(self.0.split('/')) }
}
pub fn command(download_dir:&Path, filename:&str) -> PathBuf {
    let params = Params {filename:filename.to_string()};
"""
    event = """
pub fn window(download_dir:&Path, destination:&Path, url_path:&str) -> PathBuf {
    let url = Url(url_path);
"""
    return {"component.rs":common+"\n"+host+command+"\noutput_path\n}\n"+event+window+"\ntarget\n}"}
