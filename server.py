import json
import mimetypes
import os
import re
import socket
import subprocess
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import db
from parser import parse_voice_expense

PUBLIC_DIR = Path(__file__).parent / "public"
PORT = int(os.environ.get("PORT", "8765"))
HERMES_EXE = Path(os.environ.get("LOCALAPPDATA", r"C:\Users\hurry\AppData\Local")) / "hermes" / "bin" / "hermes.exe"
HERMES_PROFILE = os.environ.get("HERMES_PROFILE", "expense-assistant")
HERMES_PROFILE_DIR = Path(os.environ.get("LOCALAPPDATA", r"C:\Users\hurry\AppData\Local")) / "hermes" / "profiles" / HERMES_PROFILE
ANSI_RE = re.compile(r"\x1B(?:[@-Z\\-_]|\[[0-?]*[ -/]*[@-~])")


def load_hermes_env(key: str) -> str:
    env_file = HERMES_PROFILE_DIR / ".env"
    if not env_file.is_file():
        return ""
    for line in env_file.read_text(encoding="utf-8", errors="ignore").splitlines():
        if line.startswith(f"{key}="):
            return line.split("=", 1)[1].strip().strip('"').strip("'")
    return ""


def call_fast_deepseek(question: str, summary: str) -> str | None:
    api_key = os.environ.get("DEEPSEEK_API_KEY") or load_hermes_env("DEEPSEEK_API_KEY")
    if not api_key:
        return None
    soul_path = HERMES_PROFILE_DIR / "SOUL.md"
    system_prompt = (
        soul_path.read_text(encoding="utf-8", errors="ignore").strip()
        if soul_path.is_file()
        else "你是用戶 iPhone 語音記帳本的廣東話私人財務助手，請用簡潔親切的廣東話直接回答。"
    )
    payload = {
        "model": os.environ.get("HERMES_MODEL", "deepseek-flash"),
        "messages": [
            {"role": "system", "content": system_prompt},
            {"role": "user", "content": f"以下是我的帳務資料：\n{summary}\n\n問題：{question}"},
        ],
        "temperature": 0.3,
        "max_tokens": 512,
    }
    req = urllib.request.Request(
        "https://api.deepseek.com/chat/completions",
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=25) as resp:
        res = json.loads(resp.read().decode("utf-8"))
        return res["choices"][0]["message"]["content"].strip()


def get_lan_ip() -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"


def format_amount(amount: float) -> str:
    return f"{int(amount)}" if amount == int(amount) else f"{amount:.2f}"


