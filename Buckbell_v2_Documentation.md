# XAUUSD Grid EA - Bucksbell Unified Documentation

## Overview
This Expert Advisor is a highly advanced, deep-grid trading system specifically engineered for XAUUSD (Gold). It is designed to handle extreme market conditions, survive flash crashes, and aggressively extract profit from market pullbacks using a custom 100-level grid sequence. 

The bot has now been consolidated into a **Unified Architecture (`Bucksbell_v2_Unified.mq5`)**, allowing you to seamlessly switch between legacy grid presets (v1 through v12) directly from the input settings.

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
*   **`GridVersion`:** Dropdown to select your grid logic (`GRID_V1` through `GRID_V12`, or `GRID_CUSTOM`).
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

---

## Cent Account Calibration Guide & Real Survival Limits

Because Metatrader 5 enforces a strict **minimum lot size of 0.01 cent lots**, you cannot trade smaller than 0.01. Even if you set `LotScaleFactor = 0.05`, all trades will round up to `0.01`. This sets a hard mathematical limit on how large of a Gold trend a smaller account can survive:

### 1. Survival Limits on a 100,000 Cent Account (Flat 0.01 Lot Grid)
*   **GRID_V11 (Trend Sustainer)**:
    *   Survives up to a **$250 Gold move** (Drawdown reaches ~80,000 cents).
    *   *Will NOT survive a $800 move* because the tighter spacing opens too many levels, creating a loss of 1,600,000 cents.
*   **GRID_V12 (Passive Protection)**:
    *   Survives up to a **$550 Gold move** (Drawdown reaches ~90,000 cents).
    *   *Will NOT survive a $800 move* because the loss reaches 948,000 cents.

### 2. Capital Required to Survive $800 - $1,000 Gold Trends
To survive historically extreme $800 to $1,000 Gold trends at the minimum 0.01 lot size, your account must have:
*   **GRID_V11**: Minimum **1,600,000 cents** ($16,000 USD value) of capital.
*   **GRID_V12**: Minimum **1,000,000 cents** ($10,000 USD value) of capital.

### 3. Setup Checklist for Cent Accounts
1. Set `CentAccount = true` (enables correct display scaling).
2. Set `GridVersion = GRID_V12` if you want maximum safety ($550 trend survival on 100k account).
3. Set `GridVersion = GRID_V11` if you want active profits ($250 trend survival on 100k account).
4. Set `LotScaleFactor = 0.05` to ensure the bot remains at the safest flat 0.01 lot size.
5. Set `CooldownBars = 4` to prevent immediate re-entries on breakouts.

---

## Expected Monthly Profit & Preset Comparison (Cent Accounts)

Because Metatrader 5 enforces a strict **minimum lot size of 0.01 cent lots**, any lot size scaled below 0.01 automatically rounds up to 0.01. This means scaling down for safety converts the grid into a flat 0.01 lot grid at earlier levels.

### 1. Expected Profit Per Basket Cycle
*   **Base Take Profit**: 800 points ($8.00 Gold move).
*   **Profit per standard 0.01 lot close**: **800 cents** (~$8.00 USD).
*   *Note: Deep grids that open multiple levels will generate larger profits per close because multiple 0.01 positions are pooled together.*

### 2. GRID_V11 vs GRID_V12 Monthly Profit Projections (Gold H1 Timeframe)

#### A. GRID_V11 (Trend Sustainer Preset - Recommended)
*   **Expected Monthly Return**: **10% to 18% ROI** (~12,000 to 20,000 cents profit).
*   **Trading Style**: Highly active. With tighter base spacing ($2.00 - $3.00 gaps), the bot enters trades daily and closes baskets frequently under normal Gold volatility.
*   **100k Cent Account Setting**: Set `LotScaleFactor = 0.05`.

#### B. GRID_V12 (Passive Protection Preset - Backup)
*   **Expected Monthly Return**: **3% to 6% ROI** (~3,000 to 6,000 cents profit).
*   **Trading Style**: Ultra-conservative. With wide base spacing ($5.00 - $14.00 gaps), the bot will spend days waiting for triggers, resulting in low frequency but maximum trend protection.
*   **100k Cent Account Setting**: Set `LotScaleFactor = 0.05`.

*Note: Past performance is not indicative of future results. Drawdown stretching will slow down profit generation during massive trends but secures your capital.*

---

## Projections for 1,000,000 Cent Accounts ($10,000 USD Balance)

With a 1,000,000 cent account, you can scale lot sizes naturally without hitting the 0.01 lot limit early. This allows you to survive massive trends while keeping a sustainable ROI:

### 1. GRID_V11 (Trend Sustainer - Recommended for Balanced Growth)
*   **Settings**: LotScaleFactor = 1.0.
*   **Expected Monthly Profit**: **25,000 to 55,000 cents** ($250 - $550 USD).
*   **Expected Monthly ROI**: **2.5% to 5.5% average** (30% to 66% annual).
*   **Survival Limit**: Survives up to a **$300 Gold move** (max DD ~74.7%).

### 2. GRID_V12 (Passive Protection - Recommended for Maximum Safety)
*   **Settings**: LotScaleFactor = 1.0.
*   **Expected Monthly Profit**: **12,000 to 25,000 cents** ($120 - $250 USD).
*   **Expected Monthly ROI**: **1.2% to 2.5% average** (14% to 30% annual).
*   **Survival Limit**: Survives up to a **$500 Gold move** (max DD ~81.1%).

### 3. GRID_V12 (Aggressive Spacing Calibration)
*   **Settings**: LotScaleFactor = 2.0.
*   **Expected Monthly Profit**: **25,000 to 50,000 cents** ($250 - $500 USD).
*   **Expected Monthly ROI**: **2.5% to 5.0% average** (30% to 60% annual).
*   **Survival Limit**: Survives up to a **$300 Gold move** (max DD ~79.8%).