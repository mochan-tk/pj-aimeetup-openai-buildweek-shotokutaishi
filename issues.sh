#!/usr/bin/env bash
# issues.sh — file the SHOTOKU TASK hackathon Task issues (flat list, no Epic).
#
# Prerequisites: `gh auth login` done. Run from a clone of the target
# repository, or set REPO=owner/name. scripts/setup-labels.sh creates the
# full canonical label set; the guarded creates below cover only what this
# script needs, so it also works standalone.
#
# Usage:
#   bash issues.sh
#   REPO=owner/shotoku-task bash issues.sh

set -euo pipefail

command -v gh >/dev/null 2>&1 || { echo "error: gh CLI not found" >&2; exit 1; }

REPO_ARGS=()
if [[ -n "${REPO:-}" ]]; then
  REPO_ARGS=(--repo "$REPO")
fi

# Minimal label set (idempotent; pre-existing labels are fine).
label() {
  gh label create "$1" ${REPO_ARGS[@]+"${REPO_ARGS[@]}"} \
    --color "$2" --description "$3" --force || true
}
label "type:task"  "0E8A16" "Self-contained work order for one agent session"
label "ai:ready"   "1D76DB" "Brief meets the planner quality bar; dispatchable when unblocked"
label "exec:cli"   "FEF2C0" "Route: local codex CLI (interactive), operator-driven"
label "exec:cloud" "C2E0C6" "Route: Codex cloud task (@codex) — async, parallel, draft PR"

new_issue() { # $1 = title; remaining args = labels; body on stdin
  local title="$1"
  shift
  local label_args=()
  local l
  for l in "$@"; do
    label_args+=(--label "$l")
  done
  gh issue create ${REPO_ARGS[@]+"${REPO_ARGS[@]}"} \
    --title "$title" \
    ${label_args[@]+"${label_args[@]}"} \
    --body-file -
}

# ---------------------------------------------------------------- T1
new_issue "T1: FastAPI skeleton — /capture text path, store, SSE, stub pipeline" \
  type:task ai:ready exec:cli <<'EOF'
## Objective

Runnable FastAPI skeleton: `POST /capture` (text and audio fields), item
store with the state machine, SSE event stream, a stub pipeline that
auto-advances items, plus README and requirements.txt.

## Context & references

- Epic: none — flat hackathon task list.
- Requirements: REQ-002, REQ-006, REQ-012, REQ-013 in docs/agreements/requirements.md
- Decisions: docs/agreements/adr-0001-architecture.md (module layout, lazy-import seams, state machine)
- Item JSON contract (all later tasks code against it):
  `{"id": str, "state": "received|transcribing|researching|ready|failed", "text": str|null, "kind": str|null, "created_at": iso8601, "error": str|null, "result": null | {"summary": str, "sources": [{"title": str, "url": str}], "plan": [str], "prompt": str}}`
- `GET /api/items` returns `{"items": [item, ...]}`. `GET /api/events` is SSE:
  one `data: <item JSON>` message per item update.

## Acceptance criteria

- [ ] `uvicorn app:app --port 8000` starts with no traceback; `GET /` and `GET /board` return 200 (serve `static/index.html` / `static/board.html` when present, else a plain placeholder page).
- [ ] `curl -X POST -F "text=test idea" http://127.0.0.1:8000/capture` returns the new item id, and the item auto-advances received → researching → ready via a stub pipeline (async task, short sleeps, dummy result filling summary/sources/plan/prompt).
- [ ] `/capture` also accepts a multipart file field `audio`; while `transcribe.py` does not exist, the item moves to `failed` with a clear stored error (lazy import) and the server does not crash.
- [ ] Lazy seams wired: if module `pipeline` is importable, dispatch `pipeline.process_item(item_id)` instead of the stub; same pattern for `transcribe.transcribe_file(path)` and `handoff.dispatch(item)`.
- [ ] `GET /api/items` and `GET /api/events` match the contract above (curl shows `data:` lines on state changes).
- [ ] `POST /api/items/{id}/handoff` exists; returns 501 with a clear JSON message while `handoff.py` is absent.
- [ ] README covers: venv, pip install, `OPENAI_API_KEY`, uvicorn start, curl smoke test, and the cloudflared quick-tunnel procedure (start early, keep the process alive — the URL changes on restart).
- [ ] requirements.txt: fastapi, uvicorn, openai, python-multipart.

