from pathlib import Path

def generate(root, platform):
    native = root / "native/src"
    common = (native / "utils.rs").read_text()
    folder = native / "integrations/implementation"
    linux = (folder / "linux.rs").read_text()
    portable = (folder / "portableapps.rs").read_text()
    host = Path(__file__).with_name("configs.rs").read_text()
    head = "let args = Args {site:Site {config:Config {enabled_protocol_handlers:labels.iter().map(|s|s.to_string()).collect()}}};"
    return {"component.rs": common + "\n"+host+
            "\npub fn linux(labels:&[&str])->String{"+head+'format!("{protocols}",'+linux+")}"+
            "\npub fn portable(labels:&[&str])->String{"+head+"let mut config=Output::default();"+portable+"config.value}"}
