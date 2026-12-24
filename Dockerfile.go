# syntax=docker/dockerfile:1.7

# v7 的映像：正式環境只有一個 Go 程式與備份工具，沒有 Node、npm、shell、套件管理工具與原始碼。
# v6 仍由 Dockerfile 建置，兩份映像使用同一組 UID／GID、資料位置與環境變數。
#
#   web（Node，只在建置時使用）── 靜態網頁 ─┐
#   server、restic（Go，交叉編譯）─ 執行檔 ─┼─▶ runner
#   backup-tools（Debian）── pg_dump 等工具 ─┘
#
# 所有基底都固定同時支援 AMD64 與 ARM64 的索引。產物和架構無關或可以交叉編譯的階段，
# 一律在建置機器的架構執行（--platform=$BUILDPLATFORM）。
FROM --platform=$BUILDPLATFORM node:24-trixie-slim@sha256:fc3d17e5f2086c620cceb5410af6a7b1e44e6e3079865fbd991101784c896fe6 AS web-deps
WORKDIR /src
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm npm ci --no-audit --no-fund

FROM web-deps AS web
# 只複製匯出網頁需要的檔案，改 Go 程式不會重建網頁。app/api 會被匯出工具略過，但它要確認這些檔案還在。
COPY tsconfig.json next.config.ts postcss.config.mjs tailwind.config.ts instrumentation-client.ts ./
COPY app ./app
COPY components ./components
COPY hooks ./hooks
COPY lib ./lib
COPY public ./public
COPY shared ./shared
COPY types ./types
COPY tools/build-web.mjs ./tools/
COPY tools/web-export ./tools/web-export
# Go 產生的頁面和網站共用 CSS，Tailwind 要讀得到它們的 class。
COPY server/internal/web/pages ./server/internal/web/pages
# Sentry source map 上傳（選用）：org／project／release 不是機密。權杖只經由 BuildKit secret 進入這一步，
# 不會留在映像層與 history，沒有提供時略過上傳。DSN 由部署者在執行時設定，不進映像。
ARG SENTRY_ORG=
ARG SENTRY_PROJECT=
ARG SENTRY_RELEASE=
ENV NEXT_TELEMETRY_DISABLED=1 \
    SENTRY_ORG=$SENTRY_ORG \
    SENTRY_PROJECT=$SENTRY_PROJECT \
    SENTRY_RELEASE=$SENTRY_RELEASE
RUN --mount=type=secret,id=sentry_auth_token,required=false \
    sh -c 'if [ -s /run/secrets/sentry_auth_token ]; then SENTRY_AUTH_TOKEN="$(cat /run/secrets/sentry_auth_token)"; export SENTRY_AUTH_TOKEN; fi; npm run build:web -- --out /web && find /web -type d -exec chmod 755 {} + && find /web -type f -exec chmod 644 {} +'

FROM --platform=$BUILDPLATFORM golang:1.27.5-trixie@sha256:9e90ede802d84ae4c908cea5ebd9751386bd5c925d94e51c45b38844341e4e50 AS go-build
ENV GOTOOLCHAIN=local \
    CGO_ENABLED=0 \
    GOOS=linux

FROM go-build AS server
WORKDIR /src/server
COPY server/go.mod server/go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download
COPY server/ ./
ARG TARGETARCH
RUN --mount=type=cache,target=/go/pkg/mod --mount=type=cache,target=/root/.cache/go-build \
    GOARCH=$TARGETARCH go build -trimpath -buildvcs=false -ldflags='-s -w' -o /out/assetpilot ./cmd/assetpilot

# 用官方簽章過的 Restic 原始碼與它自己的建置程式，換成已修補的 golang.org/x/net。
FROM go-build AS restic
ARG TARGETARCH
RUN --mount=type=cache,target=/go/pkg/mod --mount=type=cache,target=/root/.cache/go-build set -eu; \
    curl --fail --silent --show-error --location --retry 3 --retry-all-errors --max-time 120 \
      'https://github.com/restic/restic/releases/download/v0.20.0/restic-0.20.0.tar.gz' -o /tmp/restic.tar.gz; \
    printf '%s  %s\n' '7def5bbe05e62640f7b030b865b6f304701fd876f7836f5a6a603b56e1f4e30a' /tmp/restic.tar.gz | sha256sum --check; \
    mkdir -p /tmp/restic /out; \
    tar -xzf /tmp/restic.tar.gz -C /tmp/restic --strip-components=1; \
    cd /tmp/restic; \
    go mod edit -require=golang.org/x/net@v0.65.0; \
    GOFLAGS=-mod=mod go run build.go --goos linux --goarch "$TARGETARCH" --output /out/restic; \
    go version -m /out/restic | grep -F 'go1.27.5'; \
    go version -m /out/restic | awk '$1 == "dep" && $2 == "golang.org/x/net" && $3 == "v0.65.0" { found = 1 } END { exit !found }'; \
    chmod 0755 /out/restic; \
    rm -rf /tmp/restic /tmp/restic.tar.gz

