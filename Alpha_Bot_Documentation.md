# Alpha Bot v1 — Institutional-Grade EMA Trend Pullback EA

## Overview
Alpha Bot is a professional, trend-following Expert Advisor that combines **EMA pullback zone entries** with **session breakout confirmation**. Every trade uses a hard Stop Loss, a 1:2 Risk-to-Reward ratio, and dynamic lot sizing based on 1% equity risk per trade. It is designed for XAUUSD (Gold) on the H1 timeframe.

Unlike grid-based EAs, Alpha Bot never averages down. Each trade is independent with a defined risk, making it suitable for funded accounts and prop firm challenges.

---

## Strategy Logic (How It Works)

### Step 1: Trend Direction (200 EMA Filter)
*   Price **above** 200 EMA → Only **BUY** setups.
*   Price **below** 200 EMA → Only **SELL** setups.
*   Price near 200 EMA (within 20-point buffer) → **No trades** (neutral zone).

### Step 2: Pullback Zone (20 EMA — 50 EMA)
*   The bot waits for price to pull back into the zone between the **20 EMA** and **50 EMA**.
*   This zone acts as dynamic support (in uptrends) or dynamic resistance (in downtrends).
*   A configurable `PullbackTolerance` (default: 50 points) allows entries slightly outside the zone.

### Step 3: Dual Entry Triggers (AND Logic)
Both of the following must confirm before a trade is opened:

**Trigger A — Candlestick Reversal Pattern:**
*   Bullish: Bullish Engulfing, Bullish Pin Bar, or Hammer.
*   Bearish: Bearish Engulfing, Bearish Pin Bar, or Shooting Star.
*   The pattern must form inside or touching the 20-50 EMA pullback zone.

**Trigger B — Session Breakout Confirmation:**
*   The completed H1 candle's close must break the current London or New York session high (for BUY) or low (for SELL).
*   Session ranges are tracked live and reset at the start of each London session.

### Step 4: Trade Execution
*   **Stop Loss**: The wider of `1.5 × ATR(14)` or the distance to the recent swing extreme. Minimum SL of 100 points ($1.00 Gold move).
*   **Take Profit**: `2.0 × SL distance` (1:2 Risk-to-Reward).
*   **Lot Size**: Auto-calculated to risk exactly **1% of account equity** per trade.

### Step 5: Trade Management — Structure-Shift Break-Even
*   SL is **NOT** moved to break-even at a simple 1:1 ratio.
*   Instead, the bot waits for a **market structure shift**:
    *   **BUY**: Price creates a **higher low** (swing low above entry price). SL moves to that higher low.
    *   **SELL**: Price creates a **lower high** (swing high below entry). SL moves to that lower high.
*   This prevents premature stop-outs from normal market noise.

### Step 6: Trailing Stop (Optional, After BE)
*   Once structure shift BE is active, an optional trailing stop can be engaged:
    *   `TrailMode = 1`: Trail behind the **20 EMA** (aggressive, locks more profit).
    *   `TrailMode = 2`: Trail behind the **50 EMA** (wider, allows bigger swings).
    *   `TrailMode = 0`: Trailing disabled (default).

---

## Input Parameters Explained

### === ACCOUNT SETTINGS ===
| Parameter | Default | Description |
|-----------|---------|-------------|
| `CentAccount` | false | Set to true for cent accounts |
| `RiskPercent` | 1.0 | Risk percentage of equity per trade |

### === EMA SETTINGS ===
| Parameter | Default | Description |
|-----------|---------|-------------|
| `EMA_Fast` | 20 | Fast EMA (inner pullback zone) |
| `EMA_Mid` | 50 | Mid EMA (outer pullback zone) |
| `EMA_Slow` | 200 | Trend direction filter |
| `EMA_Timeframe` | H1 | Timeframe for EMA calculations |

### === ATR & STOP LOSS ===
| Parameter | Default | Description |
|-----------|---------|-------------|
| `ATR_Period` | 14 | ATR calculation period |
| `SL_ATR_Mult` | 1.5 | SL = X × ATR distance |
| `RR_Ratio` | 2.0 | TP = X × SL distance (1:2 R:R) |
| `MaxSpreadPoints` | 300 | Block entries when spread exceeds this |

