import re
from dataclasses import dataclass
from typing import Optional

CATEGORIES = {
    "餐飲": [
        "奶茶", "咖啡", "茶", "飲", "喝", "食", "吃", "飯", "麵", "粉", "早餐", "午餐", "晚餐",
        "宵夜", "下午茶", "外賣", "麥當勞", "肯德基", "茶餐廳", "壽司", "火鍋", "燒烤",
        "麵包", "蛋糕", "甜品", "雪糕", "水果", "飲料", "水", "酒", "啤酒", "拉麵", "米線",
        "雞排", "便當", "手搖", "星巴克", "starbucks", "kfc", "mcdonald", "cafe",
    ],
    "交通": [
        "的士", "計程車", "uber", "地鐵", "港鐵", "mtr", "巴士", "公車", "小巴", "火車",
        "高鐵", "機票", "油錢", "入油", "加油", "停車", "泊車", "八達通", "悠遊卡", "車費",
        "搭車", "坐車", "船", "渡輪", "過海",
    ],
    "購物": [
        "衫", "衣", "褲", "鞋", "袋", "包", "帽", "錶", "淘寶", "網購", "amazon", "買野",
        "化妝品", "護膚品", "香水", "耳機", "手機", "電腦", "配件", "禮物", "書", "文具",
    ],
    "日用品": [
        "超市", "百佳", "惠康", "759", "萬寧", "屈臣氏", "全聯", "7-11", "ok便利店",
        "紙巾", "洗頭水", "沐浴露", "牙膏", "洗衣液", "日用品", "雜貨", "家品",
    ],
    "娛樂": [
        "戲飛", "電影", "唱k", "遊戲", "game", "switch", "ps5", "steam", "netflix",
        "spotify", "youtube", "演唱會", "門票", "展覽", "旅遊", "酒店", "按摩", "健身",
    ],
    "醫療": [
        "醫生", "睇醫生", "診所", "醫院", "藥", "藥房", "牙醫", "體檢", "保健品",
    ],
    "居住": [
        "租", "房租", "水費", "電費", "煤氣", "管理費", "上網", "寬頻", "電話費", "月費",
    ],
}

CHINESE_DIGITS = {
    "零": 0, "〇": 0, "一": 1, "二": 2, "兩": 2, "两": 2, "三": 3, "四": 4,
    "五": 5, "六": 6, "七": 7, "八": 8, "九": 9,
}

CHINESE_UNITS = {
    "十": 10, "拾": 10, "廿": 20, "卅": 30, "百": 100, "佰": 100,
    "千": 1000, "仟": 1000, "萬": 10000, "万": 10000,
}

PREFIX_PATTERN = re.compile(
    r"^\s*(?:幫我|請幫我|帮我|请帮我)?\s*(?:記錄|记录|記帳|记账|記低|记低|記下|记下|寫低|写低)\s*[:：,，\s]*"
)

CURRENCY_WORDS = r"(?:蚊雞|蚊|紋|文|元|塊錢|塊|块|港幣|港紙|港元|台幣|人民幣|hkd|twd|rmb|cny|usd|\$)"


@dataclass
class ParsedExpense:
    amount: float
    title: str
    category: str
    raw_text: str


def chinese_to_number(text: str) -> Optional[float]:
    """Convert Cantonese/Chinese numeral strings like '三十', '廿五', '一百二十', '三十五蚊半'."""
    if not text:
        return None
    half = False
    if text.endswith("半"):
        half = True
        text = text[:-1]
        if not text:
            return 0.5

    total = 0
    section = 0
    number = 0

    for ch in text:
        if ch in CHINESE_DIGITS:
            number = CHINESE_DIGITS[ch]
        elif ch in ("廿", "卅"):
            unit = CHINESE_UNITS[ch]
            section += unit
            number = 0
        elif ch in CHINESE_UNITS:
            unit = CHINESE_UNITS[ch]
            if unit == 10000:
                section = (section + number) * unit
                total += section
                section = 0
                number = 0
            else:
                if number == 0:
                    number = 1
                section += number * unit
                number = 0
        else:
            return None

    result = float(total + section + number)
    if half:
        result += 0.5
    return result if result > 0 else None


def detect_category(text: str) -> str:
    lower = text.lower()
    for category, keywords in CATEGORIES.items():
        for kw in keywords:
            if kw in lower:
                return category
    return "其他"


def parse_voice_expense(raw_text: str) -> ParsedExpense:
    """
    Parse natural Cantonese/Chinese voice input into structured expense data.
    Phase 2: Can be swapped or augmented with a local server AI parser.
    """
    cleaned = PREFIX_PATTERN.sub("", (raw_text or "").strip()).strip()
    amount: Optional[float] = None
    matched_span: Optional[tuple[int, int]] = None

    # 1. Currency symbol before number: $30, HK$30.5, 港幣30
    m = re.search(r"(?:hk\$|nt\$|\$|港幣|台幣|人民幣)\s*(\d+(?:\.\d{1,2})?)", cleaned, re.IGNORECASE)
    if m:
        amount = float(m.group(1))
        matched_span = m.span()

    # 2. Number followed by currency word: 30蚊, 30紋, 30.5元, 30蚊半
    if amount is None:
        m = re.search(rf"(\d+(?:\.\d{{1,2}})?)\s*{CURRENCY_WORDS}(半)?", cleaned, re.IGNORECASE)
        if m:
            amount = float(m.group(1)) + (0.5 if m.group(2) else 0.0)
            matched_span = m.span()

    # 3. Chinese numeral followed by currency word: 三十蚊, 廿五蚊, 一百二十元, 三十蚊半
    if amount is None:
        m = re.search(
            rf"([零〇一二兩两三四五六七八九十拾廿卅百佰千仟萬万]+)\s*{CURRENCY_WORDS}(半)?",
            cleaned,
            re.IGNORECASE,
        )
        if m:
            val = chinese_to_number(m.group(1) + ("半" if m.group(2) else ""))
            if val is not None:
                amount = val
                matched_span = m.span()

    # 4. Fallback: last standalone Arabic number in the sentence
    if amount is None:
        matches = list(re.finditer(r"(\d+(?:\.\d{1,2})?)", cleaned))
        if matches:
            last = matches[-1]
            amount = float(last.group(1))
            matched_span = last.span()

    if amount is None:
        amount = 0.0

    # Extract clean title by removing the matched amount phrase
    if matched_span:
        before = cleaned[: matched_span[0]].strip()
        after = cleaned[matched_span[1] :].strip()
        title = f"{before} {after}".strip()
    else:
        title = cleaned

    # Clean stray connectors/punctuation at edges
    title = re.sub(r"^[，,。.\-：:花了用了洗左洗咗消費了消費咗\s]+", "", title)
    title = re.sub(r"[，,。.\-：:花了用了洗左洗咗\s]+$", "", title)
    if not title:
        title = "一般消費"

    category = detect_category(cleaned)
    return ParsedExpense(
        amount=round(amount, 2),
        title=title,
        category=category,
        raw_text=raw_text.strip(),
    )
