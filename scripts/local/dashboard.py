#!/usr/bin/env python3
"""Live-Ansicht der lokalen KI-Tester (scripts/local/run.sh) im Browser.

Liest nur: Screenshots und Berichte aus der Tester-Kopie, das Protokoll des Test-Agenten
(~/.claude/projects/<Tester-Kopie>/*.jsonl) und die Prozessliste. Schreibt nichts, startet und
beendet nichts und arbeitet nur, solange eine Seite offen ist. Erreichbar nur auf diesem Mac.
Aufruf: python3 scripts/local/dashboard.py [--repo ~/Developer/glowrep-tester] [--port 8787]"""
import argparse, json, os, re, subprocess, threading, time
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

HERE = Path(__file__).resolve().parent
RUN = re.compile(r"local-\d{8}-\d{4}")
PERSONA = re.compile(r"[a-z0-9_-]{1,40}")
OWNER = re.compile(r"scripts/ios/screen\.py results/([a-z0-9_-]+)")   # erster Screenshot verrät die Person
STAMP = re.compile(r'"timestamp":\s*"([^"]+)"')
MAIL = re.compile(r"[\w.+-]+@[\w-]+\.[\w.]+")
SECRET = re.compile(r"Tester-\w+-\d{4}")
CRASH = re.compile(r"CRASH REPORT: ((?:App|Celado|Glowrep|WidgetRenderer)\S*)")   # ohne Systemdienste des Simulators
ELEMENT = re.compile(r'^- (field|button|text) "(.*?)"(?: value "(.*?)")? centre=\((-?\d+),(-?\d+)\)', re.M)
STEP = re.compile(
    r"scripts/ios/gesture\.sh\s+(?P<gesture>[a-z-]+)(?P<args>(?:\s+(?:-?\d+(?:\.\d+)?|up|down))*)"
    r"|scripts/ios/screen\.py\s+\S+\s+[\"']?(?P<shot>[\w-]+)"
    r"|scripts/ios/type\.py\s+(?P<q>[\"'])(?P<text>.*?)(?P=q)"
    r"|(?:^|[;&|]\s*)sleep\s+(?P<sleep>\d+)", re.S)
LIMIT = re.compile(r"hit your (?:[\w-]+ )?limit|usage limit|limit reached|weekly limit", re.I)
HOURS = 24        # so weit zurück werden Läufe gezeigt
SEVERITIES = ("blocker", "major", "minor", "cosmetic")


def millis(stamp):
    try:
        return int(datetime.fromisoformat(stamp.replace("Z", "+00:00")).timestamp() * 1000)
    except (AttributeError, ValueError):
        return None


def started(run):
    """Startzeit eines Laufs aus seinem Namen (local-JJJJMMTT-HHMM), sonst None."""
    try:
        return datetime.strptime(run, "local-%Y%m%d-%H%M").timestamp()
    except ValueError:
        return None


