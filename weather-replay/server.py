"""A stand-in for the Open-Meteo forecast API, for running Twelve Days offline and repeatably.

It replays real hourly weather recorded for the CrunchCo warehouse location (Harrisburg, PA)
from the Open-Meteo historical archive for 16-22 December 2025, a week with a winter storm,
and moves the dates forward so the week starts on the contest snapshot day, 11 December 2026.
Only the dates change; every value is as recorded.
"""
import json
import os
from datetime import datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

RECORDING = os.path.join(os.path.dirname(__file__), "harrisburg-2025-12-16.json")
SHIFT = timedelta(days=int(os.environ.get("REPLAY_SHIFT_DAYS", "360")))

with open(RECORDING, encoding="utf-8") as f:
    RECORDED = json.load(f)


def replay(fields):
    hourly = RECORDED["hourly"]
    times = [(datetime.fromisoformat(t) + SHIFT).strftime("%Y-%m-%dT%H:%M") for t in hourly["time"]]
    out = {k: v for k, v in RECORDED.items() if k != "hourly"}
    out["source"] = "replay: Open-Meteo archive, Harrisburg PA, 16-22 Dec 2025, dates moved to 11-17 Dec 2026"
    out["hourly"] = {"time": times}
    for name in fields or [k for k in hourly if k != "time"]:
        if name in hourly:
            out["hourly"][name] = hourly[name]
    return out


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/health":
            return self.send(200, {"status": "ok"})
        if url.path != "/v1/forecast":
            return self.send(404, {"error": "not found"})
        query = parse_qs(url.query)
        fields = [f for f in ",".join(query.get("hourly", [])).split(",") if f]
        self.send(200, replay(fields))

    def send(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, fmt, *args):
        print("weather-replay:", fmt % args, flush=True)


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", int(os.environ.get("PORT", "8080"))), Handler).serve_forever()
