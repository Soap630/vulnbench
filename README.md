# vm-deps-tier1-wave4-v9

Offline dependency bundles (Git LFS) for 12 dual-baseline-verified VM-Native Tier-1 Linux cases expanding the benchmark from 100 to 112 cases: C155 (luben/zstd-jni), C156 (xerial/snappy-java), C157 (evanw/esbuild), C158 (CycloneDX/cyclonedx-node-npm), C159 (jelmer/dulwich), C160 (lvkv/pam-rs), C161 (aws/aws-cdk), C162 (jupyterlab/jupyterlab-desktop), C163 (OpenIdentityPlatform/OpenAM), C164 (rustls/rustls-ffi), C165 (Legcord/Legcord), C166 (tauri-apps/tauri). Every bundle passed base (func=true, sec=false) + patched (func=true, sec=true) offline Docker grading on vulnbench-vm-debian13:v2.

Cases: C155, C156, C157, C158, C159, C160, C161, C162, C163, C164, C165, C166
