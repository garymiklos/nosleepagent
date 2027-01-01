"""Install NoSleepAgent's user hooks without changing the system daemon."""

import json
import os
from pathlib import Path
import shlex
import shutil
import tempfile


def update(path, merge):
    # Follow a dotfile symlink without replacing it. Only write on a real change.
    path = path.resolve()
    original = path.read_text() if path.exists() else ""
    config = json.loads(original) if original.strip() else {}
    if not isinstance(config, dict):
        raise ValueError(f"Expected a JSON object in {path}")
    before = json.dumps(config)
    merge(config)
    if json.dumps(config) == before:
        print(f"Hooks already configured in {path}")
        return

    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        backup = path.with_suffix(path.suffix + ".bak")
        if not backup.exists():
            shutil.copy2(path, backup)
        else:
            # Keep earlier backups, including the original pre-install settings.
            with tempfile.NamedTemporaryFile(dir=path.parent, prefix=path.name + ".",
                                             suffix=".bak", delete=False) as copy:
                copy.write(original.encode())
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as tmp:
        json.dump(config, tmp, indent=2)
        tmp.write("\n")
    os.replace(tmp.name, path)
    print(f"Installed activity hooks in {path}")


def add_group(hooks, event, command, **options):
    groups = hooks.setdefault(event, [])
    if not any(h.get("command") == command
               for group in groups if isinstance(group, dict)
               for h in group.get("hooks", []) if isinstance(h, dict)):
        handler = {"type": "command", "command": command}
        groups.append({**options, "hooks": [handler]})


def install():
    home = Path.home()
    state = home / ".nosleepagent"
    state.mkdir(exist_ok=True)
    touch = f"touch {shlex.quote(str(state / 'activity'))}"
    # Google hooks receive JSON on stdin and expect a JSON response. Drain
    # large tool results without saving them or passing them to a shell.
    google = "cat >/dev/null; " + touch + "; echo '{}'"

    def coding_hooks(config):
        # Keep the existing Codex command and event order to preserve trust.
        for event in ("UserPromptSubmit", "PreToolUse", "PostToolUse"):
            add_group(config.setdefault("hooks", {}), event, touch)

    def antigravity(config):
        # agy has named definitions. Only tool events use matcher groups.
        hooks = config.setdefault("nosleepagent", {})
        for event in ("PreInvocation", "PostInvocation"):
            handlers = hooks.setdefault(event, [])
            if not any(h.get("command") == google for h in handlers):
                handlers.append({"type": "command", "command": google})
        for event in ("PreToolUse", "PostToolUse"):
            add_group(hooks, event, google, matcher="*")
        if hooks.get("enabled") is False:
            print("NoSleepAgent is disabled in Antigravity. Review it in /hooks.")

    def gemini(config):
        hooks = config.setdefault("hooks", {})
        for event in ("BeforeAgent", "BeforeTool", "AfterTool"):
            add_group(hooks, event, google)

    update(home / ".claude/settings.json", coding_hooks)
    update(home / ".codex/hooks.json", coding_hooks)
    root = home / ".gemini"
    if shutil.which("agy") or (root / "config").is_dir() or (root / "antigravity-cli").is_dir():
        update(root / "config/hooks.json", antigravity)
    if shutil.which("gemini") or (root / "settings.json").exists():
        update(root / "settings.json", gemini)


if __name__ == "__main__":
    install()
