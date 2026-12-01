import tomllib


def load(root, platform):
    with (root / "Cargo.toml").open("rb") as file:
        workspace = tomllib.load(file)
    with (root / "crates/wasi/Cargo.toml").open("rb") as file:
        member = tomllib.load(file)
    return {"workspace": workspace, "member": member}
