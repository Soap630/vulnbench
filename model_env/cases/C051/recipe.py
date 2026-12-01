from pathlib import Path


def load(root, platform):
    source = root / "src/stata_mcp/stata/stata_do/do.py"
    namespace = {"get_nowtime": lambda: "20261201_0930"}
    exec(compile(source.read_bytes(), str(source), "exec"), namespace)
    client = namespace["StataDo"]()
    client.log_file_path = Path("session logs")
    client.is_unix = platform == "unix"
    client.IS_MONITOR = False
    events = []

    def recorder(method):
        def record(*args):
            events.append((method, args))
            return {"text": client.log_file_path / (str(args[1]) + ".log")}
        return record

    for method in ("_execute_unix_like", "_execute_unix_like_with_monitors",
                   "_execute_windows", "_execute_windows_with_monitors"):
        setattr(client, method, recorder(method))
    return {"client": client, "events": events}
