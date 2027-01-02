#!/usr/bin/env bash
# Builds the web app on Cloudflare, whose build image has no Flutter. The
# project's build command (in the Cloudflare dashboard) must be:
#
#   bash cf-build.sh
#
# On your own computer: API_BASE_URL=https://uat-api.vistarlogitek.com bash cf-build.sh
set -euo pipefail

# ---------------------------------------------------------------------------
# The server this build talks to. The same rule in every Vistar app:
#   the live branch         LIVE_SERVER
#   any other branch        UAT, so a preview never writes to production
#   API_BASE_URL is set     that address
#   no branch, no address   the build stops here (and the app refuses it too)
# ---------------------------------------------------------------------------
LIVE_BRANCH="main"
LIVE_SERVER="https://api.vistarlogitek.com"
API_PATH=""  # only the host: the app adds /api/v1/dpl itself
BRANCH="${CF_PAGES_BRANCH:-${WORKERS_CI_BRANCH:-}}"
if [ -z "${API_BASE_URL:-}" ]; then
  case "$BRANCH" in
    "$LIVE_BRANCH") API_BASE_URL="${LIVE_SERVER}${API_PATH}" ;;
    "") echo "!! API_BASE_URL is not set, and this is not a Cloudflare build." >&2; exit 1 ;;
    *) API_BASE_URL="https://uat-api.vistarlogitek.com${API_PATH}" ;;
  esac
fi
API_BASE_URL="${API_BASE_URL%/}"
if [[ ! "$API_BASE_URL" =~ ^https://[A-Za-z0-9.-]+${API_PATH}$ ]]; then
  echo "!! API_BASE_URL must be https://<host>${API_PATH}, not ${API_BASE_URL}" >&2
  exit 1
fi
echo ">> Server: ${API_BASE_URL} (branch ${BRANCH:-none})"

FLUTTER_VERSION="stable"
FLUTTER_DIR="$HOME/flutter"
if [ ! -x "$FLUTTER_DIR/bin/flutter" ]; then
  git clone --depth 1 --branch "$FLUTTER_VERSION" \
    https://github.com/flutter/flutter.git "$FLUTTER_DIR"
fi
export PATH="$FLUTTER_DIR/bin:$PATH"
# The build runs as another user than the one that owns the checkout.
git config --global --add safe.directory "$FLUTTER_DIR" || true

flutter --version
flutter pub get

DEFINES=(--dart-define=API_BASE_URL="${API_BASE_URL}")
# Usage analytics: only when both build variables are set. Never echo the key.
if [ -n "${ET_APP_ID:-}" ] && [ -n "${ET_WRITE_KEY:-}" ]; then
  DEFINES+=(--dart-define=ET_APP_ID="${ET_APP_ID}" --dart-define=ET_WRITE_KEY="${ET_WRITE_KEY}")
  echo ">> Usage analytics on, as ${ET_APP_ID}"
else
  echo ">> Usage analytics off (ET_APP_ID / ET_WRITE_KEY not set)"
fi

flutter build web --release "${DEFINES[@]}"

# Flutter has been seen to fail and still report success.
if [ ! -f build/web/main.dart.js ]; then
  echo "!! The build made no main.dart.js" >&2
  exit 1
fi
echo ">> Done: build/web"
