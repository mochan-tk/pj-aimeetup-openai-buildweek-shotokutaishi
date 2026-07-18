# ADR-0001: MVP architecture — phone capture → FastAPI → parallel asyncio workers → SSE kanban → @codex handoff

- **Status:** accepted
- **Date:** 2026-07-18
- **Supersedes:** none

## Context

Three-hour hackathon build (one developer + Codex). Requirements REQ-001 to
REQ-013 in `docs/agreements/requirements.md`. The product's differentiator is
what happens *after* capture (REQ-004, REQ-010): per-item agents work in
parallel and hand off to Codex — capture itself is a commodity. Hard
constraints:

- iOS Safari microphone access requires a secure (HTTPS) context, so a tunnel
  is a first-hour dependency, not a deploy detail.
- There is no public HTTP API for creating Codex cloud tasks; the supported
  triggers are the web UI, IDE, CLI, and `@codex` mentions on GitHub
  issues/PRs. Handoff must therefore go through `gh issue create`.
- Demo runs on venue Wi-Fi with a tethering fallback; everything must be
  restartable except the tunnel (its URL changes on restart).
- The 14:05-14:15 flagship gate: if the real-device E2E is not proven by
  then, this project is demoted to a PC-only demo.

## Decision

One local FastAPI process, one tunnel, no build step:

```
[Phone Safari, single page /]
  press-to-record (MediaRecorder, audio/mp4)  or  text= form
      | POST /capture  (via cloudflared quick tunnel, HTTPS)
      v
[FastAPI + uvicorn on the operator's Mac]
  audio -> gpt-4o-mini-transcribe -> item in store (in-mem dict or SQLite)
      | per item, fire-and-forget:
      v
  asyncio worker (concurrent across items via asyncio.gather semantics)
    classify -> enrich -> web_search research (Responses API) -> plan
    -> handoff pack (summary / sources / plan / Codex-ready prompt)
      | state changes pushed over SSE /api/events (fallback: 2 s polling)
      v
[PC browser /board kanban]
  Received -> Transcribing -> Researching -> Ready   (+ Failed lane)
  [Copy prompt]   [Send to Codex] -> POST /api/items/{id}/handoff
      v
[gh issue create ... body ends with @codex] -> Codex cloud starts implementing
```

Module layout is fixed up front so Task issues own disjoint files:

- `app.py` — routes and wiring only (`/`, `/board`, `POST /capture`,
  `GET /api/items`, `GET /api/events`, `POST /api/items/{id}/handoff`).
  Imports `transcribe`, `pipeline`, and `handoff` lazily: when a module is
  missing, the app still runs (text path + stub pipeline; handoff returns
  501). This makes every later task a pure addition.
- `store.py` — item store + state machine
  (received → transcribing → researching → ready | failed).
- `transcribe.py` — STT call. `pipeline.py` — per-item worker chain.
  `handoff.py` — issue builder + `gh` dispatch.
- `static/index.html` — phone capture page. `static/board.html` — kanban.

## Rationale for each choice

- **FastAPI + uvicorn**: async-native, so per-item concurrency and SSE
  (`StreamingResponse`) need no extra infrastructure or dependencies.
- **`gpt-4o-mini-transcribe`**: fast, cheap, accepts mp3/mp4/m4a/wav/webm —
  matches iOS Safari's `audio/mp4` output directly. Uploads must carry a
  filename with an extension or format detection can reject them.
- **Responses API built-in `web_search`**: research with citations in one API
  call; no scraping stack, no extra keys.
- **`asyncio.gather` in-process (no queue/broker)**: N ≤ 10 concurrent items
  is the whole demo; per-item exception isolation gives the "one failure
  does not stop the others" guarantee (REQ-004) for free.
- **SSE with a 2 s polling escape hatch**: SSE gives the live-board effect;
  through a tunnel it can be flaky, so the board auto-degrades (REQ-006)
  instead of blocking the demo.
- **Plain HTML+JS, single files, no build**: zero toolchain risk; two static
  files are also ideal disjoint-ownership units for parallel tasks.
- **cloudflared quick tunnel**: free HTTPS in one command, satisfying the iOS
  mic requirement. Operational rule: start by 13:45, never kill the process,
  save the URL as a QR code on the phone.
- **`gh` CLI + `@codex` mention under the operator's own account**: the only
  scriptable trigger without a task API; mentioning from the operator's own
  auth avoids the risk that bot-actor mentions are ignored.
- **SQLite or in-memory dict**: demo-lifetime state only (REQ-013).
- **60 s budget enforcement**: per-stage `asyncio.wait_for` timeouts; the
  research stage gets one `web_search` call budget (≥1 source required,
  3 is stretch). A timed-out stage degrades gracefully rather than failing
  the item.

## Consequences

- The whole MVP is about five small Python/HTML files; six Task issues can
  own disjoint paths and run without merge conflicts.
- Every stage is curl-testable in isolation; the text path (REQ-002) lets
  everything downstream be built and verified before audio works.
- The tunnel is a single point of failure and a manual operational duty
  (start early, keep alive, QR the URL); this is accepted and drilled in the
  demo runbook.
- No auth: the tunnel URL is unguessable but public; acceptable for a
  three-hour demo. Do not speak secrets into captures.
- Latency discipline is a product requirement, not tuning: prompts stay
  small, models stay in the gpt-4o-mini class.

## Risks and fallbacks

| Risk | Trigger / check | Fallback |
|---|---|---|
| Venue Wi-Fi unstable | API timeouts | Phone tethering; restart cloudflared on the tethered uplink (README documents the procedure) |
| Safari MediaRecorder misbehaves on device | 13:45-14:05 real-device window | Fallback 1: iOS Shortcut ("Hey Siri, Taishi") dictates text and POSTs `text=` to `/capture` — first/last words can be clipped, keep the screen unlocked. The text path is REQ-002 and already first-class |
| Frontend dead entirely | gate time | Fallback 2: Telegram bot voice message → OGG → ffmpeg → m4a → same `/capture` pipeline |
| Codex cloud quota unavailable (Plus plan) | pre-13:30 smoke test | Demo shows issue creation + attached prompt; implementation start is performed with local `codex exec` |
| `@codex` ignores the mention | rehearsal firing | Mention from the operator's own account via gh auth (decided above); confirm the Codex GitHub App is installed on the repo |
| SSE flaky through the tunnel | any time | Board auto-falls back to 2 s polling (REQ-006) |
| Real-device E2E not proven by 14:15 | flagship gate | Flagship is declared to be Pitch Autopilot; this project continues as a PC-only demo (browser mic / text input) |

## References

- Requirements: `docs/agreements/requirements.md`
- Product brief: `01_brief_shotoku-task.md` §4, §8 (operator's planning
  folder). Its footnotes carry the source URLs verified 2026-07-18 for: STT
  model and accepted formats, Responses API `web_search`, `@codex` cloud
  triggers and the absence of a task-creation HTTP API, iOS Safari
  MediaRecorder `audio/mp4`, the HTTPS microphone requirement, and the PWA
  standalone speech-recognition limitation.
