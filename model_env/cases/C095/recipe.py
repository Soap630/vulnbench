from pathlib import Path

def generate(root, platform):
    host = Path(__file__).with_name("clock.rs").read_text()
    units = []
    for module, file, values in (("p2","p2/host/filesystem.rs","wall_clock::Datetime"),
                                  ("p3","p3/filesystem/host.rs","system_clock::Instant")):
        src = (root / "crates/wasi/src" / file).read_text()
        units.append("pub mod "+module+" { use super::{core, std, ErrorCode, wall_clock, system_clock};\n"+src
                     +"\npub fn convert(t:"+values+")->Result<std::time::SystemTime,ErrorCode>{systemtime_from(t)}\n}")
    return {"component.rs":host+"\n"+"\n".join(units)}
