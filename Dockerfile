FROM public.ecr.aws/lambda/provided:al2023@sha256:07c2fb90a115c4abd85c1b3981fa1e3a7178ae39f6a58b3c3e9142eb06d251aa AS base
FROM base AS build
RUN dnf install -y tar-1.34-1.amzn2023.0.4 zstd-1.5.5-1.amzn2023.0.1 gzip-1.12-1.amzn2023.0.1 && dnf clean all
WORKDIR /src/lean
COPY lean/lean-toolchain .
RUN version=$(sed 's@leanprover/lean4:v@@' lean-toolchain) && \
    curl -fsSL --retry 3 "https://github.com/leanprover/lean4/releases/download/v${version}/lean-${version}-linux.tar.zst" -o /tmp/lean.tar.zst && \
    echo '07a633cc8d9151cbc08825ea4cdda50d4b02a2c9cb852c0131b13046f49cad7f  /tmp/lean.tar.zst' | sha256sum -c - && \
    mkdir /opt/lean && tar --zstd -xf /tmp/lean.tar.zst -C /opt/lean --strip-components=1 && rm /tmp/lean.tar.zst
ENV PATH="/opt/lean/bin:${PATH}"
COPY lean/ .
ARG LEAN_EXECUTABLE=hello
RUN lake build "${LEAN_EXECUTABLE}" && install -m 755 ".lake/build/bin/${LEAN_EXECUTABLE}" /src/bootstrap

FROM base
COPY LICENSE /usr/share/licenses/lean-lambda-runtime/LICENSE
COPY --from=build /opt/lean/LICENSE /usr/share/licenses/lean/LICENSE
COPY --from=build /opt/lean/LICENSES /usr/share/licenses/lean/LICENSES
COPY --from=build /src/bootstrap /var/runtime/bootstrap
RUN test -x /var/runtime/bootstrap && curl --version && \
    ldd /var/runtime/bootstrap > /tmp/dependencies && cat /tmp/dependencies && \
    ! grep -q 'not found' /tmp/dependencies
CMD ["hello"]
