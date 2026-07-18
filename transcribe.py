"""Audio transcription through the OpenAI API."""

from __future__ import annotations

from pathlib import Path

from openai import OpenAI


def transcribe_file(path: str) -> str:
    """Transcribe an audio file with a filename-bearing upload."""

    audio_path = Path(path)
    if not audio_path.is_file():
        raise RuntimeError(f"Audio file does not exist: {audio_path}")
    if not audio_path.suffix:
        raise RuntimeError("Audio file must have a filename extension.")

    try:
        with audio_path.open("rb") as audio_file:
            transcript = OpenAI().audio.transcriptions.create(
                model="gpt-4o-mini-transcribe",
                file=audio_file,
            )
    except Exception as exc:
        raise RuntimeError(f"OpenAI transcription failed: {exc}") from exc

    text = transcript.text.strip()
    if not text:
        raise RuntimeError("OpenAI transcription returned no text.")
    return text
