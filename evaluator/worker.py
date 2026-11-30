"""Run one private check in a fresh process; distinguish assertions from tool errors."""

import sys
import traceback
from pathlib import Path

import batch3_checks
import batch2_checks
import config_checks as config
import go_checks
import java_checks as java
import native_checks as native
import python_checks as py
import rust_checks as rust
from support import ContractFailure, run_process

CHECKS = {
    349: batch3_checks.packaging_fuses,
    85: batch3_checks.worker_preferences,
    143: batch3_checks.window_preferences,
    150: batch3_checks.apple_timezone,
    153: batch3_checks.main_window_capability,
    165: batch2_checks.externref,
    222: batch2_checks.mediaformat,
    332: batch2_checks.resolver_lifetime,
    342: batch2_checks.biometric_activity,
    1: java.process_arguments,
    55: rust.account_layout,
    61: config.sdk_dependency,
    72: py.static_files,
    75: py.blocked_names,
    80: rust.resource_balance,
    92: py.xonsh_literals,
    111: py.upload_names,
    116: java.pooled_buffers,
    118: py.extension_policy,
    120: native.convolution,
    124: py.image_viewer,
    126: java.streaming_hash,
    136: native.reveal,
    154: go_checks.repository_commands,
    193: rust.renumber,
    200: py.jvm_options,
    221: native.glyph_abi,
    248: java.dictionary,
    312: config.activity_metadata,
    322: config.rewrite_rules,
    331: rust.bulk_permission,
    340: config.installer,
    343: rust.dot_defaults,
    344: native.log_privacy,
}
if __name__ == "__main__":
    group, root = int(sys.argv[1]), Path(sys.argv[2]).resolve()
    try:
        if group in {17, 19, 27, 47, 87}:
            run_process(
                [
                    "node",
                    "--no-warnings",
                    "--experimental-vm-modules",
                    str(Path(__file__).with_name("node_checks.cjs")),
                    str(group),
                    str(root),
                ],
                root,
            )
        else:
            CHECKS[group](root)
        print("component checks completed")
    except ContractFailure as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)
    except Exception:
        traceback.print_exc()
        sys.exit(2)
