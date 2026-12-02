#!/bin/bash
# Xcode Cloud runs this right after cloning the repo.
# HoodaRun.xcodeproj is gitignored — it's generated from project.yml with
# XcodeGen — so generate it here before Xcode Cloud looks for the project.
set -euo pipefail

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1

if ! command -v xcodegen >/dev/null 2>&1; then
  brew install xcodegen
fi

cd "$CI_PRIMARY_REPOSITORY_PATH"
xcodegen generate --spec project.yml
