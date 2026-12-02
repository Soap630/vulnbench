"""Run one private check in a fresh process; distinguish assertions from tool errors."""

import sys
import subprocess

from isolation import enter_case
import traceback
from pathlib import Path

import batch11_checks
import batch10_checks
import batch2_checks
import batch3_checks
import batch4_checks
import batch5_checks
import batch9_checks
import batch8_checks
import batch6_checks
import cargo_checks
import config_checks as config
import forge_plugins
import go_checks
import java_checks as java
import native_checks as native
import python_checks as py
import rust_checks as rust
from support import asset, ContractFailure, run_process

CHECKS = {
    231: config.desktop_build_options,
    31: batch11_checks.external_urls,
    62: batch11_checks.bluetooth_selection,
    83: batch11_checks.sandbox_flags,
    86: batch11_checks.template_uri,
    96: batch11_checks.pointer_identity,
    113: batch11_checks.template_separators,
    119: batch11_checks.resource_names,
    138: batch11_checks.edit_destination,
    172: batch11_checks.timestamp_conversion,
    203: batch11_checks.dictionary_slices,
    219: batch11_checks.story_document,
    227: batch11_checks.protocol_names,
    241: batch11_checks.popup_bounds,
    251: batch11_checks.window_mode,
    226: batch11_checks.renderer_options,
    208: batch11_checks.frame_slice,
    97: batch11_checks.device_request_origin,
    321: batch11_checks.desktop_shortcut,
    207: batch11_checks.stream_setters,
    245: batch11_checks.redirect_policy,
    195: batch11_checks.directory_permissions,
    30: batch11_checks.media_open,
    21: batch11_checks.postgres_version,
    199: batch11_checks.desktop_bridge,
    68: batch11_checks.git_process_environment,
    70: batch11_checks.launcher_properties,
    211: batch11_checks.git_lookup_recovery,
    149: batch11_checks.download_basename,
    202: batch11_checks.desktop_request_dispatch,
    104: batch10_checks.delegation,
    122: batch10_checks.git_request,
    143: batch10_checks.window_merge,
    125: batch10_checks.anki_media,
    192: batch10_checks.icon_text,
    177: batch10_checks.http_dependency,
    319: batch10_checks.file_labels,
    117: batch10_checks.static_lookup,
    176: batch10_checks.cipher_length,
    35: batch10_checks.vault_filter,
    127: batch10_checks.archive_names,
    191: batch10_checks.extension_lookup,
    85: batch10_checks.worker_preferences,
    161: cargo_checks.capability_lock,
    153: batch9_checks.horizon_window_scope,
    164: batch9_checks.capture_fuses,
    349: batch9_checks.jupyter_fuses,
    150: batch9_checks.timezone,
    215: batch9_checks.packaging,
    230: batch9_checks.host_id,
    338: batch9_checks.template_defaults,
    157: batch8_checks.reference_registers,
    238: batch8_checks.host_signature,
    324: batch8_checks.mail_templates,
    130: batch8_checks.component_catalog,
    82: batch8_checks.window_options,
    65: batch8_checks.runtime_callbacks,
    11: batch8_checks.archive_lookup,
    186: batch8_checks.field_budget,
    325: batch8_checks.matrix_filter,
    327: batch8_checks.compiler_settings,
    346: batch8_checks.link_settings,
    272: forge_plugins.desktop_fuses,
    6: cargo_checks.wasi_dependencies,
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
        if (Path(__file__).absolute().parents[1] / "grading-index.json").is_file():
            enter_case(sys.argv[3], root)
        if group in {17, 19, 27, 47, 87}:
            run_process(
                [
                    "node",
                    "--no-warnings",
                    "--experimental-vm-modules",
                    str(asset("node_checks.cjs")),
                    str(group),
                    str(root),
                ],
                root,
            )
        else:
            CHECKS[group](root)
    except subprocess.TimeoutExpired:
        print("component timeout")
        sys.exit(3)
    except ContractFailure as exc:
        print(str(exc), file=sys.stderr)
        print("contract failure")
        sys.exit(1)
    except Exception:
        traceback.print_exc()
        sys.exit(2)
    print("checks completed")
