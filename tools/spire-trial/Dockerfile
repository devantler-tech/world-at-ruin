# Disposable role-issuer acceptance only. Never publish this image.
FROM golang:1.27.4@sha256:08bcb99a38f85a265f9a93d1d3323e2440eec333380f3ea26ee0dec9264bb41c AS build
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ARG EXPERIMENTAL=false
ARG TARGETARCH
RUN test "$EXPERIMENTAL" = true
WORKDIR /source/tools/spire-trial
COPY server/go.mod server/go.sum /source/server/
COPY tools/spire-trial/go.mod tools/spire-trial/go.sum ./
RUN go mod download
COPY tools/spire-trial/ ./
COPY server/ /source/server/
RUN gofmt -l . > /tmp/unformatted && test ! -s /tmp/unformatted \
    && go vet -tags=war_spire_trial ./... \
    && go test -race -mod=readonly ./... \
    && CGO_ENABLED=0 go test -mod=readonly -tags=war_spire_trial -c -o /out/spire-trial.test .
# Hashes are release asset SHA256 values, not checksum-file hashes.
RUN case "$TARGETARCH" in \
      amd64) digest=ca1a4d1155317bdd2afc7f36663828a10410c7c840e54725b90b4064b0a301c7; extras_digest=625aff623d620dce459d730565709f12b4d6ce2c18a08aa16eb86df03069ccf1 ;; \
      arm64) digest=a9982b3ca7de489def22265fd4586d8e13091ecb6fddf6adcea9291313b18886; extras_digest=f4d88eee2df8a4d6dd0e418fa1392172ca8c9922d023f3273249cfc78283a7d7 ;; \
      *) exit 1 ;; \
    esac \
    && curl --fail --silent --show-error --location --max-time 90 --retry 2 \
      "https://github.com/spiffe/spire/releases/download/v1.15.3/spire-1.15.3-linux-${TARGETARCH}-musl.tar.gz" -o /tmp/spire.tar.gz \
    && printf '%s  %s\n' "$digest" /tmp/spire.tar.gz | sha256sum --check --status \
    && curl --fail --silent --show-error --location --max-time 90 --retry 2 \
      "https://github.com/spiffe/spire/releases/download/v1.15.3/spire-extras-1.15.3-linux-${TARGETARCH}-musl.tar.gz" -o /tmp/spire-extras.tar.gz \
    && printf '%s  %s\n' "$extras_digest" /tmp/spire-extras.tar.gz | sha256sum --check --status \
    && mkdir -p /opt/spire /out/tmp \
    && tar -xzf /tmp/spire.tar.gz --strip-components=1 -C /opt/spire \
    && tar -xzf /tmp/spire-extras.tar.gz --strip-components=1 -C /opt/spire spire-extras-1.15.3/bin/oidc-discovery-provider \
    && chmod 1777 /out/tmp \
    && /opt/spire/bin/spire-server --version \
    && /opt/spire/bin/spire-agent --version
FROM scratch
COPY --from=build /out/spire-trial.test /out/spire-trial.test
COPY --from=build /opt/spire/bin/ /opt/spire/bin/
COPY --from=build /out/tmp/ /tmp/
USER 10001:10001
ENTRYPOINT ["/out/spire-trial.test"]
# Refuses missing explicit opt-in before starting issuer or role processes.
CMD []
