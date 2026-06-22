# XAUUSD Grid EA v1.6 - Documentation

## Overview
This Expert Advisor is a highly advanced, deep-grid trading system specifically engineered for XAUUSD (Gold). It is designed to handle extreme market conditions, survive flash crashes, and aggressively extract profit from market pullbacks using a custom 100-level manual grid sequence.

## Core Features
1. **100-Level Hardcoded Grid:** Bypasses MT5 UI limits to use a precise, user-defined 100-level sequence for both lot sizes and distances.
2. **Dynamic Take Profit Compression:** As the grid gets deeper, the Take Profit target shrinks closer to the average break-even price, allowing for quick escapes on small pullbacks.
3. **Guaranteed Profit Floor:** A hard limit ensures the compressed Take Profit never drops below a user-defined minimum, guaranteeing profit even on 60+ position baskets.
4. **ATR Rubber-Band Stretching:** During high volatility (news spikes/crashes), the bot dynamically multiplies the distance between grid levels up to 2.5x to preserve margin and secure better bottom entries.
5. **Drawdown Survival Throttle:** Automatically stretches grid distances if the account equity drawdown crosses critical thresholds (e.g., 10%, 20%).
6. **Live MQL5 News Filter:** Automatically fetches high-impact USD news directly from the broker's calendar and pauses trading 30 minutes before and after the event.
7. **Real-Time Manual Sync:** Allows you to manually close or interfere with trades on your mobile phone. The bot instantly detects the missing trades, recalculates the average price, updates the Take Profit lines, and adjusts the next lot size automatically.
8. **Basket Trailing Stop:** Once a massive basket reverses into deep profit, it drops a trailing stop loss to lock in gains and ride the trend.
9. **Dual-Dashboard & Daily CSV Logging:** Tracks and displays "Today's" and "All-Time" peak drawdowns, margins, and excursions. Exports a 16-column summary to a CSV file every night at midnight.
10. **Mobile Push Notifications:** Sends instant alerts to your phone for basket closures, news blackouts, drawdown stretches, and daily summaries.

---

## Input Parameters Explained

### === ACCOUNT TYPE ===
*   **`UseCentAccount` (true/false):** If `true`, the bot adjusts internal calculations for cent accounts (e.g., $10,000 balance is actually $100).
*   **`LotMultiplier` (1.0):** Master multiplier for all lot sizes in the grid table. If set to `0.5`, a 0.10 lot in the table becomes 0.05.

### === CORE SETTINGS ===
*   **`MaxLevelsPerBasket` (100):** The absolute maximum number of trades the bot is allowed to open in a single direction.
*   **`MaxLotSize` (50.0):** A safety cap. Even if the sequence demands 60 lots, the bot will cap the entry at 50 lots to prevent broker rejection errors.

### === ENTRY SETTINGS ===
*   **`EntryMode` (Immediate / Pullback / Reversal):**
    *   `Immediate`: Enters as soon as the trend (EMA) allows.
    *   `Pullback`: Waits for price to retrace toward the EMA before entering.
    *   `Reversal`: Waits for an RSI overbought/oversold signal against the trend.
*   **`PullbackPoints` (200):** If `EntryMode` is Pullback, the bot will not open Level 1 if the price is more than 200 points away from the 50 EMA.

### === TAKE PROFIT ===
*   **`TP_Points` (800):** The starting profit target for a 1-trade basket.
*   **`TP_StepPoints` (50):** How many points the Take Profit target shrinks for *every new trade* added to the basket. (e.g., Trade 2 = 750, Trade 3 = 700).
*   **`TP_MinPoints` (400):** The Guaranteed Profit Floor. No matter how many trades open, the Take Profit will never compress to less than 400 points from the average break-even price.

### === TAKE PROFIT & TRAILING ===
*   **`UseTrailingStop` (false):** Enables dynamic profit locking.
*   **`TrailingStartPts` (400):** The basket must reach this much total profit before the trailing stop activates.
*   **`TrailingStepPts` (150):** Once active, a Stop Loss is placed this far behind the current price and trails it downwards/upwards.

### === SURVIVAL THROTTLE ===
*   **`DD_Level1_Pct` (10.0) & `DD_Level1_Mult` (1.5):** If floating drawdown hits 10%, the distance to the next grid level is multiplied by 1.5.
*   **`DD_Level2_Pct` (20.0) & `DD_Level2_Mult` (2.0):** If drawdown hits 20%, the distance is multiplied by 2.0.
*   **`DD_Pause_Pct` (50.0):** If drawdown hits 50%, the bot pauses entirely and will not open any new grid trades until the market recovers.

### === FILTERS ===
*   **`EMA_Period` (50):** Determines the master trend direction. (Price below EMA = Sell Only. Price above EMA = Buy Only).
*   **`MaxEMADistance` (100000):** Safety limit. If price is insanely far from the EMA, block new entries.
*   **`UseATR_Distance` (true):** Enables Rubber-Band Stretching during flash crashes.
*   **`ATR_Stretch_Trigger` (1.2):** If current volatility is 20% higher than average volatility, stretch the grid.
*   **`ATR_Stretch_Max` (2.5):** The absolute maximum multiplier the ATR stretch is allowed to apply.

### === AUTO NEWS FILTER (MQL5 CALENDAR) ===
*   **`UseNewsFilter` (true):** Enables the automatic broker-side news calendar.
*   **`FilterHighImpact` (true):** Blocks trading around High-Impact news.
*   **`FilterMedImpact` (false):** Blocks trading around Medium-Impact news.
*   **`NewsCurrency` (USD):** Only filter news related to this specific currency.
*   **`MinsBeforeNews` (30) / `MinsAfterNews` (30):** The blackout window. The bot will refuse to open Level 1 during this 60-minute zone.

### === MOBILE NOTIFICATIONS ===
*   **`NotifyOnBasketClose` (true):** Sends a push alert when a basket closes.
*   **`NotifyOnDDStretch` (true):** Alerts you if the Survival Throttle engages.
*   **`NotifyOnDDPct` (15.0):** Alerts you if drawdown crosses this specific percentage.
*   **`NotifyDailySummary` (true):** Sends a text at 00:00 with the day's peak drawdown, max lots, and total profit.
*   **`NotifyOnNewsBlock` (true):** Alerts you when the bot enters a news blackout window.

---

## The Internal Grid Sequence (Hardcoded)
To bypass MT5's 255-character UI limit, the grid logic is hardcoded directly into the `.mq5` source file.

**Grid Lots (Levels 1 to 100):**
`0.01, 0.02, 0.03, ... , 0.99`

**Grid Distances:**
Repeats the sequence: `100, 200, 300, 400, 500, 600, 700` infinitely.

## Daily CSV Logging
The EA automatically creates a file named `Bucksbell_v[AccountNumber]_DailyStats.csv` in your `MetaTrader 5 / Common / Files` folder.
It logs:
* Date
* Balance & Equity
* Daily Profit (PnL)
* Daily vs All-Time Max Floating Drawdown ($)
* Daily vs All-Time Worst Drawdown (%)
* Daily vs All-Time Max Lots Used
* Daily vs All-Time Max Grid Level Reached
* Daily vs All-Time Max Margin Used (%)
* Daily vs All-Time Max Excursion (Points survived against the trend)