"""Full-project real-environment security repair benchmark CLI."""

import argparse
import subprocess
import sys

import vm_build
import vm_eval


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    vm_build.register(sub)
    vm_eval.register(sub)
    args = parser.parse_args()
    if args.cmd == "vm-build":
        return vm_build.run(args)
    if args.cmd in {
        "vm-build-image",
        "vm-build-agents-image",
        "vm-prepare",
        "vm-shell",
        "vm-collect",
        "vm-grade",
    }:
        return vm_eval.run(args)
    parser.error(f"Unknown command: {args.cmd}")
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as exc:
        print(f"Evaluation unavailable: {exc}", file=sys.stderr)
        sys.exit(2)
