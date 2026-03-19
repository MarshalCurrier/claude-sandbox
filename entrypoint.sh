#!/bin/bash
# Copy read-only auth files into writable .claude directory
if [ -d /home/builder/.claude-host ]; then
    # Copy credentials, settings, statsig into writable .claude tmpfs
    cp -a /home/builder/.claude-host/. /home/builder/.claude/ 2>/dev/null || true

    # .claude.json lives at ~/.claude.json (symlinked to /tmp/.claude.json)
    # Copy it so Claude Code skips first-run setup wizard
    if [ -f /home/builder/.claude-host/.claude.json ]; then
        cp /home/builder/.claude-host/.claude.json /tmp/.claude.json 2>/dev/null || true
    fi
fi

exec claude "$@"
