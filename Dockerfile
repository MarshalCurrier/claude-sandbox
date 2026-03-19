FROM node:22-slim

# ── System dependencies ─────────────────────────────────────
# Core: Claude Code + Python dev
# Networking: curl, wget, netcat, dnsutils, iproute2
# Debugging: jq, procps
# Shell: bash, shellcheck
RUN apt-get update && apt-get install -y \
    git curl wget bash python3 python3-pip python3-venv \
    build-essential libffi-dev tini \
    jq netcat-openbsd dnsutils iproute2 iputils-ping \
    procps shellcheck \
    && rm -rf /var/lib/apt/lists/*

# ── Claude Code ──────────────────────────────────────────────
RUN npm install -g @anthropic-ai/claude-code

# ── Playwright + Chromium (baked in for read-only container) ─
ENV PLAYWRIGHT_BROWSERS_PATH=/opt/playwright
RUN npm install -g playwright @playwright/test \
    && npx playwright install --with-deps chromium \
    && chmod -R o+rx /opt/playwright

# ── Node.js dev tools ────────────────────────────────────────
RUN npm install -g eslint prettier

# ── Docker CLI (for use with DinD sidecar, not host Docker) ──
RUN apt-get update && apt-get install -y ca-certificates gnupg \
    && install -m 0755 -d /etc/apt/keyrings \
    && curl -fsSL https://download.docker.com/linux/debian/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg \
    && chmod a+r /etc/apt/keyrings/docker.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/debian $(. /etc/os-release && echo "$VERSION_CODENAME") stable" > /etc/apt/sources.list.d/docker.list \
    && apt-get update && apt-get install -y docker-ce-cli docker-compose-plugin \
    && rm -rf /var/lib/apt/lists/*

# ── Python dev/security tools ────────────────────────────────
RUN pip install --break-system-packages \
    httpie ruff bandit semgrep

# ── Trivy (container/filesystem vulnerability scanner) ───────
RUN curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin

# ── Hadolint (Dockerfile linter) ─────────────────────────────
RUN curl -fsSL -o /usr/local/bin/hadolint \
    https://github.com/hadolint/hadolint/releases/latest/download/hadolint-Linux-x86_64 \
    && chmod +x /usr/local/bin/hadolint

# ── Create non-root builder user ─────────────────────────────
RUN useradd -m -s /bin/bash builder

# Give builder ownership of writable dirs
RUN mkdir -p /home/builder/.npm-global \
             /home/builder/.cache \
             /home/builder/.local \
             /home/builder/.claude \
             /home/builder/.claude-host \
    && chown -R builder:builder /home/builder

# Symlink .claude.json to writable /tmp (Claude Code writes config here)
RUN ln -s /tmp/.claude.json /home/builder/.claude.json \
    && chown -h builder:builder /home/builder/.claude.json

# Copy entrypoint
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

USER builder

# Configure npm for user-local installs
ENV NPM_CONFIG_PREFIX=/home/builder/.npm-global
ENV PATH="/home/builder/.npm-global/bin:/home/builder/.local/bin:${PATH}"
ENV NODE_PATH="/usr/local/lib/node_modules"

WORKDIR /home/builder/project

ENTRYPOINT ["entrypoint.sh"]
