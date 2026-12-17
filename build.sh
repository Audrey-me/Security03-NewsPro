#!/bin/bash
# Puts the Lambda code and its libraries in terraform/build/package. Run it before terraform plan.
set -euo pipefail
cd "$(dirname "$0")"

PACKAGE=terraform/build/package
rm -rf "$PACKAGE"
mkdir -p "$PACKAGE"

# Download the Linux versions that Lambda needs, not the Mac ones.
python3 -m pip install --quiet --disable-pip-version-check --no-compile \
  --requirement lambda/requirements.txt --target "$PACKAGE" \
  --platform manylinux2014_aarch64 --platform manylinux_2_28_aarch64 \
  --implementation cp --python-version 3.13 --only-binary=:all:

cp lambda/main.py lambda/feeds.yaml "$PACKAGE"
echo "Built $PACKAGE ($(du -sh "$PACKAGE" | cut -f1))"
