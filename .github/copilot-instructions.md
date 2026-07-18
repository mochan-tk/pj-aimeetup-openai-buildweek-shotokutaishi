# Copilot Repository Instructions — SHOTOKU TASK

Trust these instructions. Search the codebase only when something here is
missing or demonstrably wrong — and when that happens, propose a fix to this
file as part of your PR.

`AGENTS.md` at the repository root defines the operating protocol
(persistence rule, record-before-report, verify-before-done, unit of work,
single-writer rule, Ambiguity rule). It applies to you in full. This file
adds the operational details agents need to work efficiently here.

## Project

SHOTOKU TASK: speak ideas into a phone while running; per-item parallel AI
workers (classify → enrich → web research → plan → handoff pack) fill a PC
kanban with "Ready" cards; one click files a GitHub issue that ends with an
`@codex` mention. Scope and acceptance criteria:
`docs/agreements/requirements.md` (REQ-001…). Architecture and fallbacks:
`docs/agreements/adr-0001-architecture.md`. Read both before designing
anything.

## Agent surfaces (read the scaffold's Copilot wording as Codex)

This scaffold's `exec:*` labels (see `.github/skills/task-routing/SKILL.md`)
map to OpenAI Codex surfaces today:

- `exec:cloud` = Codex cloud task (`@codex` mention on the issue, or the
  Codex web UI).
- `exec:cli` = local `codex` CLI session, interactive, driven by the operator.
- `exec:app` / `exec:ide` = unused today.

## Hackathon mode (2026-07-18 only)

Keep: disjoint File ownership (§5), 1 Task issue = 1 PR (§4),
verify-before-done (§3), English artifacts (§8).
Skipped for hackathon: evidence tables in PR bodies (a pasted verification
log is enough), retro flow, CODEOWNERS review wait (self-merge once the
issue's Verification passes), Epic hierarchy (flat Task list), and the
`docs/context/` collection phase (agreements were written directly).

## Repository layout

- `app.py` — FastAPI app: all routes (`/`, `/board`, `POST /capture`,
  `GET /api/items`, `GET /api/events` SSE,
  `POST /api/items/{id}/handoff`) and pipeline dispatch. `transcribe`,
  `pipeline`, and `handoff` are imported lazily so the app runs (with
  reduced function) before those modules exist.
- `store.py` — item store (in-memory dict or SQLite) + state machine:
  received → transcribing → researching → ready | failed.
- `transcribe.py` — OpenAI `gpt-4o-mini-transcribe` call; multipart uploads
  must carry a filename with an audio extension (e.g. `capture.mp4`).
- `pipeline.py` — per-item async worker: classify → enrich → `web_search`
  research → plan → handoff pack; concurrent across items, exceptions
  isolated per item, per-stage timeouts (60 s capture→Ready budget).
- `handoff.py` — builds and runs `gh issue create`; the issue body ends with
  an `@codex` mention. Target repo via env `SHOTOKU_HANDOFF_REPO`
  (default: current repo).
- `static/index.html` — phone capture page (MediaRecorder `audio/mp4`, one
  big button, `text=` fallback form).
- `static/board.html` — kanban (SSE with automatic 2 s polling fallback).
- `docs/agreements/` — requirements and ADRs (the design ground truth).
- `.github/skills/` — procedures; `.github/agents/` — role definitions.

## Environment setup and validated commands

Run steps in this order. Do not improvise alternatives when these work.

1. Python 3.11+. `python3 -m venv .venv && . .venv/bin/activate`
2. `pip install -r requirements.txt` — fastapi, uvicorn, openai,
   python-multipart. SSE uses plain `StreamingResponse`; no extra dependency.
3. `export OPENAI_API_KEY=…` — the only required environment variable.
4. `uvicorn app:app --reload --port 8000` — must start with zero traceback.
5. Smoke test (works before any OpenAI call is wired):
   `curl -sS -X POST http://127.0.0.1:8000/capture -F "text=test idea"`
   returns the new item id, and the item then advances on `/board`
   (or in `GET /api/items`).
6. Phone path (operator runs this; iOS microphone requires HTTPS):
   `cloudflared tunnel --url http://localhost:8000` — quick tunnel. The URL
   changes on every restart, so start it once and never kill the process.
7. There is no test suite today — skipped for hackathon. The Verification
   block of each Task issue is the quality gate; paste its output into the
   PR description.

Sync Triangle note: `.github/workflows/ci.yml` and
`.github/workflows/copilot-setup-steps.yml` still carry the scaffold's
placeholder markers — intentionally skipped for hackathon (the tuning-status
CI step only warns, via `scripts/tuning-status.sh --ci`). Do not add project
gates there today. `.github/instructions/*.instructions.md` are likewise
untuned; the firmware instructions do not apply (there is no firmware).

## Working a Task issue

The Task issue body is your work order: Objective, Context & references,
Acceptance criteria, Out of scope, File ownership, Verification, Routing,
Handoff notes (format:
`.github/skills/plan-management/templates/task-body.md`). Read all of it
before writing code.

1. Comment on the issue that you are starting (one line is enough).
2. Work on branch `task/<issue-number>-<short-slug>`. Touch only paths listed
   under **File ownership**.
3. Run every command in the issue's **Verification** section before marking
   the PR ready, and paste the output. If a command fails, fix the cause or
   report the blocker — never delete or weaken the check.
4. If the task turns out to be materially different from its description,
   follow the Ambiguity rule in `AGENTS.md` (comment, label `needs:human` or
   `needs:replan`, stop).
5. Finish with the record-before-report comment on the issue
   (`.github/skills/session-orchestration/SKILL.md`).

## Pull request conventions

- Title: imperative mood, mirrors the Task issue title.
- Body: `Closes #<n>` plus the pasted verification output (the PR template's
  evidence table is optional today — hackathon mode).
- One Task issue per PR; if the diff exceeds roughly 400 changed lines
  outside generated code, propose splitting via `needs:replan`.

## Things that will get your PR rejected

- Diff touches paths outside the issue's File ownership section.
- Verification commands not run, or claims without pasted output.
- Secrets in code or config — `OPENAI_API_KEY` comes from the environment
  only.
- Modified CI workflows, rulesets, or checks without an explicit mandate.
- Non-English persistent artifacts (code comments, docs, commit messages).
  UI copy shown to the demo audience may be Japanese.
- Breaking the 60-second capture→Ready budget with unbounded research calls
  (cap tool calls, keep per-stage timeouts — REQ-009).
