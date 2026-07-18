# SHOTOKU TASK

SHOTOKU TASK turns a quick text or audio capture into an asynchronously
researched, actionable card. This initial skeleton provides the FastAPI
routes, in-memory item state, server-sent events, and a dummy text pipeline;
later modules replace the lazy integration seams without changing the API.

## Setup

Python 3.11 or newer is required.

```bash
python3 -m venv .venv
. .venv/bin/activate
pip install -r requirements.txt
export OPENAI_API_KEY="your-api-key"
```

`OPENAI_API_KEY` is the only application environment variable required by
the complete pipeline. The current dummy text pipeline can run without an
API call.

## Run locally

Start the API from the repository root:

```bash
uvicorn app:app --reload --port 8000
```

Open <http://127.0.0.1:8000/> for capture and
<http://127.0.0.1:8000/board> for the board. Until the separately owned
static pages are installed, both routes return a plain placeholder.

In another terminal, run the text smoke test:

```bash
curl -sS -X POST http://127.0.0.1:8000/capture -F "text=test idea"
sleep 2
curl -sS http://127.0.0.1:8000/api/items
```

The returned item advances from `received` to `researching` and then `ready`
with a dummy result. Stream existing and future item updates with:

```bash
curl -sS -N http://127.0.0.1:8000/api/events
```

Audio multipart uploads use the `audio` field. Until `transcribe.py` is
installed, an audio item moves to `failed` with a stored explanation while
the server remains available.

## Phone access over HTTPS

iOS microphone capture requires HTTPS. Install `cloudflared`, start the API,
then start a quick tunnel in a separate terminal:

```bash
cloudflared tunnel --url http://localhost:8000
```

Start the tunnel early and keep that process alive for the entire session.
The public URL changes whenever the tunnel process restarts, so restarting it
also requires updating the phone link or QR code. Open the printed HTTPS URL
on the phone; the tunnel forwards it to the local FastAPI process.

## API contract

- `POST /capture` accepts multipart `text` or `audio` and returns an item id.
- `GET /api/items` returns `{ "items": [...] }`.
- `GET /api/events` sends each item snapshot as an SSE `data:` event.
- `POST /api/items/{id}/handoff` delegates to `handoff.py` when installed and
  otherwise returns a clear `501 Not Implemented` response.
