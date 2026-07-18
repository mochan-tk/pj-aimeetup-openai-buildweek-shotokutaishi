"""FastAPI routes and lazy integration seams for SHOTOKU TASK."""

from __future__ import annotations

import asyncio
import importlib
import inspect
import json
import tempfile
from collections.abc import AsyncIterator, Awaitable
from pathlib import Path
from types import ModuleType
from typing import Any, Optional, Union

from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from fastapi.responses import FileResponse, HTMLResponse, StreamingResponse

import store as item_store

app = FastAPI(title="SHOTOKU TASK")

_BASE_DIR = Path(__file__).resolve().parent
_background_tasks: set[asyncio.Task[Any]] = set()


def _optional_module(name: str) -> Optional[ModuleType]:
    try:
        return importlib.import_module(name)
    except ModuleNotFoundError as exc:
        if exc.name == name:
            return None
        raise


async def _maybe_await(value: Any) -> Any:
    if inspect.isawaitable(value):
        return await value
    return value


def _start_task(awaitable: Awaitable[Any]) -> None:
    task = asyncio.create_task(awaitable)
    _background_tasks.add(task)
    task.add_done_callback(_background_tasks.discard)


async def _stub_process_item(item_id: str) -> None:
    await asyncio.sleep(0.5)
    item = item_store.get_item(item_id)
    item_store.update_item(item_id, state="researching", kind="idea")

    await asyncio.sleep(0.5)
    text = item["text"] or "Untitled capture"
    item_store.update_item(
        item_id,
        state="ready",
        result={
            "summary": f"Stub summary for: {text}",
            "sources": [
                {"title": "Stub source", "url": "https://example.com/"}
            ],
            "plan": [
                "Clarify the desired outcome.",
                "Replace the stub pipeline with the research worker.",
            ],
            "prompt": f"Turn this idea into an actionable task: {text}",
        },
    )


async def _dispatch_pipeline(item_id: str) -> None:
    try:
        pipeline = _optional_module("pipeline")
        if pipeline is None:
            await _stub_process_item(item_id)
            return

        process_item = getattr(pipeline, "process_item", None)
        if not callable(process_item):
            raise RuntimeError("pipeline.py does not define process_item(item_id)")
        await _maybe_await(process_item(item_id))
    except Exception as exc:
        item_store.fail_item(item_id, f"Pipeline failed: {exc}")


async def _process_audio_item(item_id: str, path: Path) -> None:
    try:
        item_store.update_item(item_id, state="transcribing")
        transcribe = _optional_module("transcribe")
        if transcribe is None:
            item_store.fail_item(
                item_id,
                "Audio transcription is unavailable: transcribe.py is not installed.",
            )
            return

        transcribe_file = getattr(transcribe, "transcribe_file", None)
        if not callable(transcribe_file):
            raise RuntimeError("transcribe.py does not define transcribe_file(path)")

        transcript = await _maybe_await(transcribe_file(str(path)))
        if not isinstance(transcript, str) or not transcript.strip():
            raise RuntimeError("Transcription returned no text")

        item_store.update_item(item_id, text=transcript.strip())
        await _dispatch_pipeline(item_id)
    except Exception as exc:
        item_store.fail_item(item_id, f"Audio transcription failed: {exc}")
    finally:
        path.unlink(missing_ok=True)


def _upload_suffix(audio: UploadFile) -> str:
    suffix = Path(audio.filename or "").suffix
    if suffix:
        return suffix
    return {
        "audio/mp4": ".mp4",
        "audio/mpeg": ".mp3",
        "audio/x-m4a": ".m4a",
        "audio/wav": ".wav",
        "audio/webm": ".webm",
    }.get(audio.content_type or "", ".audio")


def _page_or_placeholder(
    filename: str, title: str
) -> Union[FileResponse, HTMLResponse]:
    path = _BASE_DIR / "static" / filename
    if path.is_file():
        return FileResponse(path)
    return HTMLResponse(
        f"<!doctype html><title>{title}</title><h1>{title}</h1>"
        "<p>The interface is not installed yet.</p>"
    )


@app.get("/", response_model=None)
async def capture_page() -> Union[FileResponse, HTMLResponse]:
    return _page_or_placeholder("index.html", "SHOTOKU TASK")


@app.get("/board", response_model=None)
async def board_page() -> Union[FileResponse, HTMLResponse]:
    return _page_or_placeholder("board.html", "SHOTOKU TASK Board")


@app.post("/capture")
async def capture(
    text: Optional[str] = Form(default=None),
    audio: Optional[UploadFile] = File(default=None),
) -> dict[str, str]:
    normalized_text = text.strip() if text and text.strip() else None
    if normalized_text is None and audio is None:
        raise HTTPException(status_code=400, detail="Provide text or an audio file.")

    if normalized_text is not None:
        if audio is not None:
            await audio.close()
        item = item_store.create_item(text=normalized_text)
        _start_task(_dispatch_pipeline(item["id"]))
        return {"id": item["id"]}

    assert audio is not None
    suffix = _upload_suffix(audio)
    try:
        audio_bytes = await audio.read()
    finally:
        await audio.close()
    with tempfile.NamedTemporaryFile(
        prefix="shotoku-capture-", suffix=suffix, delete=False
    ) as temporary_file:
        temporary_file.write(audio_bytes)
        temporary_path = Path(temporary_file.name)

    item = item_store.create_item()
    _start_task(_process_audio_item(item["id"], temporary_path))
    return {"id": item["id"]}


@app.get("/api/items")
async def get_items() -> dict[str, list[item_store.Item]]:
    return {"items": item_store.list_items()}


async def _event_stream() -> AsyncIterator[str]:
    queue = item_store.subscribe()
    try:
        for item in item_store.list_items():
            yield f"data: {json.dumps(item, ensure_ascii=False)}\n\n"

        while True:
            try:
                item = await asyncio.wait_for(queue.get(), timeout=15)
            except TimeoutError:
                yield ": keep-alive\n\n"
            else:
                yield f"data: {json.dumps(item, ensure_ascii=False)}\n\n"
    finally:
        item_store.unsubscribe(queue)


@app.get("/api/events")
async def get_events() -> StreamingResponse:
    return StreamingResponse(
        _event_stream(),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )


@app.post("/api/items/{item_id}/handoff")
async def handoff_item(item_id: str) -> Any:
    try:
        item = item_store.get_item(item_id)
    except item_store.ItemNotFoundError as exc:
        raise HTTPException(status_code=404, detail="Item not found.") from exc

    handoff = _optional_module("handoff")
    if handoff is None:
        raise HTTPException(
            status_code=501,
            detail="Handoff is unavailable: handoff.py is not installed.",
        )

    dispatch = getattr(handoff, "dispatch", None)
    if not callable(dispatch):
        raise HTTPException(
            status_code=501,
            detail="Handoff is unavailable: handoff.py does not define dispatch(item).",
        )
    result = await _maybe_await(dispatch(item))
    return result if result is not None else {"status": "dispatched"}
