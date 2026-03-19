#!/bin/bash
# Build the Claude Code sandbox image
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
docker build -t claude-sandbox "$SCRIPT_DIR"
