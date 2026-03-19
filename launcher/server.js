const express = require("express");
const http = require("http");
const path = require("path");
const fs = require("fs");
const os = require("os");
const WebSocket = require("ws");
const pty = require("node-pty");

const app = express();
const server = http.createServer(app);
const wss = new WebSocket.Server({ server });

const PORT = process.env.LAUNCHER_PORT || 3333;
const GIT_PROJECTS = path.join(os.homedir(), "git-projects");
const SANDBOX_PATH = path.resolve(__dirname, "..", "sandbox");
const TEMPLATE_PATH = path.resolve(__dirname, "..", "CLAUDE.md.template");

// How long (ms) after last output before we consider Claude "waiting for input"
const IDLE_THRESHOLD_MS = 4000;

app.use(express.static(path.join(__dirname, "public")));
app.use(express.json());

// Returns the project tree: { personal: [...], work: [...] }
app.get("/api/projects", (req, res) => {
  const tree = {};
  try {
    const categories = fs.readdirSync(GIT_PROJECTS, { withFileTypes: true });
    for (const cat of categories) {
      if (!cat.isDirectory()) continue;
      const catPath = path.join(GIT_PROJECTS, cat.name);
      const projects = fs
        .readdirSync(catPath, { withFileTypes: true })
        .filter((d) => d.isDirectory())
        .map((d) => {
          const projPath = path.join(catPath, d.name);
          const hasClaude = fs.existsSync(path.join(projPath, "CLAUDE.md"));
          const hasGit = fs.existsSync(path.join(projPath, ".git"));
          const hasDocker = fs.existsSync(
            path.join(projPath, "docker-compose.yml")
          );
          return {
            name: d.name,
            path: projPath,
            hasClaude,
            hasGit,
            hasDocker,
          };
        })
        .sort((a, b) => a.name.localeCompare(b.name));
      tree[cat.name] = projects;
    }
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
  res.json(tree);
});

// Returns available categories (subdirs of ~/git-projects)
app.get("/api/categories", (req, res) => {
  try {
    const cats = fs
      .readdirSync(GIT_PROJECTS, { withFileTypes: true })
      .filter((d) => d.isDirectory())
      .map((d) => d.name)
      .sort();
    res.json(cats);
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
});

// Tech stack presets (mirrors sandbox create_project)
const STACK_PRESETS = {
  "fastapi-vue-mongo": {
    backend: "FastAPI (Python 3.11+)", frontend: "Vue 3 + Vite",
    database: "MongoDB", odm: "Beanie",
    backendTest: "pytest + httpx", frontendTest: "Vitest",
  },
  "fastapi-vue-postgres": {
    backend: "FastAPI (Python 3.11+)", frontend: "Vue 3 + Vite",
    database: "PostgreSQL", odm: "SQLAlchemy 2.0",
    backendTest: "pytest + httpx", frontendTest: "Vitest",
  },
  "express-react-mongo": {
    backend: "Express.js (Node 20+)", frontend: "React 18 + Vite",
    database: "MongoDB", odm: "Mongoose",
    backendTest: "Jest + Supertest", frontendTest: "Vitest",
  },
  "django-vue-postgres": {
    backend: "Django 5 (Python 3.11+)", frontend: "Vue 3 + Vite",
    database: "PostgreSQL", odm: "Django ORM",
    backendTest: "pytest-django", frontendTest: "Vitest",
  },
  custom: {
    backend: "(edit CLAUDE.md)", frontend: "(edit CLAUDE.md)",
    database: "(edit CLAUDE.md)", odm: "(edit CLAUDE.md)",
    backendTest: "(edit CLAUDE.md)", frontendTest: "(edit CLAUDE.md)",
  },
};

// Create a new project
app.post("/api/projects", (req, res) => {
  const { name, category, description, stack, includeAuth, includeDocker } = req.body;

  if (!name || !category) {
    return res.status(400).json({ error: "name and category are required" });
  }

  // Validate project name (alphanumeric, hyphens, underscores)
  if (!/^[a-zA-Z0-9_-]+$/.test(name)) {
    return res.status(400).json({ error: "Project name must be alphanumeric (hyphens and underscores allowed)" });
  }

  const catPath = path.join(GIT_PROJECTS, category);
  const projPath = path.join(catPath, name);

  // Ensure category dir exists
  if (!fs.existsSync(catPath)) {
    fs.mkdirSync(catPath, { recursive: true });
  }

  if (fs.existsSync(projPath)) {
    return res.status(409).json({ error: "Project already exists" });
  }

  try {
    fs.mkdirSync(projPath, { recursive: true });

    // Generate CLAUDE.md from template
    const preset = STACK_PRESETS[stack] || STACK_PRESETS["fastapi-vue-mongo"];
    const desc = description || "A web application. (Update this description in CLAUDE.md)";

    let claudeMd;
    if (fs.existsSync(TEMPLATE_PATH)) {
      claudeMd = fs.readFileSync(TEMPLATE_PATH, "utf-8");
      // Apply substitutions
      claudeMd = claudeMd.replace(
        /Build a web application that allows users to create accounts.*persistent MongoDB storage, and a responsive Vue 3 UI\./s,
        desc
      );
      claudeMd = claudeMd.replace(/Replace this section with your actual project description[^\n]*/g, "");
      claudeMd = claudeMd.replace(/FastAPI \(Python 3\.11\+\)/g, preset.backend);
      claudeMd = claudeMd.replace(/Vue 3 \+ Vite/g, preset.frontend);
      claudeMd = claudeMd.replace(/MongoDB/g, preset.database);
      claudeMd = claudeMd.replace(/Beanie/g, preset.odm);
      claudeMd = claudeMd.replace(/pytest \+ httpx/g, preset.backendTest);
      claudeMd = claudeMd.replace(/Vitest/g, preset.frontendTest);
    } else {
      claudeMd = `# Project Build Instructions\n\n## PROJECT OVERVIEW\n\n${desc}\n\n## CODING RULES\n\n- Use async/await everywhere\n- All API routes must include error handling\n- Validate all user inputs\n`;
    }

    fs.writeFileSync(path.join(projPath, "CLAUDE.md"), claudeMd);

    // Create .gitignore
    fs.writeFileSync(
      path.join(projPath, ".gitignore"),
      "node_modules/\n__pycache__/\n*.pyc\n.env\n.venv/\ndist/\nbuild/\n.DS_Store\n*.egg-info/\n.pytest_cache/\ncoverage/\n"
    );

    res.json({
      name,
      path: projPath,
      hasClaude: true,
      hasGit: false,
      hasDocker: false,
    });
  } catch (err) {
    return res.status(500).json({ error: err.message });
  }
});

// Patterns that indicate Claude is waiting for user input
const INPUT_PATTERNS = [
  /\(y\/n\)/i,
  /\(Y\/n\)/,
  /\(yes\/no\)/i,
  /\[Y\/n\]/,
  /\[y\/N\]/,
  /Press Enter/i,
  /Do you want to/i,
  /Would you like/i,
  /Are you sure/i,
  /Allow\s/,
  /Deny\s/,
  /\? \(Use arrow/,
  />\s*$/,                  // Claude Code prompt
  /\$\s*$/,                 // Shell prompt
  /approve or deny/i,
];

function stripAnsi(str) {
  return str.replace(/\x1b\[[0-9;]*[a-zA-Z]/g, "").replace(/\x1b\][^\x07]*\x07/g, "");
}

function looksLikePrompt(rawData) {
  const clean = stripAnsi(rawData);
  return INPUT_PATTERNS.some((pat) => pat.test(clean));
}

// WebSocket: spawn sandbox terminal
wss.on("connection", (ws, req) => {
  const params = new URL(req.url, `http://localhost:${PORT}`).searchParams;
  const projectPath = params.get("project");
  const useDb = params.get("db") === "1";
  const useDocker = params.get("docker") === "1";
  const autoMode = params.get("auto") === "1";

  if (!projectPath || !fs.existsSync(projectPath)) {
    ws.send(JSON.stringify({ type: "error", message: `Invalid project path: ${projectPath}` }));
    ws.close();
    return;
  }

  // Build sandbox command args
  const args = [];
  if (useDb) args.push("--db");
  if (useDocker) args.push("--docker");
  if (autoMode) args.push("--auto");
  args.push(projectPath.replace(/\\/g, "/"));

  // Use Git Bash on Windows
  const shell =
    process.platform === "win32"
      ? "C:\\Program Files\\Git\\bin\\bash.exe"
      : "/bin/bash";

  const sandboxUnix = SANDBOX_PATH.replace(/\\/g, "/");

  const term = pty.spawn(shell, ["-l", "-c", `${sandboxUnix} ${args.join(" ")}`], {
    name: "xterm-256color",
    cols: 120,
    rows: 40,
    cwd: path.dirname(SANDBOX_PATH),
    env: { ...process.env, TERM: "xterm-256color" },
  });

  console.log(
    `[${new Date().toISOString()}] Launched sandbox PID ${term.pid} for ${projectPath}`
  );

  // Activity tracking
  let lastOutputTime = Date.now();
  let idleTimer = null;
  let currentStatus = "working"; // working | waiting | exited

  function sendStatus(status) {
    if (status === currentStatus) return;
    currentStatus = status;
    if (ws.readyState === WebSocket.OPEN) {
      ws.send(JSON.stringify({ type: "status", status }));
    }
  }

  function resetIdleTimer() {
    if (idleTimer) clearTimeout(idleTimer);
    idleTimer = setTimeout(() => {
      sendStatus("waiting");
    }, IDLE_THRESHOLD_MS);
  }

  term.onData((data) => {
    if (ws.readyState === WebSocket.OPEN) {
      ws.send(JSON.stringify({ type: "output", data }));
    }
    lastOutputTime = Date.now();

    // Check for prompt patterns immediately
    if (looksLikePrompt(data)) {
      sendStatus("waiting");
      if (idleTimer) clearTimeout(idleTimer);
    } else {
      sendStatus("working");
      resetIdleTimer();
    }
  });

  term.onExit(({ exitCode }) => {
    console.log(`[${new Date().toISOString()}] Sandbox PID ${term.pid} exited (${exitCode})`);
    if (idleTimer) clearTimeout(idleTimer);
    sendStatus("exited");
    if (ws.readyState === WebSocket.OPEN) {
      ws.send(
        JSON.stringify({
          type: "output",
          data: `\r\n\x1b[90m--- sandbox exited (code ${exitCode}) ---\x1b[0m\r\n`,
        })
      );
      ws.close();
    }
  });

  ws.on("message", (msg) => {
    const data = msg.toString();
    try {
      const parsed = JSON.parse(data);
      if (parsed.type === "resize" && parsed.cols && parsed.rows) {
        term.resize(parsed.cols, parsed.rows);
        return;
      }
    } catch {
      // Not JSON, treat as terminal input
    }
    // User typed something — mark as working, output will follow
    sendStatus("working");
    resetIdleTimer();
    term.write(data);
  });

  ws.on("close", () => {
    if (idleTimer) clearTimeout(idleTimer);
    term.kill();
  });
});

server.listen(PORT, () => {
  console.log(`Claude Sandbox Launcher: http://localhost:${PORT}`);
});
