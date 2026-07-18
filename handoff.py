"""Create GitHub issues that hand ready items to Codex."""

from __future__ import annotations

import os
import shlex
import subprocess
from typing import Any


def build_issue(item: dict[str, Any]) -> tuple[str, str]:
    """Build an issue title and body from a pipeline item without side effects."""
    result = item.get("result") or {}
    summary = str(result.get("summary") or item.get("text") or "Untitled task").strip()
    kind = str(item.get("kind") or "task").strip()
    title = f"[{kind}] {summary}"

    sources = result.get("sources") or []
    source_lines = []
    for source in sources:
        if isinstance(source, dict):
            source_title = str(source.get("title") or source.get("url") or "Source")
            source_url = str(source.get("url") or "").strip()
            source_lines.append(
                f"- [{source_title}]({source_url})" if source_url else f"- {source_title}"
            )
        else:
            source_lines.append(f"- {source}")

    plan = result.get("plan") or []
    if isinstance(plan, str):
        plan_lines = [plan]
    else:
        plan_lines = [str(step) for step in plan]

    prompt = str(result.get("prompt") or summary).strip()
    body = "\n".join(
        [
            "## Summary",
            summary,
            "",
            "## Sources",
            *(source_lines or ["- No sources provided."]),
            "",
            "## Plan",
            *(
                [f"{index}. {step}" for index, step in enumerate(plan_lines, start=1)]
                or ["No plan provided."]
            ),
            "",
            "## Codex prompt",
            prompt,
            "",
            "@codex Please implement the task described above.",
        ]
    )
    return title, body


def dispatch(item: dict[str, Any]) -> dict[str, str]:
    """Create the handoff issue, returning a usable fallback instead of raising."""
    title, body = build_issue(item)
    command = ["gh", "issue", "create", "--title", title, "--body", body]
    target_repo = os.environ.get("SHOTOKU_HANDOFF_REPO", "").strip()
    if target_repo:
        command.extend(["--repo", target_repo])
    command_string = shlex.join(command)

    try:
        auth = subprocess.run(
            ["gh", "auth", "status"],
            capture_output=True,
            text=True,
            check=False,
        )
    except FileNotFoundError:
        return {"command": command_string}
    except OSError as exc:
        return {"error": str(exc)}

    if auth.returncode != 0:
        return {"command": command_string}

    try:
        created = subprocess.run(
            command,
            capture_output=True,
            text=True,
            check=False,
        )
    except FileNotFoundError:
        return {"command": command_string}
    except OSError as exc:
        return {"error": str(exc)}

    if created.returncode != 0:
        error = created.stderr.strip() or created.stdout.strip() or "gh issue create failed"
        return {"error": error}

    return {"url": created.stdout.strip()}
