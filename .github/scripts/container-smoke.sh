#!/usr/bin/env bash
# 檢查 v7 的映像（Dockerfile.go）。全部在容器外執行，只看對外的行為，映像裡不需要 Node 或 shell。
# 項目與實作在 server/cmd/acceptance。v6 的映像使用 container-smoke-v6.sh。
#
# usage: container-smoke.sh IMAGE PLATFORM [其他參數，例如 -run start,upgrade]
set -euo pipefail

image="${1:?usage: container-smoke.sh IMAGE PLATFORM}"
platform="${2:?set the expected linux/amd64 or linux/arm64 platform}"
shift 2

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../server"
# 程式自己也會放進測試容器執行，所以不能依賴主機的函式庫。
CGO_ENABLED=0 go run ./cmd/acceptance -image "$image" -platform "$platform" "$@"
