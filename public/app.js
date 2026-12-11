const CATEGORY_ICONS = {
  "餐飲": "🍜",
  "交通": "🚇",
  "購物": "🛍️",
  "日用品": "🧴",
  "娛樂": "🎬",
  "醫療": "💊",
  "居住": "🏠",
  "其他": "📦",
};

const ALL_CATEGORIES = ["全部", ...Object.keys(CATEGORY_ICONS)];

const state = {
  month: new Date().toISOString().slice(0, 7),
  category: "全部",
  currency: "HK$",
  expenses: [],
  stats: null,
};

function fmtMoney(val) {
  const n = Number(val || 0);
  const str = Number.isInteger(n) ? n.toLocaleString() : n.toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  return `${state.currency}${str}`;
}

function showToast(msg) {
  const el = document.getElementById("toast");
  el.textContent = msg;
  el.classList.remove("hidden");
  clearTimeout(showToast._t);
  showToast._t = setTimeout(() => el.classList.add("hidden"), 2600);
}

function shiftMonth(delta) {
  const [y, m] = state.month.split("-").map(Number);
  const d = new Date(y, m - 1 + delta, 1);
  state.month = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}`;
  loadAll();
}

function renderFilters() {
  const container = document.getElementById("category-filters");
  container.innerHTML = ALL_CATEGORIES.map(
    (c) => `<button class="chip ${state.category === c ? "active" : ""}" data-cat="${c}">${c === "全部" ? "全部" : `${CATEGORY_ICONS[c]} ${c}`}</button>`
  ).join("");
  container.querySelectorAll(".chip").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.category = btn.dataset.cat;
      renderFilters();
      loadExpenses();
    });
  });
}

function renderExpenses() {
  const list = document.getElementById("expense-list");
  if (!state.expenses.length) {
    list.innerHTML = `<div class="empty-state">今個月未有消費紀錄<br/>試下用上面輸入框或者對住 Siri 講「買左一杯奶茶30紋」</div>`;
    return;
  }

  const groups = new Map();
  for (const item of state.expenses) {
    const day = item.created_at.slice(0, 10);
    if (!groups.has(day)) groups.set(day, []);
    groups.get(day).push(item);
  }

  list.innerHTML = Array.from(groups.entries())
    .map(([day, items]) => {
      const dayTotal = items.reduce((s, x) => s + Number(x.amount), 0);
      const rows = items
        .map((item) => {
          const icon = CATEGORY_ICONS[item.category] || "📦";
          const time = item.created_at.slice(11, 16);
          const siriBadge = item.source === "siri" ? `<span class="siri-tag">Siri</span>` : "";
          return `
            <div class="expense-item" data-id="${item.id}">
              <div class="cat-badge">${icon}</div>
              <div class="expense-info">
                <div class="expense-title">${escapeHtml(item.title)}</div>
                <div class="expense-meta">${item.category} · ${time} ${siriBadge}</div>
              </div>
              <div class="expense-amount">-${fmtMoney(item.amount)}</div>
            </div>
          `;
        })
        .join("");

      return `
        <div class="day-group">
          <div class="day-header">
            <span>${day}</span>
            <span>小計 ${fmtMoney(dayTotal)}</span>
          </div>
          <div class="day-items">${rows}</div>
        </div>
      `;
    })
    .join("");

  list.querySelectorAll(".expense-item").forEach((el) => {
    el.addEventListener("click", () => {
      const item = state.expenses.find((x) => x.id === Number(el.dataset.id));
      if (item) openEditModal(item);
    });
  });
}

function renderStats() {
  const s = state.stats;
  if (!s) return;
  state.currency = s.currency || "HK$";

  document.getElementById("current-month-label").textContent = s.month;
  document.getElementById("month-total").textContent = fmtMoney(s.month_total);
  document.getElementById("today-total").textContent = fmtMoney(s.today_total);

  const budget = Number(s.monthly_budget || 0);
  const pct = budget > 0 ? Math.min(100, Math.round((s.month_total / budget) * 100)) : 0;
  const remain = budget - s.month_total;
  document.getElementById("budget-text").textContent = `預算進度 ${pct}%（${s.month_count} 筆）`;
  document.getElementById("budget-remain").textContent =
    remain >= 0 ? `剩餘 ${fmtMoney(remain)}` : `超支 ${fmtMoney(Math.abs(remain))}`;
  const fill = document.getElementById("budget-fill");
  fill.style.width = `${pct}%`;
  fill.classList.toggle("over", remain < 0);

  // Category chart
  const catEl = document.getElementById("category-chart");
  if (!s.by_category.length) {
    catEl.innerHTML = `<div class="empty-state">暫無統計資料</div>`;
  } else {
    catEl.innerHTML = s.by_category
      .map((c) => {
        const share = s.month_total > 0 ? Math.round((c.total / s.month_total) * 100) : 0;
        const icon = CATEGORY_ICONS[c.category] || "📦";
        return `
          <div>
            <div class="bar-item-top">
              <span>${icon} ${c.category} (${c.count}筆)</span>
              <strong>${fmtMoney(c.total)} · ${share}%</strong>
            </div>
            <div class="bar-track"><div class="bar-fill" style="width:${share}%"></div></div>
          </div>
        `;
      })
      .join("");
  }

  // Daily chart
  const dayEl = document.getElementById("daily-chart");
  if (!s.by_day.length) {
    dayEl.innerHTML = `<div class="empty-state" style="width:100%">暫無每日資料</div>`;
  } else {
    const maxVal = Math.max(...s.by_day.map((d) => Number(d.total)), 1);
    dayEl.innerHTML = s.by_day
      .map((d) => {
        const h = Math.max(6, Math.round((Number(d.total) / maxVal) * 105));
        return `
          <div class="daily-col" title="${d.day}: ${fmtMoney(d.total)}">
            <div class="daily-bar" style="height:${h}px"></div>
            <span class="daily-label">${d.day.slice(8)}</span>
          </div>
        `;
      })
      .join("");
  }
}

function escapeHtml(str) {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

async function loadExpenses() {
  const params = new URLSearchParams({ month: state.month });
  if (state.category !== "全部") params.set("category", state.category);
  const res = await fetch(`/api/expenses?${params}`);
  const data = await res.json();
  state.expenses = data.expenses || [];
  renderExpenses();
}

async function loadStats() {
  const res = await fetch(`/api/stats?month=${state.month}`);
  state.stats = await res.json();
  renderStats();
}

async function loadSettings() {
  const [setRes, infoRes] = await Promise.all([fetch("/api/settings"), fetch("/api/info")]);
  const settings = await setRes.json();
  const info = await infoRes.json();
  document.getElementById("setting-budget").value = settings.monthly_budget || "5000";
  document.getElementById("setting-currency").value = settings.currency || "HK$";
  document.getElementById("siri-url").textContent = info.voice_url;
}

async function loadAll() {
  await loadStats();
  await loadExpenses();
}

function openEditModal(item) {
  document.getElementById("edit-id").value = item.id;
  document.getElementById("edit-title").value = item.title;
  document.getElementById("edit-amount").value = item.amount;
  document.getElementById("edit-category").value = item.category;
  document.getElementById("edit-notes").value = item.notes || "";
  document.getElementById("edit-modal").classList.remove("hidden");
}

function closeEditModal() {
  document.getElementById("edit-modal").classList.add("hidden");
}

// Event Listeners
document.getElementById("prev-month").addEventListener("click", () => shiftMonth(-1));
document.getElementById("next-month").addEventListener("click", () => shiftMonth(1));

document.getElementById("quick-voice-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const input = document.getElementById("quick-voice-input");
  const text = input.value.trim();
  if (!text) return;
  const res = await fetch("/api/voice", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ text, source: "manual" }),
  });
  const data = await res.json();
  if (data.ok) {
    input.value = "";
    showToast(data.reply);
    loadAll();
  } else {
    showToast(data.error || "記錄失敗");
  }
});

document.getElementById("close-modal").addEventListener("click", closeEditModal);
document.getElementById("edit-modal").addEventListener("click", (e) => {
  if (e.target.id === "edit-modal") closeEditModal();
});

document.getElementById("edit-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const id = document.getElementById("edit-id").value;
  await fetch(`/api/expenses/${id}`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      title: document.getElementById("edit-title").value,
      amount: Number(document.getElementById("edit-amount").value),
      category: document.getElementById("edit-category").value,
      notes: document.getElementById("edit-notes").value,
    }),
  });
  closeEditModal();
  showToast("已更新消費紀錄");
  loadAll();
});

document.getElementById("delete-expense-btn").addEventListener("click", async () => {
  const id = document.getElementById("edit-id").value;
  await fetch(`/api/expenses/${id}`, { method: "DELETE" });
  closeEditModal();
  showToast("已刪除紀錄");
  loadAll();
});

document.getElementById("settings-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  await fetch("/api/settings", {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      monthly_budget: document.getElementById("setting-budget").value,
      currency: document.getElementById("setting-currency").value,
    }),
  });
  showToast("設定已儲存");
  loadAll();
});

document.getElementById("copy-siri-url").addEventListener("click", async () => {
  const url = document.getElementById("siri-url").textContent;
  await navigator.clipboard.writeText(url);
  showToast("已複製 Siri API 網址");
});

document.getElementById("export-csv-btn").addEventListener("click", () => {
  window.location.href = `/api/export.csv?month=${state.month}`;
});

// Tabs
const TAB_TITLES = { home: "記帳本", stats: "消費統計", ai: "AI 助手", settings: "設定" };
document.querySelectorAll(".tab-btn").forEach((btn) => {
  btn.addEventListener("click", () => {
    const tab = btn.dataset.tab;
    document.querySelectorAll(".tab-btn").forEach((b) => b.classList.toggle("active", b === btn));
    document.querySelectorAll(".tab-view").forEach((v) => v.classList.toggle("active", v.id === `tab-${tab}`));
    document.getElementById("page-title").textContent = TAB_TITLES[tab];
  });
});

if ("serviceWorker" in navigator) {
  navigator.serviceWorker.register("/sw.js").catch(() => {});
}

renderFilters();
loadAll();
loadSettings();
