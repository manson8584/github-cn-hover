#!/bin/zsh
set -e

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="GitHub 中文提示器"
BUILT_APP="$ROOT_DIR/build/$APP_NAME.app"
INSTALL_APP="/Applications/$APP_NAME.app"

"$ROOT_DIR/build_app.sh" >/dev/null

if [[ -d "$INSTALL_APP" ]]; then
  osascript -e 'tell application "GitHub 中文提示器" to quit' >/dev/null 2>&1 || true
  rm -rf "$INSTALL_APP"
fi

ditto "$BUILT_APP" "$INSTALL_APP"
codesign --verify --deep --strict "$INSTALL_APP"

echo "$INSTALL_APP"
