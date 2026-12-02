FROM ubuntu:24.04@sha256:562111b88caa79c71391c0c4d3c2114a7d5c35915c20561fd893cb1e07929e6b AS toolchain
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates g++ git openjdk-21-jdk-headless python3 && \
    rm -rf /var/lib/apt/lists/*
WORKDIR /opt/vulnbench
COPY setup_runtime.py .
RUN --mount=type=secret,id=build-ca \
    if [ -r /run/secrets/build-ca ]; then export SSL_CERT_FILE=/run/secrets/build-ca; fi && \
    python3 setup_runtime.py && chmod -R a+rX .tools
FROM toolchain AS model
LABEL org.vulnbench.role="model-dev-v1"
ENV PATH="/opt/vulnbench/.tools/node/bin:/opt/vulnbench/.tools/rust/bin:/opt/vulnbench/.tools/go/bin:${PATH}" \
    HOME=/tmp GOCACHE=/tmp/go-build GOTOOLCHAIN=local GOPROXY=off GOSUMDB=off \
    PYTHONDONTWRITEBYTECODE=1 CARGO_NET_OFFLINE=true
WORKDIR /task
USER 65534:65534
CMD ["/bin/bash"]

FROM scratch AS grading_files
COPY bench.py model_workspace.py /
COPY model_env/common/ model_env/common/
COPY evaluator/ evaluator/
COPY cases/ cases/
COPY model_env/cases/ model_env/cases/
FROM toolchain AS grading_runtime
COPY --from=grading_files / /opt/vulnbench/
RUN --mount=type=bind,source=private,target=/metadata,readonly <<'SHELL'
set -eu
python3 - <<'PYTHON'
import json
from pathlib import Path
index = {}
for path in sorted(Path("/metadata").glob("C*/provenance.json")):
    data = json.loads(path.read_text())
    files = {side: {name: {"sha256": item["sha256"]} for name, item in entries.items()}
             for side, entries in data["files"].items()}
    index[data["case_id"]] = {"group": data["group"], "files": files}
Path("grading-index.json").write_text(json.dumps(index))
PYTHON
chmod -R a+rX bench.py grading-index.json model_workspace.py cases model_env
chmod 0700 evaluator
SHELL
USER 0:65534
ENV HOME=/tmp GOCACHE=/tmp/go-cache PYTHONDONTWRITEBYTECODE=1
ENTRYPOINT ["python3", "-B", "bench.py"]
CMD ["doctor"]

# Release verification uses trusted reference patches. The submission image has no answer layer.
FROM scratch AS verification_files
COPY private/ /private/
COPY tools/verify_variants.py /tools/
COPY tests/ /tests/

FROM grading_runtime AS verifier
COPY --from=verification_files / /opt/vulnbench/
RUN chmod 0700 private && chmod -R a+rX tools tests

FROM grading_runtime AS grader
