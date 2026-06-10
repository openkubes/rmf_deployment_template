#!/usr/bin/env bash
# Render all .mmd files to .png via Docker
for f in *.mmd; do
  docker run --rm -u "$(id -u):$(id -g)" \
    -v "$(pwd):/data" \
    minlag/mermaid-cli:latest \
    -i "/data/$f" -o "/data/${f%.mmd}.png"
done
