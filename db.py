import csv
import io
import sqlite3
from datetime import datetime
from pathlib import Path
from typing import Any, Optional

DB_PATH = Path(__file__).parent / "expenses.db"


def get_conn() -> sqlite3.Connection:
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def init_db() -> None:
    with get_conn() as conn:
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS expenses (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                amount REAL NOT NULL,
                title TEXT NOT NULL,
                category TEXT NOT NULL DEFAULT '其他',
                raw_text TEXT NOT NULL DEFAULT '',
                source TEXT NOT NULL DEFAULT 'manual',
                notes TEXT NOT NULL DEFAULT '',
                ai_analyzed INTEGER NOT NULL DEFAULT 0,
                created_at TEXT NOT NULL
            )
            """
        )
        conn.execute(
            """
            CREATE TABLE IF NOT EXISTS settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
            )
            """
        )
        conn.execute(
            "INSERT OR IGNORE INTO settings (key, value) VALUES ('monthly_budget', '5000')"
        )
        conn.execute(
            "INSERT OR IGNORE INTO settings (key, value) VALUES ('currency', 'HK$')"
        )
        conn.commit()


def add_expense(
    amount: float,
    title: str,
    category: str = "其他",
    raw_text: str = "",
    source: str = "manual",
    notes: str = "",
    created_at: Optional[str] = None,
) -> dict[str, Any]:
    ts = created_at or datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    with get_conn() as conn:
        cur = conn.execute(
            """
            INSERT INTO expenses (amount, title, category, raw_text, source, notes, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            (round(float(amount), 2), title.strip(), category.strip(), raw_text, source, notes, ts),
        )
        conn.commit()
        row = conn.execute("SELECT * FROM expenses WHERE id = ?", (cur.lastrowid,)).fetchone()
        return dict(row)


def list_expenses(
    month: Optional[str] = None,
    category: Optional[str] = None,
    q: Optional[str] = None,
    limit: int = 200,
) -> list[dict[str, Any]]:
    clauses: list[str] = []
    params: list[Any] = []

    if month:
        clauses.append("substr(created_at, 1, 7) = ?")
        params.append(month)
    if category and category != "全部":
        clauses.append("category = ?")
        params.append(category)
    if q:
        clauses.append("(title LIKE ? OR raw_text LIKE ? OR notes LIKE ?)")
        like = f"%{q}%"
        params.extend([like, like, like])

    where = f"WHERE {' AND '.join(clauses)}" if clauses else ""
    sql = f"SELECT * FROM expenses {where} ORDER BY created_at DESC, id DESC LIMIT ?"
    params.append(limit)

    with get_conn() as conn:
        rows = conn.execute(sql, params).fetchall()
        return [dict(r) for r in rows]


def update_expense(
    expense_id: int,
    amount: float,
    title: str,
    category: str,
    notes: str = "",
) -> Optional[dict[str, Any]]:
    with get_conn() as conn:
        conn.execute(
            """
            UPDATE expenses
            SET amount = ?, title = ?, category = ?, notes = ?
            WHERE id = ?
            """,
            (round(float(amount), 2), title.strip(), category.strip(), notes.strip(), expense_id),
        )
        conn.commit()
        row = conn.execute("SELECT * FROM expenses WHERE id = ?", (expense_id,)).fetchone()
        return dict(row) if row else None


def delete_expense(expense_id: int) -> bool:
    with get_conn() as conn:
        cur = conn.execute("DELETE FROM expenses WHERE id = ?", (expense_id,))
        conn.commit()
        return cur.rowcount > 0


def get_settings() -> dict[str, str]:
    with get_conn() as conn:
        rows = conn.execute("SELECT key, value FROM settings").fetchall()
        return {r["key"]: r["value"] for r in rows}


def update_settings(updates: dict[str, Any]) -> dict[str, str]:
    allowed = {"monthly_budget", "currency"}
    with get_conn() as conn:
        for k, v in updates.items():
            if k in allowed:
                conn.execute(
                    "INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)",
                    (k, str(v)),
                )
        conn.commit()
    return get_settings()


def get_stats(month: Optional[str] = None) -> dict[str, Any]:
    now = datetime.now()
    target_month = month or now.strftime("%Y-%m")
    today = now.strftime("%Y-%m-%d")
    settings = get_settings()

    with get_conn() as conn:
        today_total = conn.execute(
            "SELECT COALESCE(SUM(amount), 0) FROM expenses WHERE substr(created_at, 1, 10) = ?",
            (today,),
        ).fetchone()[0]

        month_total = conn.execute(
            "SELECT COALESCE(SUM(amount), 0) FROM expenses WHERE substr(created_at, 1, 7) = ?",
            (target_month,),
        ).fetchone()[0]

        month_count = conn.execute(
            "SELECT COUNT(*) FROM expenses WHERE substr(created_at, 1, 7) = ?",
            (target_month,),
        ).fetchone()[0]

        by_category = conn.execute(
            """
            SELECT category, COALESCE(SUM(amount), 0) AS total, COUNT(*) AS count
            FROM expenses
            WHERE substr(created_at, 1, 7) = ?
            GROUP BY category
            ORDER BY total DESC
            """,
            (target_month,),
        ).fetchall()

        by_day = conn.execute(
            """
            SELECT substr(created_at, 1, 10) AS day, COALESCE(SUM(amount), 0) AS total
            FROM expenses
            WHERE substr(created_at, 1, 7) = ?
            GROUP BY day
            ORDER BY day ASC
            """,
            (target_month,),
        ).fetchall()

    return {
        "month": target_month,
        "today_total": round(float(today_total), 2),
        "month_total": round(float(month_total), 2),
        "month_count": int(month_count),
        "monthly_budget": float(settings.get("monthly_budget", "5000")),
        "currency": settings.get("currency", "HK$"),
        "by_category": [dict(r) for r in by_category],
        "by_day": [dict(r) for r in by_day],
    }


def export_csv(month: Optional[str] = None) -> str:
    rows = list_expenses(month=month, limit=10000)
    buf = io.StringIO()
    writer = csv.writer(buf)
    writer.writerow(["ID", "時間", "項目", "分類", "金額", "來源", "原始語音", "備註"])
    for r in rows:
        writer.writerow([
            r["id"], r["created_at"], r["title"], r["category"],
            r["amount"], r["source"], r["raw_text"], r["notes"],
        ])
    return "\ufeff" + buf.getvalue()