## Out of scope

- Real transcription (T2), real workers (T3), board UI (T4), gh integration (T5).

## File ownership

- app.py
- store.py
- requirements.txt
- README.md

## Verification

```bash
pip install -r requirements.txt
uvicorn app:app --port 8000 &
sleep 2
curl -sS -X POST http://127.0.0.1:8000/capture -F "text=test idea"
sleep 6
curl -sS http://127.0.0.1:8000/api/items    # expect the item, state=ready, dummy result
curl -sS -N --max-time 5 http://127.0.0.1:8000/api/events | head -5
```

## Routing

- Surface: exec:cli
- Suggested role: default
- Model/reasoning tier: standard
- Parallel-safe: no — every later task builds on this contract; merge first.

## Handoff notes

- Keep the item JSON contract stable; T2-T5 code against it without further coordination.
- The stub pipeline must remain the fallback whenever `pipeline.py` is missing (T4 verifies the board against the stub, no OpenAI key needed).
EOF

# ---------------------------------------------------------------- T2
new_issue "T2: Phone capture page + gpt-4o-mini-transcribe (real-device E2E, top priority)" \
  type:task ai:ready exec:cli <<'EOF'
## Objective

Phone capture works end-to-end: iPhone Safari records audio and the server
transcribes it — the real-device path that decides the 14:05 flagship gate.

## Context & references

- Epic: none — flat hackathon task list.
- Requirements: REQ-001, REQ-003, REQ-009 in docs/agreements/requirements.md
- Decisions: docs/agreements/adr-0001-architecture.md (HTTPS/cloudflared requirement, MediaRecorder audio/mp4, fallback ladder)
- Depends on: T1 merged — `/capture` contract and the lazy transcribe seam.

## Acceptance criteria

- [ ] `static/index.html`: one giant press-to-record button (tap to start, tap to stop) using MediaRecorder with `audio/mp4`; uploads to `POST /capture` as multipart field `audio` with filename `capture.mp4`; shows the server response (item id or error) on the page; includes a plain text form posting `text=` as fallback.
- [ ] The page stays a normal Safari page — no install-to-home-screen requirement (PWA standalone mode is a known trap for speech features).
- [ ] `transcribe.py`: `transcribe_file(path) -> str` calls OpenAI `gpt-4o-mini-transcribe` with a filename-bearing upload; raises a readable exception on failure (app stores it on the item per the T1 seam).
- [ ] Desktop E2E: POST a generated speech sample (TTS) to `/capture`; the transcript text appears in `GET /api/items` within ~10 s.
- [ ] Real-device E2E (operator performs): over the cloudflared HTTPS URL, an iPhone Safari recording produces a transcript — result reported on this issue before 14:05.

## Out of scope

- Kanban rendering, research workers, chime/animation polish.

## File ownership

- static/index.html
- transcribe.py

## Verification

```bash
python3 - <<'PY'
from openai import OpenAI
c = OpenAI()
r = c.audio.speech.create(model="gpt-4o-mini-tts", voice="alloy",
    input="Idea: an app that predicts running shoe lifespan from mileage.")
open("/tmp/sample.mp3", "wb").write(r.read())
print("sample written")
PY
curl -sS -X POST http://127.0.0.1:8000/capture -F "audio=@/tmp/sample.mp3"
sleep 10
curl -sS http://127.0.0.1:8000/api/items | grep -io "shoe" | head -1   # expect: shoe
```

## Routing

- Surface: exec:cli
- Suggested role: default
- Model/reasoning tier: standard
- Parallel-safe: yes — after T1 merges; files disjoint from T3/T4/T5.

## Handoff notes

