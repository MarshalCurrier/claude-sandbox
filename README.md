# Claude Code Sandbox

Run Claude Code in a hardened Docker container. Uses your existing `claude login` session — no API key needed.

## First-time setup

```bash
# 1. Log in to Claude (if you haven't already)
claude login

# 2. Build the sandbox image
cd C:/Users/marsh/git-projects/personal/claude-sandbox
./sandbox build
```

**Optional:** Add to your PATH so `sandbox` works from anywhere:

```bash
echo 'export PATH="$PATH:C:/Users/marsh/git-projects/personal/claude-sandbox"' >> ~/.bashrc
source ~/.bashrc
```

## Usage

### Interactive menu

```bash
sandbox
```

Shows status (image built, Claude logged in, gitconfig found) and lets you pick what to do — with or without a database.

### Launch in current directory

```bash
sandbox .               # no database
sandbox --db .          # with PostgreSQL
```

### Launch in a specific directory

```bash
sandbox /path/to/project
sandbox --db /path/to/project
```

### Create a new project (guided)

```bash
sandbox new my-app
sandbox new my-app /path/to/parent
```

Walks you through project description, tech stack, auth, Docker Compose, and whether to include a live PostgreSQL database.

### Rebuild the image

```bash
sandbox build
```

## PostgreSQL database (`--db`)

The `--db` flag starts a PostgreSQL 16 container alongside the sandbox on a shared Docker network. Claude Code gets connection details injected as environment variables:

| Variable | Value |
|----------|-------|
| `DATABASE_URL` | `postgresql+asyncpg://sandbox:sandbox@claude-sandbox-postgres:5432/sandbox` |
| `DATABASE_URL_SYNC` | `postgresql://sandbox:sandbox@claude-sandbox-postgres:5432/sandbox` |
| `POSTGRES_HOST` | `claude-sandbox-postgres` |
| `POSTGRES_PORT` | `5432` |
| `POSTGRES_USER` | `sandbox` |
| `POSTGRES_PASSWORD` | `sandbox` |
| `POSTGRES_DB` | `sandbox` |

Claude Code can run Alembic migrations, seed data, and run tests against a real database. PostgreSQL is automatically stopped and the network is cleaned up when the sandbox exits (including Ctrl+C).

The sandbox container stays fully hardened — PostgreSQL runs in its own separate container.

## How authentication works

The sandbox mounts your host's `~/.claude/.credentials.json` read-only into the container. Claude Code authenticates using your existing login session.

**What gets mounted:**
- `~/.claude/.credentials.json` — auth token (read-only)
- `~/.claude/settings.json` — permissions config (read-only, if present)

**What does NOT get mounted:**
- The rest of `~/.claude/` (history, cache, codebase-index.db, etc.)

If your session expires, exit the sandbox, run `claude login` on your host, and relaunch.

## Security

| Control | Effect |
|---------|--------|
| `--read-only` | Root filesystem is immutable |
| `--cap-drop=ALL` | No Linux capabilities |
| `--security-opt no-new-privileges` | No privilege escalation |
| `--init` | Tini as PID 1, reaps zombies |
| `--tmpfs /tmp /run .cache .local .npm-global .config` | Ephemeral scratch, wiped on exit |
| `--memory=4g --cpus=2` | Resource limits |
| Non-root user | Runs as `builder` (uid 1000) |

### What's accessible

| Can access | Cannot access |
|------------|---------------|
| Project directory (rw) | Home directory |
| Claude credentials (ro) | Full ~/.claude directory |
| .gitconfig (ro, if present) | Other projects |
| Git, Python, Node, npm, pip | Docker / docker-compose |
| PostgreSQL (if --db) | kubectl / k8s cluster |
| /tmp (ephemeral) | SSH keys (unless mounted) |
| Outbound network (default) | Host filesystem |

## How the build plan works

When you create a new project, `sandbox new` generates a `CLAUDE.md` in the project directory. This file tells Claude Code:

1. **What to build** — your project description and tech stack
2. **Build order** — 11 sequential milestones from scaffolding to final review
3. **Verification gates** — Claude self-checks after each milestone before proceeding
4. **Coding rules** — naming conventions, error handling, security requirements
5. **Role simulation** — at the final milestone, Claude reviews the codebase from 5 perspectives (Architect, Backend Engineer, Frontend Engineer, Security Reviewer, QA Engineer)

This is a structured single-agent workflow — one Claude Code session following a phased plan. You stay in the loop and can steer it at any point.

## Files

| File | Purpose |
|------|---------|
| `sandbox` | Single entry point — menu, launcher, project creator, DB management |
| `Dockerfile` | Container image (Node + Python + Claude Code) |
| `CLAUDE.md.template` | Base template for generated build plans |
| `build.sh` | Standalone image build (used by `sandbox build`) |
| `run.sh` | Standalone launcher with `--db` support |
