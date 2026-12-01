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
COPY bench.py /
COPY evaluator/ evaluator/
COPY cases/ cases/
COPY private/ private/
COPY model_env/cases/ model_env/cases/
COPY model_env/common/node.cjs model_env/common/node.cjs
FROM toolchain AS grader
COPY --from=grading_files / /opt/vulnbench/
RUN chmod -R a+rX bench.py cases private evaluator model_env
USER 65534:65534
ENV HOME=/tmp GOCACHE=/tmp/go-cache PYTHONDONTWRITEBYTECODE=1
ENTRYPOINT ["python3", "-B", "bench.py"]
CMD ["doctor"]