- The moment desktop E2E passes, hand to the operator for the tunnel + real-device test; the flagship gate (14:05-14:15) consumes this result.
- If Safari MediaRecorder misbehaves on device: fallback 1 is an iOS Shortcut dictating text and POSTing `text=` (first/last words can be clipped; keep the screen unlocked); fallback 2 is a Telegram bot voice note converted via ffmpeg. Both reuse `/capture`.
- UI copy on this page may be Japanese (demo audience); code identifiers and comments stay English.
EOF

# ---------------------------------------------------------------- T3
new_issue "T3: Parallel worker pipeline — classify, enrich, web_search, plan, handoff pack" \
  type:task ai:ready exec:cli <<'EOF'
## Objective

Per-item parallel worker pipeline with real OpenAI calls: classify → enrich
→ web research → plan → Codex handoff pack; concurrent across items,
failure-isolated, inside the 60-second budget.

## Context & references

- Epic: none — flat hackathon task list.
- Requirements: REQ-004, REQ-005, REQ-009, REQ-010 in docs/agreements/requirements.md
- Decisions: docs/agreements/adr-0001-architecture.md (asyncio concurrency, Responses API web_search, per-stage timeouts)
- Depends on: T1 merged — store API and the `pipeline.process_item(item_id)` seam; T1's stub shows the expected state walk.

## Acceptance criteria

- [ ] `pipeline.py` exposes `async def process_item(item_id)`; it moves the item researching → ready (or failed) and fills `result` per the T1 item contract.
- [ ] Stages: classify the transcript as idea | task | research-question and enrich with hypotheses/open questions (gpt-4o-mini class, JSON output); research via the Responses API built-in `web_search` tool; produce a 3-5 step action plan; assemble the handoff pack — a ready-to-paste, self-contained Codex prompt in markdown (goal, context, sources, plan, definition of done).
- [ ] The research result carries at least 1 source as `{"title", "url"}` (3 sources is stretch; never retry into the time budget to collect more).
- [ ] Concurrency: 3 items POSTed back-to-back are processed in parallel (overlapping in-flight stages); an exception in one item moves only that item to failed with the error stored.
- [ ] Budget: per-stage `asyncio.wait_for` timeouts keep one item's capture→ready wall clock ≤ 60 s; a stage timeout degrades gracefully (e.g. a "research skipped" note) instead of failing the item when earlier stages succeeded.

## Out of scope

- UI, transcription, gh issue creation, chime.

## File ownership

- pipeline.py

## Verification

```bash
for i in 1 2 3; do
  curl -sS -X POST http://127.0.0.1:8000/capture \
    -F "text=demo idea $i: predict running shoe lifespan from mileage"
done
sleep 60
curl -sS http://127.0.0.1:8000/api/items | python3 -m json.tool | head -80
# expect: 3 items state=ready; each result has summary, >=1 sources entry, plan, prompt
```

## Routing

- Surface: exec:cli
- Suggested role: default
- Model/reasoning tier: high-reasoning
- Parallel-safe: yes — after T1 merges; files disjoint from T2/T4/T5.

## Handoff notes

- Keep prompts small and models fast (gpt-4o-mini class) — the 60 s budget is a demo acceptance criterion, not a nice-to-have.
- The handoff-pack prompt must stand alone as a Codex cloud task brief; T5 pastes it into the issue body verbatim.
EOF

# ---------------------------------------------------------------- T4
new_issue "T4: Kanban board UI — SSE live updates with polling fallback" \
  type:task ai:ready exec:cloud <<'EOF'
## Objective

`/board` renders the live pipeline: cards flow Received → Transcribing →
Researching → Ready (plus a Failed lane), updating without reload, with a
card detail view and Copy prompt / Send to Codex buttons.

## Context & references