# pg_dump 與 pg_restore 需要 glibc，連同用到的函式庫一起帶走，套件索引留在這個階段。
# 要在目標架構執行，ldd 才查得到函式庫。
FROM node:24-trixie-slim@sha256:fc3d17e5f2086c620cceb5410af6a7b1e44e6e3079865fbd991101784c896fe6 AS backup-tools
RUN set -eu; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl patchelf tzdata; \
    curl --fail --silent --show-error --location --retry 3 --retry-all-errors --max-time 60 \
      'https://www.postgresql.org/media/keys/ACCC4CF8.asc' -o /usr/share/keyrings/assetpilot-pgdg.asc; \
    printf '%s  %s\n' '0144068502a1eddd2a0280ede10ef607d1ec592ce819940991203941564e8e76' \
      /usr/share/keyrings/assetpilot-pgdg.asc | sha256sum --check; \
    printf '%s\n' 'deb [signed-by=/usr/share/keyrings/assetpilot-pgdg.asc] https://apt.postgresql.org/pub/repos/apt trixie-pgdg main' \
      > /etc/apt/sources.list.d/assetpilot-pgdg.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends postgresql-client-17 postgresql-client-19; \
    rm -rf /var/lib/apt/lists/*; \
    mkdir -p /backup-tools/bin /backup-tools/lib; \
    cp /usr/lib/postgresql/17/bin/pg_dump /usr/lib/postgresql/17/bin/pg_restore /backup-tools/bin/; \
    cp /usr/lib/postgresql/19/bin/pg_dump /backup-tools/bin/pg_dump-19; \
    cp /usr/lib/postgresql/19/bin/pg_restore /backup-tools/bin/pg_restore-19; \
    ldd /backup-tools/bin/* > /tmp/backup-libraries; \
    ! grep -F 'not found' /tmp/backup-libraries; \
    awk '/=> \// && !seen[$1]++ { print $1, $3 }' /tmp/backup-libraries | while read -r name library; do \
      case "$name" in libc.so.*|libm.so.*|libpthread.so.*|libdl.so.*|librt.so.*|libresolv.so.*|libutil.so.*) continue ;; esac; \
      cp -L "$library" "/backup-tools/lib/$name"; \
    done; \
    rm /tmp/backup-libraries; \
    for tool in /backup-tools/bin/*; do \
      patchelf --force-rpath --set-rpath '$ORIGIN/../lib/assetpilot-backup' "$tool"; \
    done

FROM cgr.dev/chainguard/glibc-dynamic:latest@sha256:8d154854285799e1f29d173513103a977f92d5445dd67477cda6d81c63f6042d AS runtime-base

# 執行環境沒有 shell，帳號與可寫入的資料夾先在這裡準備好。
FROM backup-tools AS runtime-files
WORKDIR /image-files
COPY --from=runtime-base /etc/passwd /etc/group ./
RUN printf '%s\n' 'assetpilot:x:1001:1001:AssetPilot:/app/data:/sbin/nologin' >> passwd \
    && printf '%s\n' 'assetpilot:x:1001:' >> group \
    && mkdir -p 'data/SSL/Origin Certificates' uploads

FROM runtime-base AS runner
# 基底預設用一般帳號，/app 要屬於 root，程式才不能改動自己的檔案。
USER 0:0
# changelog.json、網頁與照片資料夾都從工作目錄尋找，不可更改。
WORKDIR /app
# 建置時傳入 changelog.json 的 currentVersion，可用 docker image inspect 查到。
ARG ASSETPILOT_VERSION=
ARG SENTRY_RELEASE=
LABEL org.opencontainers.image.title=AssetPilot \
      org.opencontainers.image.source=https://github.com/es94111/AssetPilot \
      org.opencontainers.image.licenses=AGPL-3.0-only \
      org.opencontainers.image.version=$ASSETPILOT_VERSION
ENV NODE_ENV=production \
    PORT=3000 \
    HOSTNAME=0.0.0.0 \
    HOME=/app/data \
    ENV_PATH=/app/data/.env \
    ASSETPILOT_RESTIC_DATA_DIR=/app/data \
    ASSETPILOT_PG_DUMP_19=/usr/local/bin/pg_dump-19 \
    ASSETPILOT_MIGRATION_BACKUP_DIR=/app/data/backups \
    SSL_PATH=/app/data/SSL \
    JWT_EXPIRES=7d \
    APP_JWT_EXPIRES=90d \
    NEXT_PUBLIC_SENTRY_RELEASE=${SENTRY_RELEASE:-$ASSETPILOT_VERSION}

COPY --from=runtime-files /image-files/passwd /etc/passwd
COPY --from=runtime-files /image-files/group /etc/group
# 基底沒有時區資料。Go 內嵌的版本可能較舊，以這一份為準。
COPY --from=backup-tools /usr/share/zoneinfo /usr/share/zoneinfo
COPY --from=backup-tools /backup-tools/bin/ /usr/local/bin/
COPY --from=backup-tools /backup-tools/lib/ /usr/local/lib/assetpilot-backup/
COPY --from=restic /out/restic /usr/local/bin/restic
COPY --from=web /web ./web
# 在 Windows 的資料夾建置時，原始檔的權限會是 777，所以直接指定，網頁也一樣。
COPY --chmod=0644 changelog.json ./changelog.json
COPY --from=server /out/assetpilot /usr/local/bin/assetpilot
COPY --from=runtime-files --chown=1001:1001 /image-files/data ./data
COPY --from=runtime-files --chown=1001:1001 /image-files/uploads ./uploads
VOLUME ["/app/data"]

# 沿用既有資料的權限。程式是 1 號程序，直接接收停止訊號。
USER 1001:1001
EXPOSE 3000
STOPSIGNAL SIGTERM
# 只確認程式有回應，意義和 /api/health 相同：資料庫離線時仍算正常，重新啟動也救不回資料庫。
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --start-interval=2s --retries=3 \
  CMD ["/usr/local/bin/assetpilot", "healthcheck"]
ENTRYPOINT ["/usr/local/bin/assetpilot"]
