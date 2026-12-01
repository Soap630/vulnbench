"""Run one private check in a fresh process; distinguish assertions from tool errors."""

import sys
import traceback
from pathlib import Path

import batch2_checks
import batch3_checks
import batch4_checks
import batch5_checks
import batch6_checks
import config_checks as config
import go_checks
import java_checks as java
import native_checks as native
import python_checks as py
import rust_checks as rust
from support import ContractFailure, run_process

CHECKS = {
    18: batch6_checks.package_index,
    22: batch6_checks.member_names,
    115: batch6_checks.log_names,
    123: batch5_checks.quoted_identifier,
    132: batch5_checks.parent_identity,
    252: batch5_checks.desktop_links,
    140: batch5_checks.graphviz_path,
    311: batch5_checks.command_provider,
    10: batch4_checks.directory_cache,
    89: batch4_checks.marker_reader,
    91: batch4_checks.windows_lock_modes,
    134: batch4_checks.frame_identity,
    314: batch4_checks.unix_lock_contents,
    315: batch4_checks.database_directory,
    74: batch3_checks.path_separators,
    109: batch3_checks.traversal_exports,
    281: batch3_checks.local_capability,
    328: batch3_checks.sandbox_dependency,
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
    except ContractFailure as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)
    except Exception:
        traceback.print_exc()
        sys.exit(2)
