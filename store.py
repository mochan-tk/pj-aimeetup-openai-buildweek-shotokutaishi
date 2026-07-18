"""In-memory item store and state-transition notifications."""

from __future__ import annotations

import asyncio
from copy import deepcopy
from datetime import datetime, timezone
from typing import Any
from uuid import uuid4

Item = dict[str, Any]

STATES = {"received", "transcribing", "researching", "ready", "failed"}
_ALLOWED_TRANSITIONS = {
    "received": {"transcribing", "researching", "failed"},
    "transcribing": {"researching", "failed"},
    "researching": {"ready", "failed"},
    "ready": set(),
    "failed": set(),
}

_items: dict[str, Item] = {}
_subscribers: set[asyncio.Queue[Item]] = set()
_UNSET = object()


class ItemNotFoundError(KeyError):
    """Raised when an item id is not present in the store."""


class InvalidStateTransitionError(ValueError):
    """Raised when an item attempts an invalid state transition."""


def _snapshot(item: Item) -> Item:
    return deepcopy(item)


def _publish(item: Item) -> None:
    for queue in tuple(_subscribers):
        queue.put_nowait(_snapshot(item))


def create_item(text: str | None = None) -> Item:
    """Create an item in the received state and publish its first snapshot."""

    item: Item = {
        "id": uuid4().hex,
        "state": "received",
        "text": text,
        "kind": None,
        "created_at": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
        "error": None,
        "result": None,
    }
    _items[item["id"]] = item
    _publish(item)
    return _snapshot(item)


def get_item(item_id: str) -> Item:
    """Return a detached item snapshot."""

    try:
        return _snapshot(_items[item_id])
    except KeyError as exc:
        raise ItemNotFoundError(item_id) from exc


def list_items() -> list[Item]:
    """Return item snapshots in creation order."""

    return [_snapshot(item) for item in _items.values()]


def update_item(
    item_id: str,
    *,
    state: str | object = _UNSET,
    text: str | None | object = _UNSET,
    kind: str | None | object = _UNSET,
    error: str | None | object = _UNSET,
    result: dict[str, Any] | None | object = _UNSET,
) -> Item:
    """Update contract fields, validate state changes, and publish a snapshot."""

    try:
        item = _items[item_id]
    except KeyError as exc:
        raise ItemNotFoundError(item_id) from exc

    if state is not _UNSET:
        if not isinstance(state, str) or state not in STATES:
            raise ValueError(f"Unknown item state: {state!r}")
        current_state = item["state"]
        if state != current_state and state not in _ALLOWED_TRANSITIONS[current_state]:
            raise InvalidStateTransitionError(
                f"Cannot transition item {item_id} from {current_state} to {state}"
            )
        item["state"] = state

    changes = {
        "text": text,
        "kind": kind,
        "error": error,
        "result": result,
    }
    for field, value in changes.items():
        if value is not _UNSET:
            item[field] = deepcopy(value)

    _publish(item)
    return _snapshot(item)


def fail_item(item_id: str, error: str) -> Item:
    """Move an in-flight item to failed with a user-readable error."""

    return update_item(item_id, state="failed", error=error)


def subscribe() -> asyncio.Queue[Item]:
    """Register a queue that receives each subsequent item snapshot."""

    queue: asyncio.Queue[Item] = asyncio.Queue()
    _subscribers.add(queue)
    return queue


def unsubscribe(queue: asyncio.Queue[Item]) -> None:
    """Remove a previously registered update queue."""

    _subscribers.discard(queue)
