#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
if [ -f .env ]; then
  set -a
  source .env
  set +a
fi

echo "Building TypeScript and starting BLE Mesh Gateway..."
npm run build
exec node dist/index.js
