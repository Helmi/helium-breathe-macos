#!/bin/bash -eux

# Simple script for setting up all toolchain dependencies for building Helium on macOS

brew install coreutils zstd libarchive --overwrite

# Apple's tar delegates zstd to a child that fails on Chromium 159 archives.
# Homebrew libarchive has native zstd support; use it in subsequent CI steps.
echo "$(brew --prefix libarchive)/bin" >> "$GITHUB_PATH"

if ! command -v sccache 2>&1 >/dev/null; then
  brew install sccache --overwrite
fi

# Install Python dependencies from PyPI
pip3 install requests pillow --break-system-packages