### === ENTRY TRIGGERS ===
| Parameter | Default | Description |
|-----------|---------|-------------|
| `TriggerMode` | Both | `Both` = AND logic, `Candle` = candle only, `Session` = session only |
| `PullbackTolerance` | 50 | Points tolerance outside the EMA zone |

### === SESSION TIMES ===
| Parameter | Default | Description |
|-----------|---------|-------------|
| `BrokerGMTOffset` | 3 | Your broker's GMT offset (Vantage = 3 in summer) |
| `LondonStartGMT` | 8 | London open hour in GMT |
| `LondonEndGMT` | 16 | London close hour in GMT |
| `NewYorkStartGMT` | 13 | New York open hour in GMT |
| `NewYorkEndGMT` | 21 | New York close hour in GMT |
| `TradeOnlyInSession` | true | Only trade during London/NY sessions |

### === TRADE MANAGEMENT ===
| Parameter | Default | Description |
|-----------|---------|-------------|
| `UseStructureBE` | true | Move SL to BE only on market structure shift |
| `SwingLookback` | 5 | Bars to look back for swing high/low detection |
| `TrailMode` | Off | 0=Off, 1=Trail behind EMA20, 2=Trail behind EMA50 |
| `MaxOpenTrades` | 3 | Maximum concurrent open trades |
| `MinBarsBetweenTrades` | 3 | Minimum H1 bars between new entries |

### === NEWS FILTER ===
| Parameter | Default | Description |
|-----------|---------|-------------|
| `UseNewsFilter` | true | Enable MQL5 calendar news filter |
| `MinsBeforeNews` | 30 | Minutes before high-impact USD news to block entries |
| `MinsAfterNews` | 20 | Minutes after news to resume trading |

---

## Session Times Reference (for Vantage Markets GMT+3)

| Session | GMT Time | Broker (GMT+3) | India (IST) |
|---------|----------|----------------|-------------|
| London Open | 08:00 | 11:00 | 13:30 |
| London Close | 16:00 | 19:00 | 21:30 |
| New York Open | 13:00 | 16:00 | 18:30 |
| New York Close | 21:00 | 00:00 | 02:30 |
| **Best Window (Overlap)** | **13:00 — 16:00** | **16:00 — 19:00** | **18:30 — 21:30** |

---

## Dashboard
The bot displays a live dashboard on the chart showing:
*   Current trend direction (Bullish/Bearish/Neutral)
*   Pullback zone status (In Zone / Outside)
*   Trigger status (Candle: YES/NO | Session: YES/NO)
*   EMA values (Fast, Mid, Slow)
*   ATR value
*   Session status (Active/Inactive) and session High/Low
*   Open trades count and floating P/L
*   Risk per trade and R:R ratio

---

## Expected Performance Characteristics
*   **Win Rate**: ~35% to 45% (lower than grid bots, but wins are 2x larger than losses).
*   **Profit Factor**: 1.3 to 1.8 (target).
*   **Average Trades per Week**: 3 to 8 (depends on Gold volatility).
*   **Maximum Drawdown**: Controlled to under 10% of equity (with 1% risk per trade and max 3 concurrent trades, worst case is ~6% DD).
*   **Style**: Swing trader / Session breakout hybrid.

---

## Key Differences from Grid Bots

| Feature | Bucksbell (Grid) | Alpha Bot (EMA) |
|---------|------------------|-----------------|
| **Strategy** | Average down into trends | Trade with the trend |
| **Stop Loss** | None (floating DD) | Hard SL on every trade |
| **Risk per Trade** | Unlimited (grid accumulates) | Fixed 1% of equity |
| **Win Rate** | 85%+ | 35-45% |
| **Avg Win vs Avg Loss** | Small wins, rare large losses | Large wins (2x), small losses |
| **Drawdown Risk** | Can blow account | Controlled under 10% |
| **Best For** | Ranging/choppy markets | Trending markets |

---

## Files
*   **EA Source**: [Alpha_Bot_v1.mq5](file:///d:/Trading/Bucksbell%20Bot/v2/Bucksbell_bot/Alpha_Bot_v1.mq5)
*   **Default Settings**: [Alpha_Bot_v1_Default.set](file:///d:/Trading/Bucksbell%20Bot/v2/Bucksbell_bot/Alpha_Bot_v1_Default.set)
