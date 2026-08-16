#!/usr/bin/env bash
# Runs the app with its configuration. See run.ps1 for the reasoning.
set -euo pipefail
MODE="${1:-debug}"

if [ ! -f env.json ]; then
  echo "env.json is missing. Copying env.example.json..."
  cp env.example.json env.json
  echo "Fill in env.json, then run this again."
  exit 1
fi

flutter run --"$MODE" --dart-define-from-file=env.json