- Epic: none — flat hackathon task list.
- Requirements: REQ-006, REQ-007 in docs/agreements/requirements.md
- Decisions: docs/agreements/adr-0001-architecture.md (SSE with polling fallback)
- Server contract (self-contained here on purpose — code against it, do not read server code):
  - `GET /api/items` → `{"items": [item, ...]}`
  - `GET /api/events` → SSE; each message is `data: <item JSON>` for one updated item
  - item: `{"id": str, "state": "received|transcribing|researching|ready|failed", "text": str|null, "kind": str|null, "created_at": iso8601, "error": str|null, "result": null | {"summary": str, "sources": [{"title": str, "url": str}], "plan": [str], "prompt": str}}`
  - `POST /api/items/{id}/handoff` → 200 `{"url": ...}` or `{"command": ...}`, or 501 `{"error": ...}` while unimplemented

## Acceptance criteria

- [ ] `static/board.html` is a single self-contained file (inline CSS/JS, no build step, no CDN required for core function) with lanes Received / Transcribing / Researching / Ready / Failed.
- [ ] Initial render from `GET /api/items`; live updates via `EventSource` on `/api/events`; on EventSource error, automatically switch to polling `GET /api/items` every 2 s and show a small status indicator saying so.
- [ ] Clicking a card opens a detail view: transcript text, summary, sources as clickable links, plan, prompt; [Copy prompt] copies the prompt to the clipboard; [Send to Codex] POSTs `/api/items/{id}/handoff` and displays the returned url / command / error.
- [ ] Projector-legible: large type for lane headers and card titles, readable from a distance in a normal desktop browser.
- [ ] Works against the T1 stub pipeline alone (no OpenAI key needed to watch cards flow).

## Out of scope

- Server-side changes of any kind; chime/animation (stretch REQ-101); the phone capture page.

## File ownership

- static/board.html

## Verification

```bash
# Static checks runnable in the cloud environment:
test -f static/board.html
grep -c "EventSource" static/board.html          # >= 1
grep -ci "failed" static/board.html              # >= 1 (Failed lane exists)
python3 - <<'PY'
from html.parser import HTMLParser
HTMLParser().feed(open("static/board.html").read())
print("board.html parses")
PY
# Visual check (operator, local): uvicorn app:app --port 8000, POST 3 text items, watch /board.
```

## Routing

- Surface: exec:cloud
- Suggested role: default
- Model/reasoning tier: standard
- Parallel-safe: yes — single-file frontend against a frozen contract; disjoint from all other tasks.

## Handoff notes

- If Codex cloud capacity is unavailable today (pre-13:30 smoke test), re-route to exec:cli: swap the label and add a one-line rationale comment here.
- Lane labels and button copy may be Japanese for the demo audience; code identifiers and comments stay English.
- Keep DOM ids/classes stable; a stretch follow-up may add a chime when a card enters Ready.
EOF

# ---------------------------------------------------------------- T5
new_issue "T5: Codex handoff — gh issue create ending with @codex" \
  type:task ai:ready exec:cli <<'EOF'
## Objective

A Ready card can be handed to Codex: `handoff.py` files a GitHub issue whose
body is the handoff pack and ends with an `@codex` mention, using the
operator's own gh authentication.

## Context & references

- Epic: none — flat hackathon task list.
- Requirements: REQ-008, REQ-011 in docs/agreements/requirements.md
- Decisions: docs/agreements/adr-0001-architecture.md (own-account @codex mention; no public Codex task API; local `codex exec` fallback)
- Depends on: T1 merged — the `POST /api/items/{id}/handoff` seam and item contract.

## Acceptance criteria

- [ ] `handoff.py` exposes `build_issue(item) -> (title, body)` (pure, testable): title derived from the item summary/kind; body sections Summary / Sources / Plan / Codex prompt; the body's final line is an `@codex` mention asking it to implement.
- [ ] `dispatch(item) -> dict` runs `gh issue create` via subprocess under the operator's gh auth and returns `{"url": <issue url>}`; target repo from env `SHOTOKU_HANDOFF_REPO` when set, else the current repository.
- [ ] When gh is missing or unauthenticated, dispatch degrades to `{"command": <exact gh issue create command string>}` without raising (REQ-008 fallback), so the board still shows something usable.
- [ ] gh errors are returned as `{"error": ...}` and stored on the item, never raised through the route.
- [ ] Rehearsal firing (operator assists): one real issue filed and `@codex` responded; the Issue/PR link pasted on this Task issue and never deleted (REQ-011 demo insurance).

