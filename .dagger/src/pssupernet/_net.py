"""HTTP calls to GitHub and the PowerShell Gallery, with retries.

Network errors, HTTP 429 and HTTP 5xx are treated as transient and retried
with backoff; anything else fails at once. Creating a release is not
idempotent: a request can succeed even when its response is lost. So before
each retry it checks whether the release already exists and, if it does,
treats that as success.

Standard library only, so it can be tested without Dagger.
"""

import json
import time
import urllib.error
import urllib.request
from collections.abc import Callable

BACKOFF = (5, 15, 45)  # seconds to wait before each retry: 4 attempts in all
USER_AGENT = "pssupernet-ci"


class TransientError(Exception):
    """A failure worth retrying: network error, HTTP 429 or HTTP 5xx."""


def is_transient_status(status: int) -> bool:
    return status == 429 or status >= 500


def send(
    url: str,
    *,
    method: str = "GET",
    token: str | None = None,
    payload: dict | None = None,
) -> tuple[int, dict | None, str]:
    """One request. Returns (status, JSON body or None, raw body).

    Never raises for an HTTP status; raises TransientError for network errors.
    """
    request = urllib.request.Request(url, method=method, headers={"User-Agent": USER_AGENT})
    if token:
        request.add_header("Authorization", f"Bearer {token}")
        request.add_header("Accept", "application/vnd.github+json")
    if payload is not None:
        request.data = json.dumps(payload).encode()
        request.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            status, raw = response.status, response.read().decode(errors="replace")
    except urllib.error.HTTPError as error:
        status, raw = error.code, error.read().decode(errors="replace")
    except (urllib.error.URLError, TimeoutError, ConnectionError) as error:
        raise TransientError(f"{method} {url}: {error}") from error
    try:
        body = json.loads(raw) if raw else None
    except ValueError:
        body = None
    return status, body if isinstance(body, dict) else None, raw


def retrying(what: str, attempt: Callable[[], object], sleep: Callable[[float], None] = time.sleep):
    """Call attempt() until it returns, retrying TransientError with backoff."""
    for delay in (*BACKOFF, None):
        try:
            return attempt()
        except TransientError as error:
            if delay is None:
                raise RuntimeError(f"{what}: still failing after {len(BACKOFF) + 1} attempts: {error}") from error
            print(f"{what}: {error}; retrying in {delay}s", flush=True)
            sleep(delay)


def exists(url: str, token: str | None = None, sleep: Callable[[float], None] = time.sleep) -> bool:
    """Whether url returns 200 (True) or 404 (False). Retries transient failures."""

    def attempt() -> bool:
        status, _, raw = send(url, token=token)
        if status == 200:
            return True
        if status == 404:
            return False
        if is_transient_status(status):
            raise TransientError(f"GET {url}: HTTP {status}")
        raise RuntimeError(f"GET {url}: HTTP {status}: {raw[:500]}")

    return retrying(f"checking {url}", attempt, sleep)


def create_release(
    api: str,
    repository: str,
    token: str,
    tag: str,
    commit: str,
    notes: str,
    sleep: Callable[[float], None] = time.sleep,
) -> str:
    """Create a GitHub release (and its tag) and return its URL.

    Safe to retry: if an earlier attempt created the release, that release is
    returned instead of failing on the duplicate.
    """
    releases = f"{api}/repos/{repository}/releases"
    first = True

    def existing() -> str | None:
        status, body, raw = send(f"{releases}/tags/{tag}", token=token)
        if status == 200 and body:
            return body["html_url"]
        if status == 404:
            return None
        if is_transient_status(status):
            raise TransientError(f"GET release {tag}: HTTP {status}")
        raise RuntimeError(f"GET release {tag}: HTTP {status}: {raw[:500]}")

    def attempt() -> str:
        nonlocal first
        if not first and (url := existing()):
            return url  # an earlier attempt got through after all
        first = False
        status, body, raw = send(
            releases,
            method="POST",
            token=token,
            payload={"tag_name": tag, "target_commitish": commit, "name": tag, "body": notes},
        )
        if status == 201 and body:
            return body["html_url"]
        if status == 422 and (url := existing()):
            return url  # already there: created by an attempt whose response was lost
        if is_transient_status(status):
            raise TransientError(f"POST release {tag}: HTTP {status}")
        raise RuntimeError(f"GitHub release {tag} failed: HTTP {status}: {raw[:500]}")

    return retrying(f"creating GitHub release {tag}", attempt, sleep)
