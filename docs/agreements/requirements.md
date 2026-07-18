# Requirements — SHOTOKU TASK

Hackathon MVP (Global Build Week Tokyo, 2026-07-18; build window 13:30-16:30).
This file is the source of truth for scope. One row per verifiable
requirement; IDs are permanent — supersede, never renumber. "Brief §n" refers
to the product brief `01_brief_shotoku-task.md` kept in the operator's
planning folder (not committed; hackathon mode, no `docs/context/` phase).

## Product in one sentence

Speak ideas into your phone while running; per-item parallel AI workers
classify, enrich, web-research, and plan each one; a PC kanban fills with
"Ready" cards, each carrying a copyable prompt and a one-click handoff to
Codex (`gh issue create` + `@codex` mention).

## MVP requirements (must ship today)

| ID | Requirement | Source | Verification hint | Status |
|---|---|---|---|---|
| REQ-001 | Phone capture: a single page served at `/` records audio in mobile Safari via MediaRecorder (`audio/mp4`) with one big button and POSTs it to `/capture`. Stays a plain Safari page (no install-to-home-screen requirement). | Brief §3-1, §8 | Record on iPhone Safari over the cloudflared HTTPS URL; item appears | accepted |
| REQ-002 | `/capture` also accepts a `text=` form field; the text path enters the same pipeline (debug and fallback path). | Brief §9-1 | `curl -X POST -F "text=hello" $URL/capture` returns an item id; card advances | accepted |
| REQ-003 | Transcription uses OpenAI `gpt-4o-mini-transcribe`; audio uploads are sent multipart with a filename carrying an audio extension (e.g. `capture.mp4`). | Brief §3-2, §9-1 | POST a sample m4a/mp3; transcript stored on the item | accepted |
| REQ-004 | Per-item parallel orchestration via `asyncio.gather`: classify → enrich (hypotheses/questions) → web research (Responses API built-in `web_search`) → action plan → handoff pack. A failure in one item moves only that item to a Failed lane; others continue. | Brief §3-3 | Submit 3 items incl. one forced failure; the other 2 reach Ready | accepted |
| REQ-005 | Research output cites at least 1 source (title + URL). Three sources is stretch — never retry into the time budget (REQ-009) to collect more. | Brief §6 | Ready card shows ≥1 clickable source | accepted |
| REQ-006 | PC dashboard at `/board`: kanban with lanes Received → Transcribing → Researching → Ready, plus Failed; live updates via SSE with an automatic switch to 2 s polling when SSE fails. | Brief §3-4 | Card visibly auto-advances without reload; kill SSE, board keeps updating | accepted |
| REQ-007 | A Ready card contains: summary, research with sources, action plan, and a copyable Codex prompt behind a [Copy prompt] button. | Brief §3-5, §6 | Open a Ready card; all four blocks present; copy works | accepted |
| REQ-008 | [Send to Codex] runs `gh issue create` with the handoff pack as body, ending with an `@codex` mention, using the operator's own gh auth. Where `gh` is absent/unauthenticated, generating and displaying the exact command is acceptable. | Brief §3-5, §8 | Click on a Ready card; issue exists with `@codex` at the end of the body | accepted |
| REQ-009 | Latency: an item spoken into the phone reaches Ready within 60 seconds (per-stage timeouts; research call budget capped). | Brief §6 | Stopwatch a live capture → Ready ≤ 60 s | accepted |
| REQ-010 | Parallelism: 3 items captured back-to-back are processed concurrently (all three visibly in flight on the board together). | Brief §6 | Submit 3 quick captures; board shows 3 simultaneous in-flight cards | accepted |
| REQ-011 | Demo insurance: during rehearsal, fire `@codex` for real once and preserve the responded Issue/PR (never delete). | Brief §5, §6 | `gh issue view <n>` shows a Codex response | accepted |
| REQ-012 | Ops: `OPENAI_API_KEY` is the only required env var. `requirements.txt` and a README covering `uvicorn app:app` startup, the curl smoke test, and the cloudflared quick-tunnel procedure (iOS mic requires HTTPS; start the tunnel early and never kill it — its URL changes on restart). | Brief §9-1 | Fresh clone → README steps alone reach the curl smoke test | accepted |
| REQ-013 | Persistence is SQLite or an in-memory dict; no auth, no migrations. State loss on restart is acceptable. | Brief §3, §9-1 | Code inspection | accepted |

## Stretch (only after every MVP REQ passes, in this order)

| ID | Requirement | Source | Verification hint | Status |
|---|---|---|---|---|
| REQ-101 | Demo polish: projector-readable type, card transition animation, chime sound when a card reaches Ready. | Brief §3 stretch | Visual/audio check from 3 m | stretch |
| REQ-102 | "Welcome home" mode: spoken summary of the whole session on demand. | Brief §3 stretch | Button plays a TTS summary | stretch |
| REQ-103 | Location/time metadata per capture ("the idea at km 5"). | Brief §3 stretch | Card shows metadata | stretch |

## Non-scope (will not build today)

- Native app, Apple Watch, user auth, durable multi-user database.
- Realtime API voice companion ("AI talks back while you run") — mentioned on
  the "future" slide only.
- Epic hierarchy, evidence tables, retro flow, CODEOWNERS review wait,
  `docs/context/` collection — hackathon mode, see
  `.github/copilot-instructions.md`.

## Demo acceptance (the four gates, restated)

1. Phone → Ready in ≤ 60 s (REQ-009).
2. Ready card shows summary / ≥1-source research / plan / copyable prompt
   (REQ-005, REQ-007).
3. Three captures in a row process in parallel (REQ-010).
4. A Codex-responded Issue/PR from rehearsal is preserved (REQ-008, REQ-011).
