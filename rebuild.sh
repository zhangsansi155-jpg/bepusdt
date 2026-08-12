#!/usr/bin/env bash
set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
CONTAINER_NAME="${CONTAINER_NAME:-my-bepusdt}"
IMAGE_NAME="${IMAGE_NAME:-bepusdt:local}"
HOST_PORT="${HOST_PORT:-8080}"
DATA_DIR="${DATA_DIR:-$APP_DIR/data}"
REMOTE_URL="${REMOTE_URL:-https://github.com/zhangsansi155-jpg/bepusdt.git}"
BRANCH="${BRANCH:-main}"

cd "$APP_DIR"

echo "==> 工作目录: $APP_DIR"
echo "==> 容器名: $CONTAINER_NAME"
echo "==> 镜像名: $IMAGE_NAME"

if [ -d .git ]; then
  echo "==> 拉取最新代码 ($BRANCH)"
  git remote set-url origin "$REMOTE_URL" || true
  git fetch origin "$BRANCH"
  git checkout "$BRANCH"
  git reset --hard "origin/$BRANCH"
else
  echo "==> 当前目录不是 git 仓库，跳过拉取"
fi

VERSION="$(git rev-parse --short=7 HEAD 2>/dev/null || echo unknown)"
echo "==> 构建版本: $VERSION"

echo "==> 构建镜像"
docker build -f dockerfile -t "$IMAGE_NAME" --build-arg "VERSION=$VERSION" .

EXISTING_ID="$(docker ps -aq --filter "name=^/${CONTAINER_NAME}$" || true)"
HOST_DATA=""

if [ -n "$EXISTING_ID" ]; then
  echo "==> 读取旧容器数据挂载"
  HOST_DATA="$(docker inspect "$CONTAINER_NAME" --format '{{range .Mounts}}{{if eq .Destination "/var/lib/bepusdt"}}{{.Source}}{{end}}{{end}}' 2>/dev/null || true)"

  if [ -z "$HOST_DATA" ]; then
    echo "==> 旧容器无挂载，导出数据到 $DATA_DIR"
    mkdir -p "$DATA_DIR"
    docker stop "$CONTAINER_NAME" || true
    docker cp "${CONTAINER_NAME}:/var/lib/bepusdt/." "$DATA_DIR/" || true
    HOST_DATA="$DATA_DIR"
  else
    echo "==> 复用数据目录: $HOST_DATA"
    docker stop "$CONTAINER_NAME" || true
  fi

  BACKUP_NAME="${CONTAINER_NAME}.old.$(date +%Y%m%d%H%M%S)"
  echo "==> 旧容器改名为: $BACKUP_NAME"
  docker rename "$CONTAINER_NAME" "$BACKUP_NAME"
else
  mkdir -p "$DATA_DIR"
  HOST_DATA="$DATA_DIR"
  echo "==> 无旧容器，使用数据目录: $HOST_DATA"
fi

echo "==> 启动新容器"
docker run -d \
  --name "$CONTAINER_NAME" \
  --restart=unless-stopped \
  -p "${HOST_PORT}:8080" \
  -v "${HOST_DATA}:/var/lib/bepusdt" \
  "$IMAGE_NAME"

sleep 2
echo "==> 容器状态"
docker ps --filter "name=^/${CONTAINER_NAME}$"
echo "==> 最近日志"
docker logs --tail 50 "$CONTAINER_NAME" || true

HTTP_CODE="$(curl -sS -o /dev/null -w "%{http_code}" "http://127.0.0.1:${HOST_PORT}/" || echo fail)"
echo "==> 本地探测: HTTP $HTTP_CODE"
echo "==> 重建完成"
