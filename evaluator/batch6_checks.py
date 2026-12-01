from pathlib import Path

from observations import observe
from support import adapter, require, run_process


def package_index(root):
    run_process(["node", str(Path(__file__).with_name("package_index.cjs")), str(root)], root)


def log_names(root):
    valid = [None, "", "a", "Z9_.-end", "a" * 128]
    invalid = ["quarterly notes", "résumé", "A" * 129]
    for platform in ("unix", "windows"):
        for monitored in (False, True):
            check_identity = platform == "unix" and not monitored
            results, identity = observe(root, "log_name_dispatch", platform, monitored,
                                        valid + invalid, check_identity)
            expected = []
            for name in valid:
                label = name or "20261201_0930"
                log_path = str(Path("session logs") / (label + ".log"))
                if platform == "unix":
                    method = "_execute_unix_like"
                    args = ["weekly report.do", label, False, True]
                else:
                    method = "_execute_windows"
                    args = ["weekly report.do", log_path, False]
                if monitored:
                    method += "_with_monitors"
                expected.append([["returned", {"text": log_path}], [[method, args]]])
            expected.extend([["invalid"], []] for _ in invalid)
            require(results == expected, "Validate names before dispatch and preserve normal calls")
            if check_identity:
                require(identity is True, "Return the Unix service result")


def member_names(root):
    from java_checks import compile_probe

    files = adapter("C052").generate(root, "")
    files["MemberNames.java"] = Path(__file__).with_name("MemberNames.java").read_text()
    compile_probe(files, "MemberNames")