def load_json(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8", errors="replace"))
    except (OSError, ValueError):
        return None


def result_text(content):
    if isinstance(content, str):
        return content
    return "\n".join(b.get("text") or "" for b in content or [] if isinstance(b, dict) and b.get("type") == "text")


class Transcript:
    """Protokoll eines Agenten. Liest bei jedem Aufruf nur, was seit dem letzten Mal dazukam."""

    def __init__(self, path):
        self.path, self.pos = path, 0
        self.actions, self.pending, self.elements, self.shot = [], {}, [], None
        self.started = self.last = None

    def update(self):
        try:
            with open(self.path, "rb") as f:
                f.seek(self.pos)
                for line in f:
                    if not line.endswith(b"\n"):      # wird gerade noch geschrieben
                        break
                    self.pos += len(line)
                    if len(line) > 40_000 and b'"image"' in line:      # Bilddaten, liegen als PNG vor
                        continue
                    try:
                        entry = json.loads(line)
                    except ValueError:
                        continue
                    if isinstance(entry, dict):
                        self.entry(entry)
        except OSError:
            pass

    def entry(self, entry):
        kind, message = entry.get("type"), entry.get("message")
        if kind not in ("assistant", "user") or not isinstance(message, dict):
            return
        when = millis(entry.get("timestamp"))
        if when:
            self.started, self.last = self.started or when, when
        blocks = message.get("content")
        for b in blocks if isinstance(blocks, list) else []:
            if not isinstance(b, dict):
                continue
            if b.get("type") == "tool_use":
                self.tool(b, when)
            elif b.get("type") == "tool_result":
                self.result(b)
            elif b.get("type") == "text" and kind == "assistant" and (b.get("text") or "").strip():
                self.add(when, "note", b["text"].strip())

    def add(self, when, kind, label, **extra):
        label = SECRET.sub("(Passwort)", MAIL.sub("(Test-E-Mail)", label))
        action = dict({"t": when, "kind": kind, "label": label, "shot": self.shot}, **extra)
        self.actions.append(action)
        return action

    def tool(self, block, when):
        name, args = block.get("name"), block.get("input") or {}
        made = []
        if name == "Bash":
            command, made, moved = str(args.get("command") or ""), [], False
            for m in STEP.finditer(command):
                if m["sleep"] and int(m["sleep"]) < 5:      # kurzes Abwarten zwischen zwei Gesten
                    continue
                made.append(self.step(m, when, moved))
                moved = moved or bool(m["gesture"])
            if len(made) == 1 and "|" not in command:      # sonst sagt der Fehlercode nichts über die Geste
                made[0]["check"] = True
        elif name in ("Write", "Edit"):
            target = os.path.basename(str(args.get("file_path") or ""))
            made = [self.add(when, "report", {"report.md": "Schreibt den Bericht",
                                              "findings.json": "Trägt die Funde ein"}.get(target, "Macht Notizen"))]
        elif name == "Read" and str(args.get("file_path") or "").endswith("BRIEF.md"):
            made = [self.add(when, "report", "Liest den Auftrag")]
        if made:
            self.pending[block.get("id")] = made

    def step(self, m, when, moved):
        """moved: Im selben Befehl gab es schon eine Geste, der letzte Screenshot ist also überholt."""
        if m["shot"]:
            return self.add(when, "look", "Schaut auf den Bildschirm", new=m["shot"])
        if m["sleep"]:
            return self.add(when, "wait", f"Wartet {m['sleep']} Sekunden")
        if m["text"] is not None:
            hidden = "Tippt das Passwort ein" if SECRET.fullmatch(m["text"]) else "Tippt die Test-E-Mail ein" if MAIL.fullmatch(m["text"]) else None
            return self.add(when, "type", hidden or f"Schreibt „{m['text']}“")
        gesture, args = m["gesture"], m["args"].split()
        try:
            at = [float(a) for a in args]
        except ValueError:
            at = []
        if moved and gesture in ("tap", "long-press"):
            return self.add(when, "tap", "Tippt gleich weiter" if gesture == "tap" else "Hält gleich danach gedrückt")
        if gesture in ("tap", "long-press") and len(at) >= 2:
            verb, target = ("Tippt auf" if gesture == "tap" else "Hält"), self.target(at[0], at[1])
            return self.add(when, "tap", f"{verb} „{target}“{'' if gesture == 'tap' else ' gedrückt'}" if target else
                            ("Tippt auf den Bildschirm" if gesture == "tap" else "Hält den Finger auf dem Bildschirm"), at=at[:2])
        if gesture == "swipe" and len(at) >= 4:
            dx, dy = at[2] - at[0], at[3] - at[1]
            way = ("nach rechts" if dx > 0 else "nach links") if abs(dx) > abs(dy) else ("nach unten" if dy > 0 else "nach oben")
            return self.add(when, "swipe", f"Wischt {way}", **({} if moved else {"at": at[:4]}))
        return self.add(when, "move", {
            "scroll": "Scrollt nach oben" if "up" in args else "Scrollt nach unten", "back": "Geht zurück",
            "dismiss-sheet": "Zieht das Blatt nach unten zu", "enter": "Drückt Return",
            "home": "Geht zum iPhone-Startbildschirm", "open": "Öffnet Celado",
            "relaunch": "Startet Celado neu"}.get(gesture, "Bedient das iPhone"))

    def target(self, x, y):
        """Beschriftung des Elements an der Tippstelle, aus der Liste des letzten Screenshots."""
        best = None
        for kind, label, value, ex, ey in self.elements:
            away = max(abs(int(ex) - x), abs(int(ey) - y)) + (8 if kind == "text" else 0)
            if away <= 28 and label.strip() and (best is None or away < best[0]):
                best = (away, label)
        return best[1] if best else None

    def result(self, block):
        text = result_text(block.get("content"))
        for action in self.pending.pop(block.get("tool_use_id"), []):
            if action.get("new"):
                self.shot = action["shot"] = action.pop("new")      # erst jetzt ist das Bild fertig geschrieben
                self.elements = ELEMENT.findall(text)
                if "the app is no longer running" in text:
                    self.add(action["t"], "alert", "Celado läuft nicht mehr")
                for report in CRASH.findall(text):
                    if not any(a["kind"] == "alert" and report in a["label"] for a in self.actions):
                        self.add(action["t"], "alert", f"Absturzbericht: {report}")
            if action.pop("check", False) and block.get("is_error"):
                action["failed"] = True


class Watcher:
    def __init__(self, repo, projects):
        self.repo, self.projects = repo, projects
        self.lock, self.owners, self.seen, self.transcripts = threading.RLock(), {}, {}, {}
        self.ps_at, self.ps = 0, ([], [])

    # --- Quellen ---------------------------------------------------------------------------
    def wanted(self, arg):
        if arg != "all":
            return [p for p in arg.split(",") if PERSONA.fullmatch(p)]
        data = load_json(self.repo / "personas.json")
        return [p["id"] for p in data if isinstance(p, dict) and "id" in p] if isinstance(data, list) else []

    def processes(self):
        """(Personen des laufenden Laufs, Personen in der Warteschlange) aus der Prozessliste."""
        if time.time() - self.ps_at > 8:
            try:
                out = subprocess.run(["ps", "-axww", "-o", "command="], capture_output=True, text=True,
                                     errors="replace", timeout=10).stdout
            except (OSError, subprocess.SubprocessError):
                out = ""
            active, queue, command = [], [], r"scripts/local/run\.sh\s+([a-z0-9_,-]+)"
            for line in out.splitlines():
                m = re.match(r"(?:\S*/)?bash\s+\S*" + command, line)
                if m:
                    active = active or self.wanted(m[1])
                m = re.match(r"(?:\S*/)?bash\s+\S*?(queue\w*\.sh)\b", line)      # runs/queue*.sh wartet auf den Lauf davor
                if m:
                    try:
                        found = re.search(command, (self.repo / "runs" / m[1]).read_text(encoding="utf-8", errors="replace"))
                    except OSError:
                        found = None
                    queue += [p for p in self.wanted(found[1]) if p not in queue] if found else []
            self.ps_at, self.ps = time.time(), (active, [] if queue == active else queue)
        return self.ps

    def index(self):
        """Ordnet jedem Protokoll (Lauf, Person, Beginn) zu: Person aus dem ersten Screenshot-Befehl,
        Lauf nach der Startzeit. Solange noch kein Screenshot kam, wird später noch einmal nachgesehen."""
        starts = [(t, p.name) for p in (self.repo / "runs").glob("local-*") for t in [started(p.name)] if t]
        for path in self.projects.glob("*.jsonl"):
            if path in self.owners:
                continue
            try:
                size, changed = path.stat().st_size, path.stat().st_mtime
                if time.time() - changed > (HOURS + 12) * 3600:
                    self.owners[path] = None
                    continue
                if self.seen.get(path) == size:
                    continue
                self.seen[path], begin, persona = size, None, None
                with open(path, "rb") as f:
                    for line in f:
                        if len(line) > 40_000 and b'"image"' in line:
                            continue
                        text = line.decode("utf-8", "replace")
                        m = STAMP.search(text)
                        begin = begin or (millis(m[1]) if m else None)
                        m = OWNER.search(text)
                        if m and begin and '"tool_use"' in text:
                            persona = m[1]
                            break
            except OSError:
                continue
            runs = [r for r in starts if begin and r[0] * 1000 <= begin]
            if persona and runs:
                self.owners[path] = (max(runs)[1], persona, begin)

    def log_path(self, run, persona):
        paths = [p for p, owner in self.owners.items() if owner and owner[:2] == (run, persona) and p.exists()]
        return max(paths, key=lambda p: self.owners[p][2], default=None)

    def transcript(self, run, persona):
        path = self.log_path(run, persona)
        if path is None:
            return None
        if path not in self.transcripts:
            self.transcripts[path] = Transcript(path)
        self.transcripts[path].update()
        return self.transcripts[path]

    def folder(self, run, persona):
        """Ergebnisordner: nach dem Test unter runs/, während des Tests unter results/."""
        done = self.repo / "runs" / run / persona / "results"
        return done / persona if done.is_dir() else self.repo / "results" / persona

    # --- Zustand ---------------------------------------------------------------------------
    def tester(self, run, persona, live):
        folder, done = self.folder(run, persona), (self.repo / "runs" / run / persona / "results").is_dir()
        info = {"key": f"{run}/{persona}", "id": persona, "status": "done" if done else "live" if live else "open"}
        if not done and not live:
            return info
        path = self.log_path(run, persona)
        if path:
            info.update(started=self.owners[path][2], last=int(path.stat().st_mtime * 1000))
        if not done:
            return info
        findings = load_json(folder / "findings.json")
        findings = findings if isinstance(findings, dict) else {}
        issues = [i for i in findings.get("issues") or [] if isinstance(i, dict)]
        output = folder.parent / "agent-output.json"
        if not output.exists():
            info["status"] = "notstarted"      # run_agent.sh hat den Agenten nach der Startprüfung übersprungen
        elif not (folder / "findings.json").exists():
            errors = folder.parent / "agent-errors.txt"
            text = "".join(p.read_text(encoding="utf-8", errors="replace")[-20000:] for p in (output, errors) if p.exists())
            info["status"] = "limit" if LIMIT.search(text) else "aborted"
        else:
            info.update(score=findings.get("score"), counts={s: sum(i.get("severity") == s for i in issues) for s in SEVERITIES})
        return info

    def state(self):
        with self.lock:
            self.index()
            active, queue = self.processes()
            root, now = self.repo / "runs", time.time()
            names = sorted(p.name for p in root.glob("local-*") if RUN.fullmatch(p.name)) if root.is_dir() else []
            runs, current, phase = [], None, "idle"
            for name in names:
                start = started(name)
                if not start:
                    continue
                running = bool(active) and name == names[-1]
                if now - start > HOURS * 3600 and not running:
                    continue
                done = [p.name for p in sorted((root / name).iterdir(), key=lambda p: p.stat().st_mtime)
                        if (p / "results").is_dir()]
                order = (active + [p for p in done if p not in active]) if running else done
                if running:
                    waiting = [p for p in order if p not in done]
                    phase = "test" if done else "build"
                    here = [p for p in waiting if (self.repo / "results" / p).is_dir()]
                    if here:
                        current, phase = f"{name}/{here[0]}", "test"
                    elif waiting and done:
                        phase = "prepare"
                    elif not waiting:
                        phase = "finish"
                if order or running:
                    runs.append({"id": name, "start": int(start * 1000), "running": running,
                                 "testers": [self.tester(name, p, current == f"{name}/{p}") for p in order]})
            return {"now": int(now * 1000), "runs": runs, "queue": queue, "current": current, "phase": phase}

    def detail(self, run, persona, since):
        with self.lock:
            self.index()
            log, folder = self.transcript(run, persona), self.folder(run, persona)
            actions = log.actions if log else self.from_shots(folder)
            data = load_json(folder / "findings.json")
            issues = data.get("issues") if isinstance(data, dict) else None
            who = next((p for p in load_json(self.repo / "personas.json") or [] if p.get("id") == persona), {})
            # Die letzten Aktionen können noch ein Ergebnis bekommen: immer mitschicken
            start = max(0, min(since, len(actions)) - 12)
            return {"from": start, "total": len(actions), "actions": actions[start:],
                    "issues": [{k: i.get(k) for k in ("title", "severity", "screen", "screens")}
                               for i in issues or [] if isinstance(i, dict)],
                    "device": (who.get("device") or {}).get("simulator", ""), "profile": who.get("profile", ""),
                    "goal": who.get("goal", "")}

    @staticmethod
    def from_shots(folder):
        shots = sorted((p for p in folder.glob("*.png") if not p.stem.endswith("-raw")), key=lambda p: p.stat().st_mtime)
        return [{"t": int(p.stat().st_mtime * 1000), "kind": "look", "label": "Schaut auf den Bildschirm",
                 "shot": p.stem} for p in shots]


def handler(watcher, port):
    hosts = {f"localhost:{port}", f"127.0.0.1:{port}"}

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            try:
                self.answer()
            except OSError:      # run.sh verschiebt gerade Ergebnisse: die Seite fragt gleich noch einmal
                self.reply(503, b"", "text/plain")

        def answer(self):
            if self.headers.get("Host") not in hosts:      # keine fremden Webseiten über DNS-Tricks
                return self.reply(403, b"", "text/plain")
            url = urlparse(self.path)
            query = {k: v[0] for k, v in parse_qs(url.query).items()}
            run, _, persona = query.get("key", "").partition("/")
            valid = bool(RUN.fullmatch(run) and PERSONA.fullmatch(persona))
            if url.path == "/":
                return self.reply(200, (HERE / "dashboard.html").read_bytes(), "text/html; charset=utf-8")
            if url.path == "/api/state":
                return self.json(watcher.state())
            if url.path == "/api/tester" and valid:
                since = query.get("since", "0")
                return self.json(watcher.detail(run, persona, int(since) if since.isdigit() else 0))
            if url.path == "/shot" and valid and re.fullmatch(r"[\w-]{1,40}", query.get("n", "")):
                try:
                    return self.reply(200, (watcher.folder(run, persona) / f"{query['n']}.png").read_bytes(), "image/png",
                                      "private, max-age=86400")
                except OSError:
                    pass
            self.reply(404, b"", "text/plain")

        def json(self, data):
            self.reply(200, json.dumps(data, ensure_ascii=False).encode(), "application/json; charset=utf-8")

        def reply(self, code, body, kind, cache="no-store"):
            self.send_response(code)
            for k, v in (("Content-Type", kind), ("Content-Length", str(len(body))), ("Cache-Control", cache),
                         ("X-Content-Type-Options", "nosniff")):
                self.send_header(k, v)
            self.end_headers()
            try:
                self.wfile.write(body)
            except (BrokenPipeError, ConnectionResetError):
                pass

        def log_message(self, *args):
            pass

    return Handler


def main():
    ap = argparse.ArgumentParser(description="Live-Ansicht der lokalen KI-Tester")
    ap.add_argument("--repo", default="~/Developer/glowrep-tester", help="Tester-Kopie, in der run.sh läuft")
    ap.add_argument("--port", type=int, default=8787)
    args = ap.parse_args()
    repo = Path(args.repo).expanduser().resolve()
    config = Path(os.environ.get("CLAUDE_CONFIG_DIR", "~/.claude")).expanduser()
    projects = config / "projects" / re.sub(r"[^A-Za-z0-9]", "-", str(repo))
    server = ThreadingHTTPServer(("127.0.0.1", args.port), handler(Watcher(repo, projects), args.port))
    server.daemon_threads = True
    print(f"Tester live: http://localhost:{args.port}  (beenden mit Ctrl+C)", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