class ExpenseHandler(BaseHTTPRequestHandler):
    def log_message(self, format: str, *args) -> None:
        print(f"[{self.log_date_time_string()}] {self.address_string()} - {format % args}")

    def send_json(self, data, status: int = 200) -> None:
        body = json.dumps(data, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.end_headers()
        self.wfile.write(body)

    def read_body(self) -> bytes:
        length = int(self.headers.get("Content-Length", "0") or "0")
        return self.rfile.read(length) if length > 0 else b""

    def read_json_or_text(self) -> tuple[dict, str]:
        raw = self.read_body().decode("utf-8", errors="replace").strip()
        if not raw:
            return {}, ""
        try:
            parsed = json.loads(raw)
            if isinstance(parsed, dict):
                return parsed, str(parsed.get("text", ""))
        except json.JSONDecodeError:
            pass
        return {}, raw

    def do_OPTIONS(self) -> None:
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.end_headers()

    def handle_voice_record(self, text: str, source: str = "siri") -> None:
        if not text.strip():
            self.send_json({"ok": False, "error": "缺少語音文字 (text)", "reply": "聽唔清楚，請再講一次。"}, 400)
            return
        parsed = parse_voice_expense(text)
        item = db.add_expense(
            amount=parsed.amount,
            title=parsed.title,
            category=parsed.category,
            raw_text=parsed.raw_text,
            source=source,
        )
        currency = db.get_settings().get("currency", "HK$")
        amt_str = format_amount(item["amount"])
        if item["amount"] > 0:
            reply = f"已記錄：{item['title']}，{currency}{amt_str}（{item['category']}）"
        else:
            reply = f"已記錄：{item['title']}，但未偵測到金額，請稍後在 App 補填。"
        self.send_json({"ok": True, "expense": item, "reply": reply}, 201)

    def do_GET(self) -> None:
        parsed_url = urlparse(self.path)
        path = parsed_url.path
        qs = parse_qs(parsed_url.query)

        if path == "/api/info":
            ip = get_lan_ip()
            self.send_json({
                "lan_ip": ip,
                "port": PORT,
                "base_url": f"http://{ip}:{PORT}",
                "voice_url": f"http://{ip}:{PORT}/api/voice",
            })
            return

        if path == "/api/ai/chat":
            data, _ = self.read_json_or_text()
            question = str(data.get("question", "")).strip()
            if not question:
                self.send_json({"ok": False, "error": "請輸入問題"}, 400)
                return
            summary = str(data.get("summary", "")).strip()
            try:
                fast_reply = call_fast_deepseek(question, summary)
                if fast_reply:
                    self.send_json({"ok": True, "reply": fast_reply})
                    return
            except Exception:
                pass
            prompt = (
                f"你是用戶 iPhone 語音記帳本的廣東話私人財務助手。不要呼叫任何工具或執行指令，直接根據以下資料心算並用簡潔親切的廣東話回答（適合手機閱讀）：\n"
                f"{summary}\n\n"
                f"用戶問題：{question}"
            )
            try:
                hermes_cmd = str(HERMES_EXE) if HERMES_EXE.is_file() else "hermes"
                hermes_model = os.environ.get("HERMES_MODEL", "deepseek-flash")
                proc = subprocess.run(
                    [hermes_cmd, "-p", HERMES_PROFILE, "-m", hermes_model, "--reasoning", "low", "chat", "-q", prompt],
                    capture_output=True,
                    text=True,
                    encoding="utf-8",
                    errors="replace",
                    timeout=90,
                )
                raw_out = (proc.stdout or "").strip()
                clean = ANSI_RE.sub("", raw_out).strip()
                if "Resume this session with:" in clean:
                    clean = clean.split("Resume this session with:", 1)[0].strip()
                if "☤ Hermes" in clean:
                    clean = clean.rsplit("☤ Hermes", 1)[1].strip()
                elif "Query:" in clean:
                    parts = clean.split("請直接用簡潔親切的廣東話／繁體中文回答，適合手機閱讀。", 1)
                    if len(parts) == 2:
                        clean = parts[1].strip()
                clean = clean.strip("─_-\n\r ")
                if not clean:
                    err = ANSI_RE.sub("", (proc.stderr or "")).strip()
                    self.send_json({"ok": False, "error": err or "Hermes 沒有回傳內容"}, 502)
                    return
                self.send_json({"ok": True, "reply": clean})
            except subprocess.TimeoutExpired:
                self.send_json({"ok": False, "error": "AI 回應逾時，請稍後再試"}, 504)
            except Exception as exc:
                self.send_json({"ok": False, "error": f"呼叫 Hermes 失敗: {exc}"}, 500)
            return

        if path == "/api/voice":
            text = (qs.get("text") or [""])[0]
            self.handle_voice_record(text, source="siri")
            return

        if path == "/api/expenses":
            month = (qs.get("month") or [None])[0]
            category = (qs.get("category") or [None])[0]
            q = (qs.get("q") or [None])[0]
            self.send_json({"expenses": db.list_expenses(month=month, category=category, q=q)})
            return

        if path == "/api/stats":
            month = (qs.get("month") or [None])[0]
            self.send_json(db.get_stats(month=month))
            return

        if path == "/api/settings":
            self.send_json(db.get_settings())
            return

        if path == "/api/export.csv":
            month = (qs.get("month") or [None])[0]
            csv_data = db.export_csv(month=month).encode("utf-8")
            filename = f"expenses-{month or 'all'}.csv"
            self.send_response(200)
            self.send_header("Content-Type", "text/csv; charset=utf-8")
            self.send_header("Content-Disposition", f'attachment; filename="{filename}"')
            self.send_header("Content-Length", str(len(csv_data)))
            self.end_headers()
            self.wfile.write(csv_data)
            return

        # Static files
        rel_path = "index.html" if path == "/" else path.lstrip("/")
        file_path = (PUBLIC_DIR / rel_path).resolve()
        if not str(file_path).startswith(str(PUBLIC_DIR.resolve())) or not file_path.is_file():
            self.send_json({"error": "Not found"}, 404)
            return

        mime, _ = mimetypes.guess_type(str(file_path))
        if file_path.suffix == ".webmanifest" or file_path.name == "manifest.json":
            mime = "application/manifest+json; charset=utf-8"
        elif mime and mime.startswith("text/"):
            mime = f"{mime}; charset=utf-8"
        elif file_path.suffix == ".js":
            mime = "application/javascript; charset=utf-8"
        elif file_path.suffix == ".svg":
            mime = "image/svg+xml"

        content = file_path.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", mime or "application/octet-stream")
        self.send_header("Content-Length", str(len(content)))
        self.end_headers()
        self.wfile.write(content)

    def do_POST(self) -> None:
        parsed_url = urlparse(self.path)
        path = parsed_url.path
        qs = parse_qs(parsed_url.query)

        if path == "/api/ai/chat":
            data, _ = self.read_json_or_text()
            question = str(data.get("question", "")).strip()
            if not question:
                self.send_json({"ok": False, "error": "請輸入問題"}, 400)
                return
            summary = str(data.get("summary", "")).strip()
            try:
                fast_reply = call_fast_deepseek(question, summary)
                if fast_reply:
                    self.send_json({"ok": True, "reply": fast_reply})
                    return
            except Exception:
                pass
            prompt = (
                f"你是用戶 iPhone 語音記帳本的廣東話私人財務助手。不要呼叫任何工具或執行指令，直接根據以下資料心算並用簡潔親切的廣東話回答（適合手機閱讀）：\n"
                f"{summary}\n\n"
                f"用戶問題：{question}"
            )
            try:
                hermes_cmd = str(HERMES_EXE) if HERMES_EXE.is_file() else "hermes"
                hermes_model = os.environ.get("HERMES_MODEL", "deepseek-flash")
                proc = subprocess.run(
                    [hermes_cmd, "-p", HERMES_PROFILE, "-m", hermes_model, "--reasoning", "low", "chat", "-q", prompt],
                    capture_output=True,
                    text=True,
                    encoding="utf-8",
                    errors="replace",
                    timeout=90,
                )
                raw_out = (proc.stdout or "").strip()
                clean = ANSI_RE.sub("", raw_out).strip()
                if "Resume this session with:" in clean:
                    clean = clean.split("Resume this session with:", 1)[0].strip()
                if "☤ Hermes" in clean:
                    clean = clean.rsplit("☤ Hermes", 1)[1].strip()
                elif "Query:" in clean:
                    parts = clean.split("請直接用簡潔親切的廣東話／繁體中文回答，適合手機閱讀。", 1)
                    if len(parts) == 2:
                        clean = parts[1].strip()
                clean = clean.strip("─_-\n\r ")
                if not clean:
                    err = ANSI_RE.sub("", (proc.stderr or "")).strip()
                    self.send_json({"ok": False, "error": err or "Hermes 沒有回傳內容"}, 502)
                    return
                self.send_json({"ok": True, "reply": clean})
            except subprocess.TimeoutExpired:
                self.send_json({"ok": False, "error": "AI 回應逾時，請稍後再試"}, 504)
            except Exception as exc:
                self.send_json({"ok": False, "error": f"呼叫 Hermes 失敗: {exc}"}, 500)
            return

        if path == "/api/voice":
            data, raw_text = self.read_json_or_text()
            text = raw_text or (qs.get("text") or [""])[0]
            source = str(data.get("source", "siri")) if data else "siri"
            self.handle_voice_record(text, source=source)
            return

        if path == "/api/expenses":
            data, _ = self.read_json_or_text()
            try:
                amount = float(data.get("amount", 0))
            except (TypeError, ValueError):
                self.send_json({"error": "金額格式錯誤"}, 400)
                return
            title = str(data.get("title", "")).strip() or "一般消費"
            category = str(data.get("category", "其他")).strip() or "其他"
            notes = str(data.get("notes", "")).strip()
            item = db.add_expense(amount=amount, title=title, category=category, notes=notes, source="manual")
            self.send_json({"ok": True, "expense": item}, 201)
            return

        self.send_json({"error": "Not found"}, 404)

    def do_PUT(self) -> None:
        path = urlparse(self.path).path

        if path == "/api/settings":
            data, _ = self.read_json_or_text()
            updated = db.update_settings(data)
            self.send_json({"ok": True, "settings": updated})
            return

        if path.startswith("/api/expenses/"):
            try:
                expense_id = int(path.split("/")[-1])
            except ValueError:
                self.send_json({"error": "無效的 ID"}, 400)
                return
            data, _ = self.read_json_or_text()
            updated = db.update_expense(
                expense_id=expense_id,
                amount=float(data.get("amount", 0)),
                title=str(data.get("title", "一般消費")),
                category=str(data.get("category", "其他")),
                notes=str(data.get("notes", "")),
            )
            if not updated:
                self.send_json({"error": "找不到該筆紀錄"}, 404)
                return
            self.send_json({"ok": True, "expense": updated})
            return

        self.send_json({"error": "Not found"}, 404)

    def do_DELETE(self) -> None:
        path = urlparse(self.path).path
        if path.startswith("/api/expenses/"):
            try:
                expense_id = int(path.split("/")[-1])
            except ValueError:
                self.send_json({"error": "無效的 ID"}, 400)
                return
            ok = db.delete_expense(expense_id)
            self.send_json({"ok": ok}, 200 if ok else 404)
            return
        self.send_json({"error": "Not found"}, 404)


def run() -> None:
    db.init_db()
    ip = get_lan_ip()
    server = ThreadingHTTPServer(("0.0.0.0", PORT), ExpenseHandler)
    print("=" * 56)
    print("  語音記帳本伺服器已啟動！")
    print(f"  本機網址:   http://localhost:{PORT}")
    print(f"  iPhone網址: http://{ip}:{PORT}")
    print(f"  Siri API:   http://{ip}:{PORT}/api/voice")
    print("=" * 56)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n伺服器已停止。")


if __name__ == "__main__":
    run()
