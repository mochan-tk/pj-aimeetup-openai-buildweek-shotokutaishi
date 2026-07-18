# Seed — merged design: handoff baseline x pre-designed frontend

- **Status:** proposed (pivot candidate; supersedes parts of REQ-001..013 and
  ADR-0001 if confirmed — see section 3)
- **Date:** 2026-07-18
- Merge input 1: the "Seed / Seed Issue" handoff brief (operator's planning
  file, not committed; Japanese). Referred to below as "the handoff".
- Merge input 2: the SHOTOKU TASK design already in this repository
  (`docs/agreements/requirements.md`, `adr-0001-architecture.md`, Task issues
  T2 (#3) and T4 (#5)) plus the operator's product brief. Referred to below
  as "the prior design".

## 0. Merge principles (declared up front)

1. **The handoff's decided items are the baseline.** The prior design is
   adopted only where it does not conflict.
2. Paths the handoff explicitly rejected are not revived without new
   reasons: creating issues from ChatGPT Voice Mode, Codex remote execution
   as the capture path, always-on background recording, a custom iOS app in
   the initial MVP, and spending Microsoft MVP Azure credits on the
   hackathon.
3. What survives from the prior design is chiefly the **frontend (kanban
   board) design and the demo-operations know-how**. The capture path and
   the server-side pipeline are replaced by the handoff's design (made
   explicit in the table in section 3).
4. No LLM call at capture time (handoff policy). **This merge adds zero new
   model calls** — the board uses no LLM and no backend.

## 1. Merged architecture

```mermaid
flowchart LR
    A["Shokz / any mic"] --> B["Siri"]
    B --> C["iOS Shortcut 'Seed'"]
    C --> D["on-device dictation to text"]
    D --> E["GitHub Issues REST API"]
    E --> F["Repository<br>1 idea = 1 Issue<br>state labels inbox..done"]
    F --> G["Codex custom Skill<br>structure, dedup, questions"]
    G --> H["Human review & approval (on the Issue)"]
    H --> I["Implementation & PR"]
    I --> F
    F -. "REST read (polling)" .-> K["Seed Board (one static HTML file)<br>state kanban view<br>= inherited from the prior frontend design"]
```

Exactly one thing is added: the **Seed Board** (dotted edge). The handoff's
experience flow, capture policy, auth, data design, and Codex role are
untouched. The board is a read-only view satisfying the handoff's second
core need ("know the current state of every captured idea"); writes,
approvals, and implementation triggers stay on the GitHub Issue itself
(the "no implementation before human approval" gate is preserved).

## 2. Why this merge is natural (connection points)

- The prior design's fallback #1 was exactly "iOS Shortcut dictates text and
  POSTs it" (ADR-0001, risk table). **The handoff promotes that fallback to
  the primary path** — the thinking is continuous; only the POST target
  changed from FastAPI to the GitHub Issues API.
- The prior design's goal image — a dashboard filling with "Ready" cards —
  is the same concept as the handoff state `ready` (actionable). **The
  kanban-of-states experience is the shared core of both designs**, so the
  board design (T4) ports almost unchanged.
- T4 was deliberately specified as a self-contained single-file frontend
  coded against a documented JSON contract. Swapping the data source from
  FastAPI JSON to GitHub Issues JSON keeps that structural strength intact.

## 3. Decision reconciliation table (conflict resolution)

| Topic | Prior design (SHOTOKU TASK) | Handoff (Seed) | **Merged outcome** | Reason |
|---|---|---|---|---|
| Capture path | Phone Safari recording page (MediaRecorder) to FastAPI (REQ-001) | Siri, iOS Shortcut, direct POST to GitHub Issues API | **Seed path adopted.** The recording page (index.html) is dropped from the MVP | Handoff's decided item. A static page cannot hold a PAT safely; no reason to run a server. The shortcut path was already a proven fallback in the prior design |
| Transcription | Server-side `gpt-4o-mini-transcribe` (REQ-003) | On-device iOS dictation inside the Shortcut | **Seed path adopted** | No LLM/API call at capture (speed, cost, reliability) |
| Structuring / research | In-server asyncio parallel workers + web_search (REQ-004/005) | Codex Skill structures, dedups, and asks questions asynchronously after the Issue exists | **Seed path adopted.** The "60 s to Ready" KPI is retired in favor of "capture in seconds; organizing is async" | Serverless. Parallelism survives as Codex processing multiple Issues |
| State model | Received, Transcribing, Researching, Ready + Failed | inbox, clarify, ready, doing, done + auxiliary `blocked` | **Seed's six states adopted.** Mapping in section 5 | Handoff's data design is authoritative. Transcribing/Researching vanish with the server |
| Dashboard | `static/board.html`: self-contained single file, lanes, card detail, SSE + 2 s polling fallback, projector-legible type (REQ-006/007, T4) | (no screen defined; state lives in Issues/labels) | **Prior design adopted — ported as the Seed Board.** Details in section 4 | The handoff's "know the state" need has no UI defined; the verified T4 design fills it. No conflict — pure addition |
| Board update mechanism | SSE primary, polling fallback | — | **Polling primary (default 10 s).** SSE dropped | GitHub REST has no SSE. T4 already required the polling fallback; the fallback is promoted to primary |
| Card actions | [Copy prompt] [Send to Codex] (REQ-007/008) | Humans approve on the Issue | **[Copy prompt] inherited; [Send to Codex] button dropped from MVP.** A link to the Issue becomes mandatory on every card | Direct firing from the board collides with the human-approval gate. Approval/requests happen as Issue comments/labels |
| Demo polish | Projector type sizes, card transition animation, chime on ready (REQ-101) | — | **Inherited (stretch)** | Effective wherever there is a presentation; zero cost |
| Demo insurance | Fire the real path once in rehearsal, preserve the responded Issue/PR, record early, never wait live (REQ-011, brief) | — | **Inherited** (section 6) | Presentation craft independent of which design won |
| Capture from a PC | Recording page (star of the demoted PC-only demo) | — | **Run the same "Seed" shortcut on macOS** (iCloud sync). Zero extra implementation. Note: the Dictate Text action's macOS behavior needs a real-device check; fall back to typed input if unavailable | OS-level feature fills the hole left by dropping the recording page; the path becomes identical on iOS and macOS |
| Auth | None (local demo) | Fine-grained PAT (target repo only, Issues RW, short expiry) | **Seed adopted, plus a separate read-only PAT for the board** (section 4-3) | Least privilege. Shortcut (RW) and board (R) tokens are separated; a leaked board token can only read |

## 4. Seed Board specification (revised T4)

### 4-1. Shape

- **`board.html`, one self-contained file** (inline CSS/JS, no build step, no
  CDN dependency) — T4's acceptance criteria carried over.
- **No backend.** The GitHub API returns `Access-Control-Allow-Origin: *`
  (verified 2026-07-18), so a static page opened via `file://` can `fetch`
  it directly. Double-click-to-open is the minimal form. In-repo location:
  `board/board.html` (a path disjoint from Codex-implemented code).
- Lanes: **inbox / clarify / ready / doing / done** (five columns).
  `blocked` is **a warning badge on the card, not a lane** (faithful to the
  handoff: "blocked is an auxiliary label, not a state").
- Card: title, staleness hint (updated_at), blocked badge. Click for detail:
  **Raw idea (verbatim)**, the structured content Codex appended, **a link
  to the Issue (mandatory)**, and [Copy prompt] (copies the Codex-generated
  prompt section of the body, when present, to the clipboard).
- Projector-legible type for lane headers and card titles. Stretch: chime +
  transition animation when a card reaches ready (REQ-101 equivalent).

### 4-2. Data access

- Poll `GET /repos/{owner}/{repo}/issues?state=all&per_page=100` every
  **10 s by default**, plus a manual refresh button. State is derived from
  labels (`inbox` etc.). Unlabeled issues render as inbox with an
  "unlabeled" note (zero-loss principle).
- **Implementation trap:** the Issues list API **also returns pull
  requests**. Exclude elements carrying a `pull_request` key (once Codex
  starts opening PRs they would pollute the board). Pagination beyond 100
  items is out of MVP scope (unreachable for a day of ideas; show a count
  warning if reached).
- Rate math: 10 s polling = 360 req/h against the authenticated limit of
  5,000 req/h — ample headroom (ETag conditional requests reduce usage
  further on 304). **Unauthenticated access (60 req/h) is not viable**, so
  a token is used regardless of repo visibility.
- Closed issues: closed with the `done` label goes to the done lane;
  closed without it is hidden (noise removal).

### 4-3. Token handling (extends the handoff's auth section)

- Issue a **separate read-only fine-grained PAT** for the board (target repo
  only, Issues: Read). Prompt for it on first load and keep it in
  `localStorage`. **Never embed it in the HTML or commit it.**
- Separation from the Shortcut's RW token caps the board's exposure at
  read-only. Short expiry and post-hackathon revocation follow the
  handoff's rules as-is.
- Productization moves to a GitHub App / OAuth + backend (the handoff's
  stated path; the board migrates onto it then).

### 4-4. Explicit non-goals for the board MVP

- Any write from the board (state changes, approvals, comments) — all of
  that happens on the GitHub Issue. An "approve button (applies a label)"
  is recorded only as a stretch candidate.
- WebSocket/SSE, notifications, auth UI, multi-repository support.

## 5. State-model mapping (what the migration means)

| Prior lane | Seed state | Note |
|---|---|---|
| Received | `inbox` | Right after registration. Codex structuring runs asynchronously while the item sits in inbox |
| Transcribing | — (gone) | Dictation completes inside the Shortcut; the text lands in the Issue body |
| Researching | — (gone) / lands in `clarify` | The server research stage is retired. When Codex finds gaps, the item moves to `clarify` |
| Ready | `ready` | Same concept verbatim — the "actionable cards lining up" core of both designs |
| — (none) | `doing` | Post-approval, implementation/PR in flight. Newly visualizable (an improvement over the prior design) |
| — (none) | `done` | PR merged / completed |
| Failed | `blocked` badge | Auxiliary label per the handoff; not a lane |

When dates become necessary, use GitHub Projects custom date fields (the
handoff's choice). The Projects v2 procedures already exercised today in
this repository (`scripts/setup-project.sh`, the Time slot field) port
directly.

## 6. Demo/operations know-how inherited from the prior design (design-agnostic assets)

1. **Demo insurance trio:** run the real path once in rehearsal (test Issue
   -> Codex Skill response -> preserve it), record the first successful run,
   and never wait for completion live (show the rehearsal's completed card).
2. Fix the demo lines to sentences **pre-validated through real-device
   dictation** (no improvising in a noisy venue). The known Siri dictation
   quirk — clipped first/last words — carries over; keep the screen
   unlocked.
3. Show the state moving: inbox -> (Codex) -> ready during the demo is
   visible through the board's polling. The chime (stretch) doubles as an
   audience gaze cue.
4. Exposure ban: no PAT on screen or in recordings (enter the board token
   before the demo starts).

## 7. Discrepancies found during the merge (important)

1. **`mochan-tk/cgt-test` is currently PUBLIC** (verified 2026-07-18 via
   `gh repo view`). The handoff assumes a private repository. Raw
   voice-captured ideas would be public; either (a) flip it to private or
   (b) create a new private repo for Seed. This document works either way
   (the board uses a token regardless).
2. cgt-test **lacks the six state labels** (only the nine GitHub defaults
   exist). Create them before the connectivity test.
3. cgt-test carries a pre-existing test issue #1 (Japanese title, no
   labels) — likely residue of the ChatGPT desktop experiment noted in the
   handoff. The board's "unlabeled = inbox" rule picks it up.
4. The GPT-5.6 API placement **stays undecided** (handoff's open item).
   This merge does not affect it (the board makes zero model calls).
5. This repository's Task issues T1-T6 and Project #10 (SHOTOKU TASK
   planning) are **kept as-is until this pivot is confirmed**; if Seed is
   confirmed, their cleanup is a separate, explicitly ordered step.

## 8. Next actions (handoff's checklist, merged and reprioritized)

1. Decide cgt-test visibility (make private, or a new private repo) — 7-1.
2. Create the six state labels (inbox/clarify/ready/doing/done/blocked) on
   the target repo — 7-2.
3. Connectivity test: create a test Issue from the "Seed" iOS Shortcut.
4. Confirm Shokz-button / Siri launch; confirm the fine-grained PAT's
   minimal scopes.
5. Finalize the Issue title/body template (Raw idea + Metadata sections)
   and label operations.
6. **Implement the Seed Board (board.html) per section 4** — delegable to
   Codex as an independent single-file task; Task issue T4's text (#5) is
   reusable as the scaffold.
7. Codex Skill I/O spec; minimal structuring/dedup demo.
8. GPT-5.6 placement and self-funded spending cap; demo video and README.

## 9. Rejections reconfirmed (handoff's list plus this merge's additions)

On top of the handoff's rejections (Voice Mode issue creation, Codex remote
execution as capture, always-on recording, custom iOS app initially, Azure
credit use), this merge rejects:

| Rejected | Reason | Revival condition |
|---|---|---|
| Recording web page (static/index.html) | Capture is decided as the Shortcut path; a static page cannot hold a PAT safely | Productization (GitHub App/OAuth + backend) |
| FastAPI server + asyncio pipeline | Serverless; no-LLM-at-capture policy | If real-time processing becomes a requirement |
| SSE delivery | The data source is GitHub REST; SSE does not exist there | If a self-hosted backend returns |
| "Ready within 60 s" KPI | Organizing moved to async (Codex Skill) | — |
| Board's [Send to Codex] button | Collides with the human-approval gate | Redesigned as a fire button restricted to approved Issues |