## Out of scope

- Board button wiring (T4 owns static/board.html); retries/queueing; closing filed issues.

## File ownership

- handoff.py

## Verification

```bash
python3 - <<'PY'
from handoff import build_issue
item = {"id": "x1", "text": "demo", "kind": "idea",
        "result": {"summary": "Running-shoe lifespan predictor",
                   "sources": [{"title": "src", "url": "https://example.com"}],
                   "plan": ["step 1", "step 2"],
                   "prompt": "Build X with Y."}}
title, body = build_issue(item)
assert "@codex" in body.strip().splitlines()[-1], body[-120:]
print("handoff issue body OK:", title)
PY
```

## Routing

- Surface: exec:cli
- Suggested role: default
- Model/reasoning tier: standard
- Parallel-safe: yes — after T1 merges; files disjoint from T2/T3/T4.

## Handoff notes

- Operator decision pending: handoff target repo — this repo vs a dedicated sandbox repo via `SHOTOKU_HANDOFF_REPO`; settled together with the pre-13:30 Codex cloud smoke test. Default to the current repo until decided.
- If Codex cloud quota is unavailable, the demo shows issue creation + attached prompt; implementation start is performed with local `codex exec`.
EOF

# ---------------------------------------------------------------- T6
new_issue "T6: Rehearsal and demo insurance — timed run, parallel run, @codex live fire, runbook" \
  type:task ai:ready exec:cli <<'EOF'
## Objective

The demo is rehearsed and insured: timed full-path run measured, three Ready
cards preserved on the board, one real `@codex`-responded issue saved, and
the demo runbook committed.

## Context & references

- Epic: none — flat hackathon task list.
- Requirements: REQ-009, REQ-010, REQ-011 in docs/agreements/requirements.md
- Decisions: docs/agreements/adr-0001-architecture.md (fallback ladder, tunnel operational rule)
- Depends on: T1-T5 merged; tunnel up since ~13:45 and never restarted.

## Acceptance criteria

- [ ] `docs/demo-runbook.md` contains: the 90-second demo script (3 rapid live captures; show 3 cards moving in parallel; do NOT wait for completion — open pre-completed cards instead; click Send to Codex; show the pre-responded issue), the staged fallback ladder (fixed capture phrases pre-tested with STT; keep 3 Ready cards on the board; tunnel kept alive with its URL saved as a QR code; screen recording AirDropped to the phone), and a preflight checklist (tunnel alive, board populated, audio out, phone unlocked). It also covers the PC-only variant (browser mic / text input) used if the flagship gate demoted this project.
- [ ] Timed run: phone capture → Ready measured at ≤ 60 s; the measured number posted on this issue.
- [ ] Parallel run: 3 back-to-back captures processed concurrently; screen recording saved on the laptop and the phone.
- [ ] Demo insurance: one real `@codex` firing performed; the responded Issue/PR link posted here; issues, PRs, and board cards preserved (no cleanup).

## Out of scope

- Any code change; new features; polish beyond what the script needs.

## File ownership

- docs/demo-runbook.md

## Verification

```bash
test -f docs/demo-runbook.md
gh issue view <handoff-issue-number> --comments | grep -i codex   # responded issue exists
# Stopwatch numbers and recording paths are posted as comments on this issue.
```

## Routing

- Surface: exec:cli
- Suggested role: default
- Model/reasoning tier: fast
- Parallel-safe: no — requires all prior tasks merged and the live tunnel.

## Handoff notes

- Flagship gate reminder: if the real-device E2E was not proven by 14:15, the flagship is Pitch Autopilot and this demo runs as the PC-only variant — the runbook's fallback section is then the main script.
EOF

echo "Done: 6 Task issues filed (T1-T6)."
