FROM public.ecr.aws/lambda/provided:al2023@sha256:07c2fb90a115c4abd85c1b3981fa1e3a7178ae39f6a58b3c3e9142eb06d251aa AS base
FROM base AS build
RUN dnf install -y tar-1.34-1.amzn2023.0.4 zstd-1.5.5-1.amzn2023.0.1 gzip-1.12-1.amzn2023.0.1 git-core-2.50.1-1.amzn2023.0.1 && dnf clean all
WORKDIR /src
COPY lean-toolchain .
RUN version=$(sed 's@leanprover/lean4:v@@' lean-toolchain) && \
    curl -fsSL --retry 3 "https://github.com/leanprover/lean4/releases/download/v${version}/lean-${version}-linux.tar.zst" -o /tmp/lean.tar.zst && \
    echo 'dd354d8f12414de3ca9c53290c70c38f4272bd6d6c9b659da24fd3438873bea1  /tmp/lean.tar.zst' | sha256sum -c - && \
    mkdir /opt/lean && tar --zstd -xf /tmp/lean.tar.zst -C /opt/lean --strip-components=1 && rm /tmp/lean.tar.zst
ENV PATH="/opt/lean/bin:${PATH}"
COPY . .
RUN lake build hello && install -m 755 .lake/build/bin/hello /src/bootstrap
RUN mkdir /licenses && for f in .lake/packages/*/LICENSE runtime/LICENSE; do \
      if [ -f "$f" ]; then cp "$f" /licenses/lean-lambda-runtime; fi; done

FROM base
COPY --from=build /licenses /usr/share/licenses/lean-lambda-runtime
COPY --from=build /opt/lean/LICENSE /usr/share/licenses/lean/LICENSE
COPY --from=build /opt/lean/LICENSES /usr/share/licenses/lean/LICENSES
COPY --from=build /src/bootstrap /var/runtime/bootstrap
RUN test -x /var/runtime/bootstrap && curl --version && \
    ldd /var/runtime/bootstrap > /tmp/dependencies && cat /tmp/dependencies && \
    ! grep -q 'not found' /tmp/dependencies
# Lean reserves 1 GiB of stack per thread by default. This is the likely reason earlier builds
# aborted on Lambda at 512 MiB and below (unverified on AWS). Raise it if your handler recurses deeply.
ENV LEAN_STACK_SIZE_KB=8192
CMD ["hello"]
