#!/usr/bin/env bash
# Cloudflare Workers/Pages build step for the Flutter web app.
# Installs the Flutter SDK on a fresh build runner (Cloudflare's
# image doesn't include it) and produces a release web build at
# build/web, which wrangler.toml then deploys.
set -euo pipefail

FLUTTER_DIR="${FLUTTER_DIR:-$HOME/flutter}"
# Pinned Flutter release (a git tag of flutter/flutter). Keep it in step with
# the SDK the team builds with locally: pubspec.lock and the committed
# Riverpod *.g.dart files were made with it. Building on whatever "stable" is
# today re-resolves packages; Flutter 3.50.1 pulled in riverpod 3.4, whose
# changed runBuild() broke the generated code (Dec 2026 deploy failure).
# Override with the FLUTTER_VERSION build variable; raise it deliberately,
# together with `flutter pub upgrade` and `dart run build_runner build`.
FLUTTER_VERSION="${FLUTTER_VERSION:-3.41.4}"

if [ ! -d "$FLUTTER_DIR" ]; then
  echo ">>> Cloning Flutter SDK $FLUTTER_VERSION into $FLUTTER_DIR"
  git clone --depth 1 -b "$FLUTTER_VERSION" \
    https://github.com/flutter/flutter.git "$FLUTTER_DIR"
fi

export PATH="$FLUTTER_DIR/bin:$FLUTTER_DIR/bin/cache/dart-sdk/bin:$PATH"

flutter --version
flutter config --no-analytics --no-cli-animations
flutter pub get
# Usage analytics (lib/core/telemetry/telemetry.dart): on only when both
# Cloudflare build variables are set; ET_BASE_URL optional (UAT previews).
DEFINES=()
if [ -n "${ET_APP_ID:-}" ] && [ -n "${ET_WRITE_KEY:-}" ]; then
  DEFINES+=(--dart-define=ET_APP_ID="${ET_APP_ID}" --dart-define=ET_WRITE_KEY="${ET_WRITE_KEY}")
  [ -n "${ET_BASE_URL:-}" ] && DEFINES+=(--dart-define=ET_BASE_URL="${ET_BASE_URL}")
  echo ">>> Usage analytics on, as ${ET_APP_ID}"
else
  echo ">>> Usage analytics off (ET_APP_ID / ET_WRITE_KEY not set)"
fi
# The server address: production, unless API_BASE_URL is set (for a test site).
# Only the host, https://host: the app adds /api/v1/dpl itself.
if [ -n "${API_BASE_URL:-}" ]; then
  if [[ ! "${API_BASE_URL}" =~ ^https://[A-Za-z0-9.-]+$ ]]; then
    echo "!! API_BASE_URL must be https://host without a path" >&2
    exit 1
  fi
  DEFINES+=(--dart-define=API_BASE_URL="${API_BASE_URL}")
  echo ">>> Server: ${API_BASE_URL}"
fi
flutter build web --release ${DEFINES[@]+"${DEFINES[@]}"}
