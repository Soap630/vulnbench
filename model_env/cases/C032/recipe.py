from pathlib import Path
from component import source


def generate(root, platform):
    directory = Path(__file__).parent
    parts = (
        directory.joinpath("host.hpp").read_text(),
        source(root, "mediacodec_wrapper.c"),
        directory.joinpath("format.hpp").read_text(),
    )
    return {"component.hpp": "\n".join(parts)}
