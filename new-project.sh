#!/bin/bash
#
# Create a new project and launch Claude Code sandbox to build it.
#
# Usage:
#   ./new-project.sh my-app-name
#   ./new-project.sh my-app-name /path/to/projects
#
# Environment:
#   CLAUDE_SANDBOX_PROJECTS_DIR  — override default projects directory
#
# This will:
#   1. Create the project directory in the projects dir
#   2. Copy the CLAUDE.md template into it
#   3. Open the template for you to customize
#   4. Launch the sandbox
#

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_NAME="${1:?Usage: ./new-project.sh <project-name> [/path/to/projects]}"
PROJECTS_DIR="${2:-${CLAUDE_SANDBOX_PROJECTS_DIR:-$(pwd)}}"
PROJECT_DIR="$PROJECTS_DIR/$PROJECT_NAME"

if [ -d "$PROJECT_DIR" ]; then
    echo "Directory already exists: $PROJECT_DIR"
    echo "Launch sandbox against existing project? (y/n)"
    read -r answer
    if [ "$answer" != "y" ]; then
        exit 0
    fi
else
    mkdir -p "$PROJECT_DIR"
    cp "$SCRIPT_DIR/CLAUDE.md.template" "$PROJECT_DIR/CLAUDE.md"
    echo "Created: $PROJECT_DIR"
    echo ""
    echo "IMPORTANT: Edit $PROJECT_DIR/CLAUDE.md"
    echo "Replace the PROJECT OVERVIEW section with your actual project description."
    echo ""
    echo "Press Enter when ready to launch the sandbox..."
    read -r
fi

# Launch
"$SCRIPT_DIR/run.sh" "$PROJECT_DIR"
