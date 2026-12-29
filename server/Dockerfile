# Go's multiarchitecture index is pinned; compilation stays on the builder's
# native architecture, so publishing arm64 needs no emulation or privileged VM.
FROM --platform=$BUILDPLATFORM golang:1.27.5@sha256:69a66737734b5ce5a8fd0d5f4a6f2cfa052d4c5771d9617947b0603680551deb AS build
ARG TARGETARCH
WORKDIR /src
COPY server/go.mod server/go.sum ./
RUN go mod download
COPY server/ ./
RUN CGO_ENABLED=0 GOOS=linux GOARCH=${TARGETARCH} go build -trimpath -buildvcs=false -o /out/zone ./cmd/zone \
    && CGO_ENABLED=0 GOOS=linux GOARCH=${TARGETARCH} go build -trimpath -buildvcs=false -o /out/zoneprobe ./cmd/zoneprobe
# Collect the license notices of every module in the binaries, plus the Go standard library's own.
RUN go run github.com/google/go-licenses/v2@v2.0.1 save ./cmd/zone ./cmd/zoneprobe \
      --ignore github.com/devantler-tech/world-at-ruin --save_path /out/licenses \
    && cp "$(go env GOROOT)/LICENSE" /out/licenses/GO-LICENSE
# Fail the build when a module in any of the binaries has no notice. A notice counts for the closest module above it.
RUN find /out/licenses -type f > /tmp/notices && \
    for binary in /out/*; do \
      [ -f "$binary" ] || continue; \
      go version -m "$binary" > /tmp/modules || exit 1; \
      awk ' \
        $1 == "dep" { need[$2] } \
        /^\/out\/licenses\// { path = substr($1, 15); while (sub("/[^/]*$", "", path)) if (path in need) { have[path]; break } } \
        END { for (module in need) if (!(module in have)) { print "no license notice for " module; missing = 1 } exit missing } \
      ' /tmp/modules /tmp/notices || exit 1; \
    done

FROM scratch
COPY --from=build /out/zone /zone
COPY --from=build /out/zoneprobe /zoneprobe
COPY --from=build /out/licenses /licenses
COPY client/registries/ruin_footprints.json /ruin_footprints.json
# The probe needs normal public trust as well as its explicit fixture CA option.
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
USER 65532:65532
EXPOSE 8443
STOPSIGNAL SIGTERM
ENTRYPOINT ["/zone"]
# Running an image without an opt-in does not expose a listener.
CMD ["-ticks", "600"]
