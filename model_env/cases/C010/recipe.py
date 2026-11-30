from component import body, source


def generate(root, platform):
    from pathlib import Path

    name = "windows.rs" if platform == "windows" else "osx.rs"
    method = body(source(root, name), r"fn thread_amount\(\)[^{]+")
    stubs = Path(__file__).with_name("adapters").joinpath(platform + ".rs").read_text()
    return {
        "component.rs": stubs + "\nfn thread_amount()->Option<NonZeroUsize>" + method
    }
