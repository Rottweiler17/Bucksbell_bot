# XAUUSD Grid EA - Bucksbell Unified Documentation

## Overview
This Expert Advisor is a highly advanced, deep-grid trading system specifically engineered for XAUUSD (Gold). It is designed to handle extreme market conditions, survive flash crashes, and aggressively extract profit from market pullbacks using a custom 100-level grid sequence. 

The bot has now been consolidated into a **Unified Architecture (`Bucksbell_v2_Unified.mq5`)**, allowing you to seamlessly switch between legacy grid presets (v1 through v11) directly from the input settings.

## Core Features
1. **Unified Preset Selector:** Choose between predefined `GridDistances` and `GridLots` sequences (v1 to v7) or a custom user-defined sequence without changing files.
2. **Extreme Crash Protection:** An emergency circuit breaker that monitors for sudden, violent flash crashes (e.g., dropping $50 in 30 minutes) and completely halts the grid before the account is destroyed.
3. **Live "Capital Vanish" Projection:** The dashboard continuously simulates your current grid settings and floating loss to project the exact live XAUUSD price at which your account balance would hit zero.
4. **100-Level Hardcoded Grid:** Bypasses MT5 UI limits to use a precise 100-level sequence for both lot sizes and distances.
5. **Dynamic Take Profit Compression:** As the grid gets deeper, the Take Profit target shrinks closer to the average break-even price, allowing for quick escapes on small pullbacks.
6. **ATR Rubber-Band Stretching:** During high volatility (news spikes), the bot dynamically multiplies the distance between grid levels up to 10x to preserve margin and secure better bottom entries.
7. **Drawdown Survival Throttle:** Automatically stretches grid distances heavily if the account equity drawdown crosses critical thresholds (e.g., 3x stretch at 2.5% DD, 6x stretch at 5.0% DD).
8. **Live MQL5 News Filter:** Automatically fetches high-impact USD news directly from the broker's calendar and pauses trading around the event.
9. **Daily CSV Logging & Mobile Alerts:** Tracks all-time peak drawdowns/margins, exports daily CSVs, and sends push notifications for basket closures, news blackouts, and crash halts.

---

## Input Parameters Explained

### === ACCOUNT TYPE ===
*   **`CentAccount` (true/false):** Adjusts internal calculations for cent accounts.
*   **`LotScaleFactor` (1.0):** Master multiplier for all lot sizes. 

### === GRID PRESET SELECTOR ===
*   **`GridVersion`:** Dropdown to select your grid logic (`GRID_V1` through `GRID_V11`, or `GRID_CUSTOM`).
*   **`GridLots` & `GridDistances`:** Only used if `GridVersion` is set to `GRID_CUSTOM`. Enter comma-separated lists for custom sequences.

### === TAKE PROFIT & TRAILING ===
*   **`TP_Points` (800):** The starting profit target. (1 point = $0.01 Gold move).
*   **`TP_StepPoints` (50):** How many points the TP target shrinks for *every new trade*.
*   **`TP_MinPoints` (400):** The Guaranteed Profit Floor. TP will never compress below this.
*   **`UseTrailingStop` (false):** Enables dynamic profit locking on large basket reversals.

### === SURVIVAL THROTTLE (Anti Slow-Bleed) ===
*   **DD_Level1_Pct (2.5) & DD_Level1_Mult (3.0):** If floating drawdown hits 2.5%, the distance to the next grid level is multiplied by 3.
*   **DD_Level2_Pct (5.0) & DD_Level2_Mult (6.0):** If drawdown hits 5.0%, the distance is multiplied by 6.
*   **DD_Level3_Pct (12.5) & DD_Level3_Mult (10.0):** If drawdown hits 12.5%, the distance is multiplied by 10 (extreme stretch for trend survival).
*   **`DD_Pause_Pct` (50.0):** If drawdown hits 50%, the bot pauses entirely.

### === EXTREME CRASH PROTECTION (Anti Flash-Crash) ===
*   **`UseCrashProtection` (true):** Enables the emergency circuit breaker.
*   **`CrashTimeframe` (PERIOD_M15):** The timeframe to measure crash velocity. M15 is recommended.
*   **`CrashVelocityBars` (2):** How many bars to measure across (e.g., 2 bars on M15 = 30 minutes).
*   **`CrashVelocityPoints` (5000):** The size of the move required to trigger a halt. **Note: 1 point = $0.01.** So `5000` = a $50.00 drop in Gold.
*   **`CrashHaltMinutes` (60):** How long to freeze the bot after a crash is detected to let the market settle.

### === FILTERS ===
*   **`MaxSpreadPoints` (500):** Maximum allowed spread (500 = $5.00 spread) before entries are blocked.
*   **`UseATR_Distance` (true):** Enables volatility stretching.
*   **`ATR_Stretch_Max` (10.0):** The absolute maximum multiplier the ATR stretch is allowed to apply.

### === AUTO NEWS FILTER (MQL5 CALENDAR) ===
*   **`UseNewsFilter` (true):** Enables the automatic broker-side news calendar.
*   **`FilterHighImpact` (true):** Blocks trading around High-Impact news.
*   **`MinsBeforeNews` (30) / `MinsAfterNews` (20):** The blackout window. 

---

## Technical Notes
- **Point Normalization:** The bot internally normalizes `g_Point` to `$0.01` regardless of whether your broker uses 2 or 3 decimals for Gold. When you input `100` points, it will always mean a `$1.00` move.
- **Est. Survival Limit:** The dashboard readout simulates your actual balance, lot sizes, and drawdown stretches to output the exact XAUUSD price at which your account would blow up.
- **Daily CSV Logging:** Found in `MetaTrader 5 / Common / Files`. Ensure you occasionally clean out old CSVs if you change the headers.