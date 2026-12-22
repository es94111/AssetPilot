# syntax=docker/dockerfile:1.7

# MUST-9：固定同時支援 AMD64 與 ARM64 的基底索引。
FROM node:24-trixie-slim@sha256:83079001d4ca6bf276035aa1c7b819b9542fc87a858a4fdc52ccc014bbf92143 AS node-build
FROM cgr.dev/chainguard/glibc-dynamic:latest@sha256:8d154854285799e1f29d173513103a977f92d5445dd67477cda6d81c63f6042d AS node-runtime

# MUST-1、MUST-4、MUST-11：備份功能只攜帶 Restic、匯出與還原工具及必要函式庫。
FROM node-build AS backup-tools
ARG TARGETARCH
# MUST-3、MUST-13：工具及套件索引留在建置階段。
RUN set -eu; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates curl patchelf; \
    curl --fail --silent --show-error --location --retry 3 --retry-all-errors --max-time 60 \
      'https://www.postgresql.org/media/keys/ACCC4CF8.asc' -o /usr/share/keyrings/assetpilot-pgdg.asc; \
    printf '%s  %s\n' '0144068502a1eddd2a0280ede10ef607d1ec592ce819940991203941564e8e76' \
      /usr/share/keyrings/assetpilot-pgdg.asc | sha256sum --check; \
    printf '%s\n' 'deb [signed-by=/usr/share/keyrings/assetpilot-pgdg.asc] https://apt.postgresql.org/pub/repos/apt trixie-pgdg main' \
      > /etc/apt/sources.list.d/assetpilot-pgdg.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends postgresql-client-17 postgresql-client-19; \
    rm -rf /var/lib/apt/lists/*; \
    case "$TARGETARCH" in \
      amd64) go_checksum=174b28eaedab04ef98bf14ee72d24122d14f66fcde618c76028b61d9f88fff91 ;; \
      arm64) go_checksum=6646f0fca41f88090aef3ebbfc2b93a80b33c329f16f8a140302809eea0ebbdb ;; \
      *) exit 1 ;; \
    esac; \
    mkdir -p /backup-tools/bin /backup-tools/lib; \
    curl --fail --silent --show-error --location --retry 3 --retry-all-errors --max-time 120 \
      "https://go.dev/dl/go1.27.5.linux-${TARGETARCH}.tar.gz" -o /tmp/go.tar.gz; \
    printf '%s  %s\n' "$go_checksum" /tmp/go.tar.gz | sha256sum --check; \
    tar -C /usr/local -xzf /tmp/go.tar.gz; \
    export PATH="/usr/local/go/bin:$PATH"; \
    # Use the signed upstream Restic 0.20.0 source release and its release build script. \
    curl --fail --silent --show-error --location --retry 3 --retry-all-errors --max-time 120 \
      'https://github.com/restic/restic/releases/download/v0.20.0/restic-0.20.0.tar.gz' -o /tmp/restic-0.20.0.tar.gz; \
    printf '%s  %s\n' '7def5bbe05e62640f7b030b865b6f304701fd876f7836f5a6a603b56e1f4e30a' /tmp/restic-0.20.0.tar.gz | sha256sum --check; \
    mkdir -p /tmp/restic-source; \
    tar -xzf /tmp/restic-0.20.0.tar.gz -C /tmp/restic-source --strip-components=1; \
    cd /tmp/restic-source; \
    go mod edit -require=golang.org/x/net@v0.64.0; \
    GOTOOLCHAIN=local GOSUMDB=sum.golang.org GOPROXY=https://proxy.golang.org,direct go mod download golang.org/x/net@v0.64.0; \
    GOTOOLCHAIN=local GOSUMDB=sum.golang.org GOPROXY=https://proxy.golang.org,direct GOFLAGS=-mod=mod \
      go run build.go --goos linux --goarch "$TARGETARCH" --output /backup-tools/bin/restic; \
    go version -m /backup-tools/bin/restic | grep -F 'go1.27.5'; \
    go version -m /backup-tools/bin/restic | awk '$1 == "dep" && $2 == "golang.org/x/net" && $3 == "v0.64.0" { found = 1 } END { exit !found }'; \
    chmod 0755 /backup-tools/bin/restic; \
    cd /; \
    rm -rf /tmp/restic-source /tmp/restic-0.20.0.tar.gz /tmp/go.tar.gz /usr/local/go; \
    cp /usr/lib/postgresql/17/bin/pg_dump /usr/lib/postgresql/17/bin/pg_restore /backup-tools/bin/; \
    cp /usr/lib/postgresql/19/bin/pg_dump /backup-tools/bin/pg_dump-19; \
    cp /usr/lib/postgresql/19/bin/pg_restore /backup-tools/bin/pg_restore-19; \
    ldd /backup-tools/bin/pg_dump* /backup-tools/bin/pg_restore* > /tmp/backup-libraries; \
    awk '/=> \// && !seen[$1]++ { print $1, $3 }' /tmp/backup-libraries | while read -r name library; do \
      case "$name" in libc.so.*|libm.so.*|libpthread.so.*|libdl.so.*|librt.so.*|libresolv.so.*|libutil.so.*) continue ;; esac; \
      cp -L "$library" "/backup-tools/lib/$name"; \
    done; \
    rm /tmp/backup-libraries; \
    for tool in pg_dump pg_restore pg_dump-19 pg_restore-19; do \
      patchelf --force-rpath --set-rpath '$ORIGIN/../lib/assetpilot-backup' "/backup-tools/bin/$tool"; \
    done; \
    /backup-tools/bin/restic version

# MUST-12、MUST-14、MUST-15：原始碼改動不會重跑 npm ci。
FROM node-build AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN --mount=type=cache,target=/root/.npm npm ci

FROM node-build AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY . .
ENV NEXT_TELEMETRY_DISABLED=1 \
    NODE_ENV=production \
    ENV_PATH=/tmp/assetpilot-build-env/.env
# Sentry source map 上傳（選用）：org／project／release 為非機密 build arg。
# DSN 不進映像：啟用與否由部署者 runtime 環境變數 SENTRY_DSN 決定，
# 公開映像預設停用，自托管者不會把診斷資料送到發行者的 Sentry 專案。
ARG SENTRY_ORG=
ARG SENTRY_PROJECT=
ARG SENTRY_RELEASE=
ENV SENTRY_ORG=$SENTRY_ORG \
    SENTRY_PROJECT=$SENTRY_PROJECT \
    SENTRY_RELEASE=$SENTRY_RELEASE
# MUST-3、MUST-6：模組分析產生的機密只寫入建置步驟的記憶體。
# SENTRY_AUTH_TOKEN 只經 BuildKit secret mount 進入建置步驟（不進映像層
# 與 history）；未提供 secret 時跳過 source map 上傳，建置照常成功。
RUN --mount=type=tmpfs,target=/tmp/assetpilot-build-env \
    --mount=type=secret,id=sentry_auth_token,required=false \
    sh -c 'if [ -s /run/secrets/sentry_auth_token ]; then SENTRY_AUTH_TOKEN="$(cat /run/secrets/sentry_auth_token)"; export SENTRY_AUTH_TOKEN; fi; npm run build'

# 維運工具可另行建置，沿用 UID 1001 讀寫既有資料磁碟區。
FROM builder AS maintenance
ENV ENV_PATH=/app/data/.env \
    SSL_PATH=/app/data/SSL \
    ASSETPILOT_MIGRATION_BACKUP_DIR=/app/data/backups
RUN groupadd --gid 1001 nodejs \
    && useradd --uid 1001 --gid 1001 --home-dir /app/data --no-create-home nextjs \
    && install -d -o 1001 -g 1001 /app/data
VOLUME ["/app/data"]
USER 1001:1001

# 在建置階段準備執行帳號與可寫目錄，distroless 階段無須 shell。
FROM node-build AS runtime-files
WORKDIR /image-files
COPY --from=node-runtime /etc/passwd /etc/group ./
RUN printf '%s\n' 'nextjs:x:1001:1001:AssetPilot:/app/data:/sbin/nologin' >> passwd \
    && printf '%s\n' 'nodejs:x:1001:' >> group \
    && mkdir -p 'data/SSL/Origin Certificates' cache uploads

# MUST-1、MUST-2、MUST-4、MUST-11：僅放 Node 執行環境、應用產物與動態相依。
FROM node-runtime AS runner
WORKDIR /app
ENV NODE_ENV=production \
    PORT=3000 \
    HOSTNAME=0.0.0.0 \
    HOME=/app/data \
    NEXT_TELEMETRY_DISABLED=1 \
    ENV_PATH=/app/data/.env \
    ASSETPILOT_RESTIC_DATA_DIR=/app/data \
    ASSETPILOT_PG_DUMP_19=/usr/local/bin/pg_dump-19 \
    SSL_PATH=/app/data/SSL \
    JWT_EXPIRES=7d \
    APP_JWT_EXPIRES=90d \
    GOOGLE_CLIENT_ID=

COPY --from=runtime-files /image-files/passwd /etc/passwd
COPY --from=runtime-files /image-files/group /etc/group
# Node 自帶 TLS 實作。基底提供 Node 與 Sharp 使用的 glibc、libstdc++ 與 CA 憑證。
COPY --from=node-build /usr/local/bin/node /usr/local/bin/node
COPY --from=backup-tools /backup-tools/bin/ /usr/local/bin/
COPY --from=backup-tools /backup-tools/lib/ /usr/local/lib/assetpilot-backup/
COPY --from=builder /app/build/standalone ./
COPY --from=builder /app/public ./public
COPY --from=builder /app/build/static ./build/static
# worker_threads 與版本 API 使用實體路徑。
COPY --from=builder /app/lib/pgSyncWorker.cjs ./lib/pgSyncWorker.cjs
COPY --from=builder /app/changelog.json ./changelog.json

# PostgreSQL runtime uses worker_threads require() to keep pg out of the edge/instrumentation bundle,
# so Next.js standalone tracing cannot discover these packages automatically.
COPY --from=builder /app/node_modules/pg ./node_modules/pg
COPY --from=builder /app/node_modules/pg-cloudflare ./node_modules/pg-cloudflare
COPY --from=builder /app/node_modules/pg-connection-string ./node_modules/pg-connection-string
COPY --from=builder /app/node_modules/pg-int8 ./node_modules/pg-int8
COPY --from=builder /app/node_modules/pg-pool ./node_modules/pg-pool
COPY --from=builder /app/node_modules/pg-protocol ./node_modules/pg-protocol
COPY --from=builder /app/node_modules/pg-types ./node_modules/pg-types
COPY --from=builder /app/node_modules/pgpass ./node_modules/pgpass
COPY --from=builder /app/node_modules/postgres-array ./node_modules/postgres-array
COPY --from=builder /app/node_modules/postgres-bytea ./node_modules/postgres-bytea
COPY --from=builder /app/node_modules/postgres-date ./node_modules/postgres-date
COPY --from=builder /app/node_modules/postgres-interval ./node_modules/postgres-interval
COPY --from=builder /app/node_modules/split2 ./node_modules/split2
COPY --from=builder /app/node_modules/xtend ./node_modules/xtend
# web-push（Web Push 推播，issue #257）以動態 import 延遲載入，Next.js standalone
# tracing 抓不到這條路徑，需手動複製本體與完整相依套件（含
# http_ece 加密實作、jws/jwa/ecdsa-sig-formatter 為 VAPID 簽章、
# https-proxy-agent 為代理支援）。漏掉任何一個都會在發送時才以 MODULE_NOT_FOUND 失敗。
COPY --from=builder /app/node_modules/web-push ./node_modules/web-push
COPY --from=builder /app/node_modules/http_ece ./node_modules/http_ece
COPY --from=builder /app/node_modules/jws ./node_modules/jws
COPY --from=builder /app/node_modules/jwa ./node_modules/jwa
COPY --from=builder /app/node_modules/ecdsa-sig-formatter ./node_modules/ecdsa-sig-formatter
COPY --from=builder /app/node_modules/buffer-equal-constant-time ./node_modules/buffer-equal-constant-time
COPY --from=builder /app/node_modules/safe-buffer ./node_modules/safe-buffer
COPY --from=builder /app/node_modules/asn1.js ./node_modules/asn1.js
COPY --from=builder /app/node_modules/bn.js ./node_modules/bn.js
COPY --from=builder /app/node_modules/inherits ./node_modules/inherits
COPY --from=builder /app/node_modules/minimalistic-assert ./node_modules/minimalistic-assert
COPY --from=builder /app/node_modules/safer-buffer ./node_modules/safer-buffer
COPY --from=builder /app/node_modules/https-proxy-agent ./node_modules/https-proxy-agent
COPY --from=builder /app/node_modules/proxy-agent-negotiate ./node_modules/proxy-agent-negotiate
COPY --from=builder /app/node_modules/agent-base ./node_modules/agent-base
COPY --from=builder /app/node_modules/debug ./node_modules/debug
COPY --from=builder /app/node_modules/ms ./node_modules/ms
COPY --from=builder /app/node_modules/minimist ./node_modules/minimist

# sharp（交易照片壓縮）為 serverExternalPackages，於 runtime require，需手動複製其
# 本體與相依：平台專屬原生套件（@img/sharp-linux-*、libvips、@img/colour）、
# detect-libc、semver。
COPY --from=builder /app/node_modules/sharp ./node_modules/sharp
COPY --from=builder /app/node_modules/@img ./node_modules/@img
COPY --from=builder /app/node_modules/detect-libc ./node_modules/detect-libc
COPY --from=builder /app/node_modules/semver ./node_modules/semver

COPY --from=runtime-files --chown=1001:1001 /image-files/data ./data
COPY --from=runtime-files --chown=1001:1001 /image-files/cache ./build/cache
COPY --from=runtime-files --chown=1001:1001 /image-files/uploads ./uploads
VOLUME ["/app/data"]

# MUST-8、MUST-16、MUST-17：保留既有資料權限，讓 Next.js 直接接收停止訊號。
USER 1001:1001
EXPOSE 3000
STOPSIGNAL SIGTERM
ENTRYPOINT ["/usr/local/bin/node"]
CMD ["server.js"]
