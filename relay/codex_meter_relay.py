#!/usr/bin/env python3
"""Expose local Codex rate limits to Codex Meter over a tiny authenticated API."""

from __future__ import annotations

import argparse
import json
import os
import queue
import secrets
import shutil
import socket
import subprocess
import sys
import threading
import time
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any


DEFAULT_CODEX_APP_PATH = Path("/Applications/ChatGPT.app/Contents/Resources/codex")


class AppServerError(RuntimeError):
    pass


class CodexAppServer:
    def __init__(self, codex_bin: str) -> None:
        self._process = subprocess.Popen(
            [codex_bin, "app-server", "--stdio"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            bufsize=1,
        )
        self._next_id = 1
        self._pending: dict[int, queue.Queue[dict[str, Any]]] = {}
        self._lock = threading.Lock()
        self._reader = threading.Thread(target=self._read_loop, daemon=True)
        self._reader.start()
        self._request(
            "initialize",
            {
                "clientInfo": {
                    "name": "codex-meter-relay",
                    "title": "Codex Meter Relay",
                    "version": "0.1.0",
                },
                "capabilities": {"experimentalApi": True},
            },
        )

    def close(self) -> None:
        if self._process.poll() is None:
            self._process.terminate()
            try:
                self._process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self._process.kill()

    def read_quota(self) -> dict[str, Any]:
        result = self._request("account/rateLimits/read", None)
        snapshots = result.get("rateLimitsByLimitId") or {}
        snapshot = snapshots.get("codex") or result.get("rateLimits") or {}
        return normalize_snapshot(snapshot)

    def _request(self, method: str, params: Any, timeout: float = 20) -> dict[str, Any]:
        with self._lock:
            request_id = self._next_id
            self._next_id += 1
            response_queue: queue.Queue[dict[str, Any]] = queue.Queue(maxsize=1)
            self._pending[request_id] = response_queue
            payload = {"id": request_id, "method": method, "params": params}
            if self._process.stdin is None:
                raise AppServerError("Codex app-server stdin is unavailable")
            self._process.stdin.write(json.dumps(payload, separators=(",", ":")) + "\n")
            self._process.stdin.flush()

        try:
            response = response_queue.get(timeout=timeout)
        except queue.Empty as exc:
            self._pending.pop(request_id, None)
            raise AppServerError(f"Codex app-server timed out during {method}") from exc

        if "error" in response:
            raise AppServerError(json.dumps(response["error"], ensure_ascii=False))
        result = response.get("result")
        if not isinstance(result, dict):
            raise AppServerError(f"Unexpected response for {method}")
        return result

    def _read_loop(self) -> None:
        if self._process.stdout is None:
            return
        for line in self._process.stdout:
            try:
                message = json.loads(line)
            except json.JSONDecodeError:
                continue
            request_id = message.get("id")
            if isinstance(request_id, int):
                target = self._pending.pop(request_id, None)
                if target:
                    target.put(message)


def normalize_window(value: Any) -> dict[str, Any] | None:
    if not isinstance(value, dict):
        return None
    used = max(0, min(100, int(value.get("usedPercent", 0))))
    return {
        "usedPercent": used,
        "remainingPercent": 100 - used,
        "windowMinutes": value.get("windowDurationMins"),
        "resetsAt": value.get("resetsAt"),
    }


def normalize_snapshot(snapshot: dict[str, Any]) -> dict[str, Any]:
    credits = snapshot.get("credits")
    normalized_credits = None
    if isinstance(credits, dict):
        normalized_credits = {
            "hasCredits": bool(credits.get("hasCredits", False)),
            "unlimited": bool(credits.get("unlimited", False)),
            "balance": credits.get("balance"),
        }

    return {
        "primary": normalize_window(snapshot.get("primary")),
        "secondary": normalize_window(snapshot.get("secondary")),
        "credits": normalized_credits,
        "planType": snapshot.get("planType"),
        "limitName": snapshot.get("limitName") or "Codex",
        "reached": snapshot.get("rateLimitReachedType") is not None,
        "updatedAt": int(time.time()),
    }


def find_codex_binary(explicit: str | None) -> str:
    candidates = [
        explicit,
        os.environ.get("CODEX_BIN"),
        shutil.which("codex"),
        str(DEFAULT_CODEX_APP_PATH) if DEFAULT_CODEX_APP_PATH.exists() else None,
    ]
    for candidate in candidates:
        if candidate and Path(candidate).is_file():
            return candidate
    raise AppServerError(
        "找不到 codex。请安装/登录 Codex，或用 --codex-bin 指定 Codex 可执行文件。"
    )


def load_or_create_token(explicit: str | None) -> str:
    if explicit:
        return explicit
    env_token = os.environ.get("CODEX_METER_TOKEN")
    if env_token:
        return env_token
    token_path = Path.home() / ".codex-meter-token"
    try:
        existing = token_path.read_text(encoding="utf-8").strip()
        if existing:
            return existing
    except FileNotFoundError:
        pass
    token = secrets.token_urlsafe(24)
    token_path.write_text(token + "\n", encoding="utf-8")
    token_path.chmod(0o600)
    return token


def local_addresses(port: int) -> list[str]:
    addresses: set[str] = set()
    try:
        hostname = socket.gethostname()
        local_hostname = hostname if hostname.endswith(".local") else f"{hostname.split('.')[0]}.local"
        addresses.add(f"http://{local_hostname}:{port}")
        for info in socket.getaddrinfo(hostname, None, socket.AF_INET):
            address = info[4][0]
            if not address.startswith("127."):
                addresses.add(f"http://{address}:{port}")
    except socket.gaierror:
        pass
    addresses.add(f"http://127.0.0.1:{port}")
    return sorted(addresses)


def make_handler(app_server: CodexAppServer, token: str) -> type[BaseHTTPRequestHandler]:
    class Handler(BaseHTTPRequestHandler):
        server_version = "CodexMeterRelay/0.1"

        def do_GET(self) -> None:
            if self.path == "/health":
                self._json(HTTPStatus.OK, {"ok": True})
                return
            if self.path != "/v1/quota":
                self._json(HTTPStatus.NOT_FOUND, {"error": "not_found"})
                return
            if self.headers.get("Authorization") != f"Bearer {token}":
                self._json(HTTPStatus.UNAUTHORIZED, {"error": "unauthorized"})
                return
            try:
                self._json(HTTPStatus.OK, app_server.read_quota())
            except Exception as exc:
                self._json(
                    HTTPStatus.BAD_GATEWAY,
                    {"error": "codex_unavailable", "message": str(exc)},
                )

        def log_message(self, format: str, *args: Any) -> None:
            sys.stderr.write(
                f"[{self.log_date_time_string()}] {self.address_string()} {format % args}\n"
            )

        def _json(self, status: HTTPStatus, body: dict[str, Any]) -> None:
            payload = json.dumps(body, ensure_ascii=False).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(payload)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(payload)

    return Handler


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Codex Meter local relay")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=8787)
    parser.add_argument("--token")
    parser.add_argument("--codex-bin")
    parser.add_argument("--once", action="store_true", help="print one quota snapshot and exit")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        app_server = CodexAppServer(find_codex_binary(args.codex_bin))
    except Exception as exc:
        print(f"启动失败：{exc}", file=sys.stderr)
        return 1

    try:
        if args.once:
            print(json.dumps(app_server.read_quota(), ensure_ascii=False, indent=2))
            return 0

        token = load_or_create_token(args.token)
        server = ThreadingHTTPServer(
            (args.host, args.port),
            make_handler(app_server, token),
        )
        print("Codex Meter 中继已启动")
        for address in local_addresses(args.port):
            print(f"地址: {address}")
        print(f"令牌: {token}")
        print("按 Ctrl-C 停止")
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            print("\n正在停止…")
        finally:
            server.server_close()
        return 0
    finally:
        app_server.close()


if __name__ == "__main__":
    raise SystemExit(main())
