from pathlib import Path
from component import source, body
import re


def generate(root, platform):
    decl = r"HB_WASM_API\s*\(\s*void\s*,\s*font_glyph_to_string\s*\)"
    header = source(root, "hb-wasm-api.h")
    impl = source(root, "hb-wasm-api-font.hh")
    table = source(root, "hb-wasm-api-list.hh")
    declaration = re.search(decl + r"[^;]+;", header)
    function = re.search(decl + r"[^{}]+", impl)
    symbol = re.search(
        r'NATIVE_SYMBOL\s*\(\s*("[^"]+")\s*,\s*font_glyph_to_string\s*\)', table
    )
    if not all((declaration, function, symbol)):
        raise ValueError("Cannot read font_glyph_to_string declaration or registry")
    component = Path(__file__).with_name("adapters").joinpath("host.hpp").read_text()
    component += "\n" + declaration[0] + "\n" + function[0] + body(impl, decl)
    return {
        "component.hpp": component + "\nconst char* registration=" + symbol[1] + ";"
    }
