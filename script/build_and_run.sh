#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="legado_ios"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/build/macos/Build/Products/Debug/$APP_NAME.app"

kill_existing() {
  pkill -x "$APP_NAME" >/dev/null 2>&1 || true
  pkill -f "$APP_BUNDLE/Contents/MacOS/$APP_NAME" >/dev/null 2>&1 || true
}

build_app() {
  (
    cd "$ROOT_DIR"
    flutter build macos --debug \
      --dart-define=LEGADO_E2E_MODE=true \
      --dart-define=LEGADO_E2E_START_WEB_SERVICE=true \
      --dart-define=LEGADO_E2E_WEB_SERVICE_PORT=1122
  )
}

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

kill_existing
build_app

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --verify|verify)
    open_app
    for _ in {1..30}; do
      if pgrep -x "$APP_NAME" >/dev/null &&
        curl -fsS "http://127.0.0.1:1122/api/system/health" >/dev/null; then
        exit 0
      fi
      sleep 1
    done
    echo "$APP_NAME did not become healthy on http://127.0.0.1:1122" >&2
    exit 1
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
