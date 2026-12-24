#!/bin/bash
# ============================================
# 資產管理 - Docker Image 建置腳本
# ============================================
# 使用方式：
#   安裝 Docker 與 Trivy
#   chmod +x build-docker.sh
#   ./build-docker.sh
#
# 建置完成後會產生 asset-manager.tar 檔案
# 可複製到其他電腦執行：
#   docker load -i asset-manager.tar
#   設定 DATABASE_URL 並依 README 啟動 PostgreSQL 與 AssetPilot。
# ============================================

set -euo pipefail

if ! command -v trivy >/dev/null 2>&1; then
  printf '%s\n' '請先安裝 Trivy，再執行映像建置與匯出。' >&2
  exit 1
fi

IMAGE_NAME="asset-manager"
IMAGE_TAG="latest"
OUTPUT_FILE="asset-manager.tar"

echo "===== 開始建置 Docker Image ====="
echo ""

# 建置 Image
echo "[1/3] 建置 ${IMAGE_NAME}:${IMAGE_TAG} ..."
VERSION="$(sed -n 's/^ *"currentVersion": "\([^"]*\)".*/\1/p' changelog.json)"
docker build -f Dockerfile.go --build-arg "ASSETPILOT_VERSION=${VERSION}" -t "${IMAGE_NAME}:${IMAGE_TAG}" .

echo ""
echo "[2/3] 掃描 HIGH 與 CRITICAL 漏洞 ..."
trivy image --image-src docker --scanners vuln --severity HIGH,CRITICAL \
  --ignore-unfixed=false --exit-code 1 "${IMAGE_NAME}:${IMAGE_TAG}"

echo ""
echo "[3/3] 匯出為 ${OUTPUT_FILE} ..."
docker save "${IMAGE_NAME}:${IMAGE_TAG}" -o "${OUTPUT_FILE}"

FILE_SIZE=$(du -h "${OUTPUT_FILE}" | cut -f1)
echo ""
echo "===== 建置完成 ====="
echo "Image: ${IMAGE_NAME}:${IMAGE_TAG}"
echo "檔案:  ${OUTPUT_FILE} (${FILE_SIZE})"
echo ""
echo "在其他電腦上使用："
echo "  1. docker load -i ${OUTPUT_FILE}"
echo "  2. docker run -d \\"
echo "       --name asset-manager \\"
echo "       --restart unless-stopped \\"
echo "       -p 127.0.0.1:3000:3000 \\"
echo "       -v assetpilot-data:/app/data \\"
echo "       -v assetpilot-uploads:/app/uploads \\"
echo "       -e DATABASE_URL \\"
echo "       ${IMAGE_NAME}:${IMAGE_TAG}"
echo ""
echo "  3. 開啟瀏覽器 http://localhost:3000"
