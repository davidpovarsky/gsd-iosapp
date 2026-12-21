#!/usr/bin/env python3
"""Exercise the original GSD gateway and PocketBase with a large local account."""
import argparse
import concurrent.futures
import datetime
import hashlib
import http.client
import json
import math
import os
import pathlib
import socket
import sqlite3
import subprocess
import threading
import time
import traceback


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def stamp():
    return datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="microseconds").replace("+00:00", "Z")


def write_json(path, value):
    with path.open("x", encoding="utf-8") as stream:
        json.dump(value, stream, ensure_ascii=False, indent=2)
        stream.write("\n")


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


class Capacity:
    def __init__(self, args):
        self.args = args
        self.out = args.output.resolve()
        self.out.mkdir(mode=0o700)
        self.source = args.source.resolve(strict=True)
        self.pb_port = free_port()
        self.gateway_port = free_port()
        assert self.pb_port != self.gateway_port
        self.datadir = self.out / "pb-data"
        self.children = []
        self.loggers = []
        self.measurements = []
        self.lock = threading.Lock()
        self.records = {}
        self.stage = "setup"
        self.restarts = 0
        self.groups = []
        self.users = []

    def request(self, method, path, expected, account=None, data=None, port=None, kind=None):
        headers = {"Content-Type": "application/json"}
        if account:
            headers["Authorization"] = account["token"]
        payload = json.dumps(data, ensure_ascii=False).encode() if data is not None else None
        conn = http.client.HTTPConnection("127.0.0.1", port or self.gateway_port, timeout=15)
        started = time.perf_counter()
        try:
            conn.request(method, path, body=payload, headers=headers)
            response = conn.getresponse()
            raw = response.read()
            elapsed = (time.perf_counter() - started) * 1000
            row = {"stage": self.stage, "kind": kind or method, "status": response.status,
                   "elapsed_ms": elapsed, "response_bytes": len(raw)}
            with self.lock:
                self.measurements.append(row)
                with (self.out / "requests.jsonl").open("a") as stream:
                    stream.write(json.dumps(row) + "\n")
            assert response.status in expected, (method, path, expected, response.status, raw[:200])
            return response.status, json.loads(raw) if raw else None
        finally:
            conn.close()

    def log(self, source, path):
        with source, path.open("x") as target:
            for line in source:
                target.write("[Local bootstrap credential omitted]\n" if "/pbinstall/" in line.lower() else line)
                target.flush()

    def start(self):
        base = self.source / "cloud/pocketbase"
        common = {"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8"}
        commands = [
            ("pocketbase", [str(self.args.pocketbase), "serve", f"--http=127.0.0.1:{self.pb_port}",
                            f"--dir={self.datadir}", f"--hooksDir={base / 'pb_hooks'}",
                            f"--migrationsDir={base / 'pb_migrations'}"], common, self.pb_port, "/api/health"),
            ("gateway", [str(self.args.node), str(self.source / "cloud/gateway/server.mjs")],
             {**common, "GSD_CLOUD_ORIGIN": f"http://127.0.0.1:{self.gateway_port}",
              "GSD_POCKETBASE_ORIGIN": f"http://127.0.0.1:{self.pb_port}",
              "GSD_CLOUD_STATE_DIR": str(self.out / "gateway-state"), "GSD_CLOUD_HOST": "127.0.0.1",
              "GSD_CLOUD_PORT": str(self.gateway_port)}, self.gateway_port, "/health"),
        ]
        for name, command, env, port, route in commands:
            child = subprocess.Popen(command, env=env, cwd=self.out, stdin=subprocess.DEVNULL,
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            self.children.append((name, child))
            logger = threading.Thread(target=self.log, args=(child.stdout, self.out / f"{name}-{self.restarts}.log"))
            logger.start()
            self.loggers.append(logger)
            for _ in range(120):
                assert child.poll() is None, f"{name} exited before health check"
                try:
                    self.request("GET", route, (200,), port=port, kind="health")
                    break
                except OSError:
                    time.sleep(0.1)
            else:
                raise RuntimeError(f"{name} did not become healthy")

    def stop(self):
        for _, child in reversed(self.children):
            if child.poll() is None:
                child.terminate()
                try:
                    child.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    child.kill()
                    child.wait(timeout=10)
        self.children.clear()
        for logger in self.loggers:
            logger.join(timeout=10)
            assert not logger.is_alive(), "owned log reader did not stop"
        self.loggers.clear()

    def account(self, index):
        email = f"capacity-{index}@example.invalid"
        password = "Synthetic local capacity fixture 2026!"
        self.request("POST", "/api/collections/users/records", (200, 201), data={
            "email": email, "password": password, "passwordConfirm": password,
        }, kind="account_create")
        _, auth = self.request("POST", "/api/collections/users/auth-with-password", (200,),
                               data={"identity": email, "password": password}, kind="account_auth")
        result = {"id": auth["record"]["id"], "token": auth["token"]}
        self.users.append(result)
        return result

    def create_task(self, index, account):
        now = stamp()
        payload = {"owner": account["id"], "task_id": f"capacity-{index:06d}",
                   "title": f"משימה {index} • task 🧪", "description": "עברית English e\u0301",
                   "urgent": index % 2 == 0, "important": index % 3 == 0, "completed": False,
                   "recurrence": "none", "tags": ["capacity", "עברית"], "dependencies": [],
                   "subtasks": [], "time_entries": [], "device_id": "isolated-capacity-fixture",
                   "client_created_at": now, "client_updated_at": now}
        _, row = self.request("POST", "/api/collections/tasks/records", (200, 201), account, payload, kind="create")
        assert row["task_id"] == payload["task_id"] and row["title"] == payload["title"]
        return row

    def scan(self, account, expected):
        result = {}
        total_pages = max(1, math.ceil(len(expected) / 100))
        for page in range(1, total_pages + 1):
            _, listing = self.request("GET", f"/api/collections/tasks/records?perPage=100&page={page}&sort=task_id",
                                      (200,), account, kind="list_page")
            assert listing["totalItems"] == len(expected) and listing["totalPages"] == total_pages
            for row in listing["items"]:
                assert row["id"] not in result and row["owner"] == account["id"]
                result[row["id"]] = row
        assert set(result) == set(expected)
        for key, row in result.items():
            for field in ["task_id", "title", "description", "client_updated_at", "completed"]:
                assert row[field] == expected[key][field], field
        return result

    def stage_checks(self, account, outsider):
        self.scan(account, self.records)
        self.groups.append(f"{self.stage}: complete pagination, Unicode fields and owner isolation")
        rows = list(self.records.values())
        for row in [rows[0], rows[len(rows) // 2], rows[-1]]:
            _, actual = self.request("GET", "/api/collections/tasks/records/" + row["id"], (200,), account,
                                      kind="readback")
            assert actual["client_updated_at"] == row["client_updated_at"] and actual["title"] == row["title"]
            self.request("GET", "/api/collections/tasks/records/" + row["id"], (403, 404), outsider,
                         kind="cross_account_refusal")
        row = rows[len(rows) // 2]
        patches = [{"expected_version": row["client_updated_at"], "data": {
            "client_updated_at": stamp(), "title": f"{self.stage} writer {i} • נשמר",
        }} for i in range(4)]
        def change(patch):
            return self.request("PATCH", "/api/gsd/tasks/" + row["id"], (204, 412), account, patch,
                                kind="parallel_guarded_patch")[0]
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            statuses = list(pool.map(change, patches))
        assert sorted(statuses) == [204, 412, 412, 412]
        _, actual = self.request("GET", "/api/collections/tasks/records/" + row["id"], (200,), account,
                                 kind="conflict_readback")
        winner = patches[statuses.index(204)]["data"]
        assert actual["title"] == winner["title"] and actual["client_updated_at"] == winner["client_updated_at"]
        self.records[row["id"]] = actual
        self.groups.append(f"{self.stage}: four competing writes commit once; stale versions rejected")
        self.request("PATCH", "/api/gsd/tasks/" + actual["id"], (403, 404), outsider,
                     {"expected_version": actual["client_updated_at"], "data": {
                         "client_updated_at": stamp(), "title": "must not apply"}}, kind="cross_account_write_refusal")

    def integrity(self):
        for path in self.datadir.glob("*.db"):
            with sqlite3.connect(path.as_uri() + "?mode=ro", uri=True) as db:
                assert db.execute("PRAGMA integrity_check").fetchall() == [("ok",)]
                assert db.execute("PRAGMA foreign_key_check").fetchall() == []

    def metrics(self):
        grouped = {}
        for row in self.measurements:
            grouped.setdefault(row["stage"] + "/" + row["kind"], []).append(row)
        result = {}
        for key, rows in grouped.items():
            values = sorted(row["elapsed_ms"] for row in rows)
            result[key] = {"requests": len(values), "response_bytes": sum(row["response_bytes"] for row in rows),
                           **{f"p{q}_ms": round(values[math.ceil(len(values) * q / 100) - 1], 3) for q in (50, 95, 99)},
                           "max_ms": round(values[-1], 3)}
        return result

    def run(self):
        started = time.monotonic()
        status, error = "FAIL", None
        cloud_files = sorted(path for path in (self.source / "cloud").rglob("*") if path.is_file() and path.suffix in (".js", ".mjs"))
        before = {str(p.relative_to(self.source)): digest(p) for p in cloud_files}
        try:
            self.start()
            account, outsider = self.account(1), self.account(2)
            other = self.create_task(999999, outsider)
            for size in self.args.sizes:
                self.stage = str(size)
                with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                    for row in pool.map(lambda i: self.create_task(i, account), range(len(self.records), size)):
                        self.records[row["id"]] = row
                assert len(self.records) == size
                self.stage_checks(account, outsider)
                self.scan(outsider, {other["id"]: other})
                self.integrity()
                write_json(self.out / f"stage-{size}.json", {"status": "PASS", "tasks": size,
                           "groups": self.groups[:], "metrics": self.metrics(), "elapsed_s": time.monotonic() - started})
            self.stage = "cold_reopen"
            self.stop()
            self.restarts += 1
            self.start()
            self.scan(account, self.records)
            self.scan(outsider, {other["id"]: other})
            self.integrity()
            self.groups.append("cold_reopen: all persisted task values and SQLite integrity survive service restart")
            self.stage = "cleanup"
            for user in self.users:
                self.request("DELETE", "/api/gsd/account", (204,), user, kind="account_delete")
                self.request("GET", "/api/gsd/dataset", (401,), user, kind="deleted_session_refusal")
            self.integrity()
            with sqlite3.connect((self.datadir / "data.db").as_uri() + "?mode=ro", uri=True) as db:
                assert db.execute("SELECT count(*) FROM users").fetchone()[0] == 0
                assert db.execute("SELECT count(*) FROM tasks").fetchone()[0] == 0
            self.groups.append("cleanup: both synthetic accounts and all tasks removed; old sessions refused")
            assert before == {str(p.relative_to(self.source)): digest(p) for p in cloud_files}
            status = "PASS"
        except Exception:
            error = traceback.format_exc()
        finally:
            self.stop()
        result = {"status": status, "source_commit": self.args.sha, "harness_sha256": digest(pathlib.Path(__file__)),
                  "pocketbase_sha256": digest(self.args.pocketbase), "node_sha256": digest(self.args.node),
                  "cloud_input_sha256": before, "source_unchanged": before == {str(p.relative_to(self.source)): digest(p) for p in cloud_files},
                  "elapsed_s": time.monotonic() - started, "sizes": self.args.sizes, "assertion_groups": self.groups,
                  "service_restarts": self.restarts, "owned_processes_reaped": not self.children, "metrics": self.metrics(),
                  "requests": len(self.measurements), "error": error,
                  "limitations": ["Synthetic loopback account on a shared Linux host", "No Apple UI, device or production load claim"]}
        write_json(self.out / "result.json", result)
        print(json.dumps({k: result[k] for k in ("status", "requests", "elapsed_s", "error")}), flush=True)
        return 0 if status == "PASS" else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=pathlib.Path, required=True)
    parser.add_argument("--sha", required=True)
    parser.add_argument("--output", type=pathlib.Path, required=True)
    parser.add_argument("--pocketbase", type=pathlib.Path, required=True)
    parser.add_argument("--node", type=pathlib.Path, required=True)
    parser.add_argument("--sizes", type=int, nargs="+", default=[100, 1000, 5000, 10000])
    options = parser.parse_args()
    assert os.getuid() > 0, "Run as the ordinary fixture owner"
    interfaces = [line.split(":")[0].strip() for line in pathlib.Path("/proc/net/dev").read_text().splitlines()[2:]]
    assert interfaces == ["lo"], "Run inside a private loopback-only network namespace"
    assert options.sizes == sorted(set(options.sizes)) and min(options.sizes) > 0
    raise SystemExit(Capacity(options).run())
