from component import source


def generate(root, platform):
    text = source(root, "unix.rs")
    # Keep the original conditional layouts. Give the fixture its own target cfg
    # so that the host C library is never consulted.
    first = text.index("#[cfg(", text.index("use crate::"))
    end = text.index('extern "system"')
    layouts = text[first:end]
    layouts = layouts[: layouts.rfind("}") + 1].replace("target_os", "fixture_os")
    return {"component.rs": "use std::ffi::c_void;\n" + layouts}
