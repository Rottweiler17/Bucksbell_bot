//+------------------------------------------------------------------+
//|                                              Alpha_Bot_v1.mq5    |
//|              Institutional-Grade EMA Trend Pullback EA            |
//|              Dual-Trigger Entry + Structure-Shift Management      |
//+------------------------------------------------------------------+
#property copyright "Alpha Bot"
#property link      ""
#property version   "1.10"
#property strict

//+------------------------------------------------------------------+
//| Enumerations                                                      |
//+------------------------------------------------------------------+
enum ENUM_TRAIL_MODE
{
   TRAIL_OFF    = 0,   // Trailing Off
   TRAIL_EMA20  = 1,   // Trail behind EMA 20
   TRAIL_EMA50  = 2    // Trail behind EMA 50
};

enum ENUM_TRIGGER_MODE
{
   TRIGGER_BOTH    = 0,   // Both Triggers (Candle then Session)
   TRIGGER_CANDLE  = 1,   // Candlestick Reversal Only
   TRIGGER_SESSION = 2    // Session Breakout Only
};

//+------------------------------------------------------------------+
//| Input Parameters                                                  |
//+------------------------------------------------------------------+
input group "=== ACCOUNT SETTINGS ==="
input bool   CentAccount        = false;   // Cent account mode
input double RiskPercent         = 1.0;     // Risk % of equity per trade

input group "=== EMA SETTINGS ==="
input int    EMA_Fast            = 20;      // Fast EMA (pullback zone inner)
input int    EMA_Mid             = 50;      // Mid EMA (pullback zone outer)
input int    EMA_Slow            = 200;     // Trend filter EMA
input ENUM_TIMEFRAMES EMA_Timeframe = PERIOD_H1;  // EMA calculation timeframe

input group "=== ATR & STOP LOSS ==="
input int    ATR_Period          = 14;      // ATR period
input double SL_ATR_Mult         = 1.5;     // SL = X x ATR
input double RR_Ratio            = 2.0;     // TP = X x SL distance (Risk:Reward)
input int    MaxSpreadPoints     = 500;     // Max spread to allow entry (points)

input group "=== ENTRY TRIGGERS ==="
input ENUM_TRIGGER_MODE TriggerMode = TRIGGER_CANDLE;  // Entry trigger mode
input double PullbackToleranceATR = 0.3;    // Pullback zone tolerance (x ATR)
input int    PendingSignalBars   = 5;       // Bars to wait for confirmation after pattern

input group "=== SESSION TIMES (Auto-Converted from GMT) ==="
input int    BrokerGMTOffset     = 3;       // Broker GMT offset
input int    LondonStartGMT      = 8;       // London open hour (GMT)
input int    LondonEndGMT        = 16;      // London close hour (GMT)
input int    NewYorkStartGMT     = 13;      // New York open hour (GMT)
input int    NewYorkEndGMT       = 21;      // New York close hour (GMT)
input bool   TradeOnlyInSession  = true;    // Only trade during London/NY sessions

input group "=== TRADE MANAGEMENT ==="
input bool   UseStructureBE      = true;    // Move SL to BE only on structure shift
input int    SwingLookback       = 5;       // Bars to look back for swing detection
input ENUM_TRAIL_MODE TrailMode  = TRAIL_OFF;  // Trailing stop mode
input int    MaxOpenTrades       = 3;       // Maximum concurrent trades
input int    MinBarsBetweenTrades = 2;      // Minimum bars between new entries

input group "=== NEWS FILTER ==="
input bool   UseNewsFilter       = false;   // Enable auto news filter (disable for backtesting)
input int    MinsBeforeNews      = 30;      // Minutes before news to block
input int    MinsAfterNews       = 20;      // Minutes after news to allow

input group "=== NOTIFICATIONS ==="
input bool   NotifyOnTrade       = false;   // Send push notification on trade
input bool   NotifyOnBE          = false;   // Notify when SL moved to break-even

input group "=== DEBUG ==="
input bool   DebugLog            = true;    // Print debug messages in Experts tab

input group "=== IDENTIFICATION ==="
input int    MagicNumber         = 202402;  // EA magic number
input string BotName             = "Alpha_Bot_v1";  // Bot display name

//+------------------------------------------------------------------+
//| Global Variables                                                  |
//+------------------------------------------------------------------+
// Indicator handles
int g_HandleEMA_Fast  = INVALID_HANDLE;
int g_HandleEMA_Mid   = INVALID_HANDLE;
int g_HandleEMA_Slow  = INVALID_HANDLE;
int g_HandleATR       = INVALID_HANDLE;

// Point normalization
double g_TickSize;
double g_TickValue;

// Session tracking
double g_SessionHigh    = 0;
double g_SessionLow     = DBL_MAX;
bool   g_SessionActive  = false;
int    g_LastSessionDay  = -1;

// Pending signal system (candle pattern detected, waiting for session confirmation)
int    g_PendingDirection  = 0;       // 0=none, 1=buy, -1=sell
int    g_PendingBarIndex   = 0;       // Bar index when pattern was detected
double g_PendingATR        = 0;       // ATR at time of pattern

// Trade state
int    g_LastTradeBar    = -999;
bool   g_StructureBE_Done[];
ulong  g_ManagedTickets[];

// Dashboard
string g_DashState      = "IDLE";
string g_TrendDir       = "---";
string g_PullbackStatus = "---";
string g_TriggerStatus  = "---";
int    g_TotalSignals    = 0;
int    g_TotalTrades     = 0;

//+------------------------------------------------------------------+
//| Expert initialization function                                    |
//+------------------------------------------------------------------+
// Runtime-safe copies of inputs (safeguarded against zero values)
int    g_MaxOpenTrades;
int    g_SwingLookback;
int    g_MinBarsBetween;

int OnInit()
{
   g_TickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   g_TickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);

   // Safeguard critical inputs against zero/invalid values
   g_MaxOpenTrades  = (MaxOpenTrades  < 1) ? 3 : MaxOpenTrades;
   g_SwingLookback  = (SwingLookback  < 2) ? 5 : SwingLookback;
   g_MinBarsBetween = (MinBarsBetweenTrades < 1) ? 2 : MinBarsBetweenTrades;

   // Create indicator handles
   g_HandleEMA_Fast = iMA(_Symbol, EMA_Timeframe, EMA_Fast, 0, MODE_EMA, PRICE_CLOSE);
   g_HandleEMA_Mid  = iMA(_Symbol, EMA_Timeframe, EMA_Mid,  0, MODE_EMA, PRICE_CLOSE);
   g_HandleEMA_Slow = iMA(_Symbol, EMA_Timeframe, EMA_Slow, 0, MODE_EMA, PRICE_CLOSE);
   g_HandleATR      = iATR(_Symbol, EMA_Timeframe, ATR_Period);

   if(g_HandleEMA_Fast == INVALID_HANDLE || g_HandleEMA_Mid == INVALID_HANDLE ||
      g_HandleEMA_Slow == INVALID_HANDLE || g_HandleATR == INVALID_HANDLE)
   {
      Print("[", BotName, "] FATAL: Failed to create indicator handles!");
      return INIT_FAILED;
   }

   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   Print("[", BotName, "] === INITIALIZED ===");
   Print("[", BotName, "] Symbol: ", _Symbol, " | Digits: ", digits,
         " | TickSize: ", g_TickSize, " | TickValue: ", g_TickValue);
   Print("[", BotName, "] EMA: ", EMA_Fast, "/", EMA_Mid, "/", EMA_Slow,
         " | TF: ", EnumToString(EMA_Timeframe));
   Print("[", BotName, "] ATR: ", ATR_Period, " | SL Mult: ", SL_ATR_Mult,
         " | R:R: ", RR_Ratio, " | Risk: ", RiskPercent, "%");
   Print("[", BotName, "] Trigger: ", EnumToString(TriggerMode),
         " | Pending window: ", PendingSignalBars, " bars");
   Print("[", BotName, "] MaxTrades: ", g_MaxOpenTrades,
         " | SwingLook: ", g_SwingLookback,
         " | MinBars: ", g_MinBarsBetween);

   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                  |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_HandleEMA_Fast != INVALID_HANDLE) IndicatorRelease(g_HandleEMA_Fast);
   if(g_HandleEMA_Mid  != INVALID_HANDLE) IndicatorRelease(g_HandleEMA_Mid);
   if(g_HandleEMA_Slow != INVALID_HANDLE) IndicatorRelease(g_HandleEMA_Slow);
   if(g_HandleATR      != INVALID_HANDLE) IndicatorRelease(g_HandleATR);

   Print("[", BotName, "] === SHUTDOWN === Signals: ", g_TotalSignals,
         " | Trades: ", g_TotalTrades);
   Comment("");
}

//+------------------------------------------------------------------+
//| Expert tick function                                              |
//+------------------------------------------------------------------+
void OnTick()
{
   // --- Fetch indicator buffers (3 bars: [0]=current, [1]=last closed, [2]=prev) ---
   double emaFast[], emaMid[], emaSlow[], atr[];
   ArraySetAsSeries(emaFast, true);
   ArraySetAsSeries(emaMid,  true);
   ArraySetAsSeries(emaSlow, true);
   ArraySetAsSeries(atr,     true);
   if(CopyBuffer(g_HandleEMA_Fast, 0, 0, 3, emaFast) < 3) return;
   if(CopyBuffer(g_HandleEMA_Mid,  0, 0, 3, emaMid)  < 3) return;
   if(CopyBuffer(g_HandleEMA_Slow, 0, 0, 3, emaSlow) < 3) return;
   if(CopyBuffer(g_HandleATR,      0, 0, 3, atr)     < 3) return;

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double currentATR = atr[1];  // Completed bar ATR

   // --- Trend Direction ---
   double close1 = iClose(_Symbol, EMA_Timeframe, 1);
   int trendDir = 0;
   if(close1 > emaSlow[1]) trendDir =  1;  // Bullish
   if(close1 < emaSlow[1]) trendDir = -1;  // Bearish
   g_TrendDir = (trendDir == 1) ? "BULLISH" : (trendDir == -1) ? "BEARISH" : "NEUTRAL";

   // --- Track Session Range ---
   TrackSessionRange();

   // --- Manage Open Trades ---
   ManageOpenTrades(emaFast[1], emaMid[1]);

   // --- New Bar Detection ---
   static datetime lastBarTime = 0;
   datetime currentBarTime = iTime(_Symbol, EMA_Timeframe, 0);
   bool isNewBar = (currentBarTime != lastBarTime);
   if(isNewBar) lastBarTime = currentBarTime;

   // --- Pre-flight Checks ---
   g_DashState = "SCANNING";
   g_PullbackStatus = "---";
   g_TriggerStatus  = "---";

   bool canTrade = true;

   if(CountOpenTrades() >= g_MaxOpenTrades)
   {
      g_DashState = "MAX TRADES";
      canTrade = false;
   }

   int currentBars = Bars(_Symbol, EMA_Timeframe);
   if(canTrade && (currentBars - g_LastTradeBar) < g_MinBarsBetween)
   {
      g_DashState = "COOLDOWN";
      canTrade = false;
   }

   if(canTrade && TradeOnlyInSession && !IsInTradingSession())
   {
      g_DashState = "OUT OF SESSION";
      canTrade = false;
   }

   double spread = ask - bid;
   double maxSpread = MaxSpreadPoints * g_TickSize;
   if(canTrade && spread > maxSpread)
   {
      g_DashState = "SPREAD WIDE";
      canTrade = false;
   }

   if(canTrade && UseNewsFilter && IsNewsTime())
   {
      g_DashState = "NEWS";
      canTrade = false;
   }

   if(trendDir == 0)
   {
      g_DashState = "NO TREND";
      canTrade = false;
   }

   // === PENDING SIGNAL CHECK (runs every tick if there's a pending signal) ===
   if(canTrade && g_PendingDirection != 0)
   {
      // Check if pending signal expired
      int barsSincePending = currentBars - g_PendingBarIndex;
      if(barsSincePending > PendingSignalBars)
      {
         if(DebugLog)
            Print("[", BotName, "] Pending signal EXPIRED after ", barsSincePending, " bars");
         g_PendingDirection = 0;
      }
      // Check for session breakout confirmation
      else if(isNewBar && CheckSessionBreakout(g_PendingDirection))
      {
         if(DebugLog)
            Print("[", BotName, "] SESSION BREAKOUT CONFIRMED pending ",
                  (g_PendingDirection == 1) ? "BUY" : "SELL",
                  " after ", barsSincePending, " bars");
         g_TotalSignals++;
         ExecuteTrade(g_PendingDirection, g_PendingATR);
         g_PendingDirection = 0;  // Reset pending
         UpdateDashboard(bid, emaFast[1], emaMid[1], emaSlow[1], currentATR);
         return;
      }
      else
      {
         g_DashState = StringFormat("PENDING %s (%d/%d bars)",
                       (g_PendingDirection == 1) ? "BUY" : "SELL",
                       currentBars - g_PendingBarIndex, PendingSignalBars);
      }
   }

   // === SIGNAL SCANNING (only on new bars) ===
   if(!canTrade || !isNewBar)
   {
      UpdateDashboard(bid, emaFast[1], emaMid[1], emaSlow[1], currentATR);
      return;
   }

   // --- Check Pullback Zone ---
   bool inPullback = IsInPullbackZone(emaFast[1], emaMid[1], currentATR);
   g_PullbackStatus = inPullback ? "IN ZONE" : "OUTSIDE";

   if(!inPullback)
   {
      g_DashState = "WAIT PULLBACK";
      UpdateDashboard(bid, emaFast[1], emaMid[1], emaSlow[1], currentATR);
      return;
   }

   // --- Check Candlestick Pattern ---
   bool candleTrigger = DetectCandlePattern(trendDir);

   // --- Handle trigger modes ---
   bool entrySignal = false;

   if(TriggerMode == TRIGGER_CANDLE)
   {
      // Candlestick-only mode: enter immediately on pattern
      entrySignal = candleTrigger;
   }
   else if(TriggerMode == TRIGGER_SESSION)
   {
      // Session-only mode: enter on session breakout in pullback zone
      bool sessionTrigger = CheckSessionBreakout(trendDir);
      entrySignal = sessionTrigger;
   }
   else if(TriggerMode == TRIGGER_BOTH)
   {
      // BOTH mode: candlestick pattern sets up a pending signal,
      // then session breakout confirms within PendingSignalBars
      if(candleTrigger && g_PendingDirection == 0)
      {
         // Also check if session breakout already happened on same bar
         bool sessionTrigger = CheckSessionBreakout(trendDir);
         if(sessionTrigger)
         {
            // Both confirmed on same bar — take entry now
            entrySignal = true;
            if(DebugLog)
               Print("[", BotName, "] BOTH triggers on same bar!");
         }
         else
         {
            // Set pending signal — wait for session breakout
            g_PendingDirection = trendDir;
            g_PendingBarIndex  = currentBars;
            g_PendingATR       = currentATR;
            g_DashState = "SIGNAL PENDING";

            if(DebugLog)
               Print("[", BotName, "] Candle pattern detected at EMA zone. PENDING ",
                     (trendDir == 1) ? "BUY" : "SELL",
                     " — waiting for session breakout (", PendingSignalBars, " bar window)");

            g_TriggerStatus = "Candle: YES | Session: PENDING";
            UpdateDashboard(bid, emaFast[1], emaMid[1], emaSlow[1], currentATR);
            return;
         }
      }
   }

   g_TriggerStatus = StringFormat("Candle:%s", candleTrigger ? "YES" : "NO");

   if(!entrySignal)
   {
      g_DashState = "TRIGGERS PENDING";
      UpdateDashboard(bid, emaFast[1], emaMid[1], emaSlow[1], currentATR);
      return;
   }

   // --- Execute Trade ---
   g_DashState = "ENTRY SIGNAL!";
   g_TotalSignals++;
   ExecuteTrade(trendDir, currentATR);

   UpdateDashboard(bid, emaFast[1], emaMid[1], emaSlow[1], currentATR);
}

//+------------------------------------------------------------------+
//| Check if price is in the EMA 20-50 pullback zone                 |
//| Uses candle wicks touching the zone, not just close               |
//+------------------------------------------------------------------+
bool IsInPullbackZone(double emaFast, double emaMid, double currentATR)
{
   double tolerance = PullbackToleranceATR * currentATR;
   double zoneUpper = MathMax(emaFast, emaMid) + tolerance;
   double zoneLower = MathMin(emaFast, emaMid) - tolerance;

   // Last completed candle
   double high1  = iHigh(_Symbol, EMA_Timeframe, 1);
   double low1   = iLow(_Symbol, EMA_Timeframe, 1);
   double close1 = iClose(_Symbol, EMA_Timeframe, 1);

   // Candle touches the zone (wick or body intersects the zone range)
   bool candleTouchesZone = (low1 <= zoneUpper && high1 >= zoneLower);

   // Or close is inside the zone
   bool closeInZone = (close1 >= zoneLower && close1 <= zoneUpper);

   return candleTouchesZone || closeInZone;
}

//+------------------------------------------------------------------+
//| Detect candlestick reversal patterns on bar[1]                   |
//+------------------------------------------------------------------+
bool DetectCandlePattern(int trendDir)
{
   double open1  = iOpen(_Symbol, EMA_Timeframe, 1);
   double close1 = iClose(_Symbol, EMA_Timeframe, 1);
   double high1  = iHigh(_Symbol, EMA_Timeframe, 1);
   double low1   = iLow(_Symbol, EMA_Timeframe, 1);

   double open2  = iOpen(_Symbol, EMA_Timeframe, 2);
   double close2 = iClose(_Symbol, EMA_Timeframe, 2);

   double bodySize1 = MathAbs(close1 - open1);
   double bodySize2 = MathAbs(close2 - open2);
   double range1    = high1 - low1;

   if(range1 < g_TickSize) return false;  // Doji/zero range, skip

   double upperWick = high1 - MathMax(open1, close1);
   double lowerWick = MathMin(open1, close1) - low1;

   // === BULLISH PATTERNS ===
   if(trendDir == 1)
   {
      // Bullish Engulfing
      bool engulfing = (close1 > open1) && (close2 < open2) &&
                       (close1 >= open2)  && (open1 <= close2) &&
                       (bodySize1 > bodySize2 * 0.8);  // Relaxed: 80% engulf is enough

      // Bullish Pin Bar / Hammer: long lower wick
      bool pinBar = (lowerWick > 1.5 * bodySize1) &&
                    (lowerWick > 0.5 * range1) &&
                    (close1 >= open1);  // Neutral or bullish close

      // Morning Star (simplified): bar2 bearish, bar1 bullish and closes above bar2 midpoint
      double mid2 = (open2 + close2) / 2.0;
      bool morningStar = (close2 < open2) && (close1 > open1) && (close1 > mid2);

      if(engulfing || pinBar || morningStar)
      {
         if(DebugLog)
            Print("[", BotName, "] BULLISH CANDLE: ",
                  engulfing ? "Engulfing " : "",
                  pinBar ? "PinBar " : "",
                  morningStar ? "MorningStar " : "",
                  " | O:", open1, " H:", high1, " L:", low1, " C:", close1);
         return true;
      }
   }

   // === BEARISH PATTERNS ===
   if(trendDir == -1)
   {
      // Bearish Engulfing
      bool engulfing = (close1 < open1) && (close2 > open2) &&
                       (close1 <= open2)  && (open1 >= close2) &&
                       (bodySize1 > bodySize2 * 0.8);

      // Bearish Pin Bar / Shooting Star: long upper wick
      bool pinBar = (upperWick > 1.5 * bodySize1) &&
                    (upperWick > 0.5 * range1) &&
                    (close1 <= open1);

      // Evening Star (simplified)
      double mid2 = (open2 + close2) / 2.0;
      bool eveningStar = (close2 > open2) && (close1 < open1) && (close1 < mid2);

      if(engulfing || pinBar || eveningStar)
      {
         if(DebugLog)
            Print("[", BotName, "] BEARISH CANDLE: ",
                  engulfing ? "Engulfing " : "",
                  pinBar ? "PinBar " : "",
                  eveningStar ? "EveningStar " : "",
                  " | O:", open1, " H:", high1, " L:", low1, " C:", close1);
         return true;
      }
   }

   return false;
}

//+------------------------------------------------------------------+
//| Track session high/low ranges                                    |
//+------------------------------------------------------------------+
void TrackSessionRange()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);

   int brokerHour = dt.hour;
   int gmtHour    = brokerHour - BrokerGMTOffset;
   if(gmtHour < 0) gmtHour += 24;
   if(gmtHour >= 24) gmtHour -= 24;

   bool inLondon  = IsHourInRange(gmtHour, LondonStartGMT, LondonEndGMT);
   bool inNewYork = IsHourInRange(gmtHour, NewYorkStartGMT, NewYorkEndGMT);
   bool inSession = inLondon || inNewYork;

   // Reset at the start of London session each day
   if(inLondon && dt.day_of_year != g_LastSessionDay)
   {
      g_SessionHigh = 0;
      g_SessionLow  = DBL_MAX;
      g_LastSessionDay = dt.day_of_year;
      if(DebugLog)
         Print("[", BotName, "] Session range RESET for day ", dt.day_of_year);
   }

   if(inSession)
   {
      g_SessionActive = true;
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

      if(ask > g_SessionHigh) g_SessionHigh = ask;
      if(bid < g_SessionLow)  g_SessionLow  = bid;
   }
   else
   {
      g_SessionActive = false;
   }
}

//+------------------------------------------------------------------+
//| Check if hour is within range                                    |
//+------------------------------------------------------------------+
bool IsHourInRange(int hour, int start, int end)
{
   if(start < end)
      return (hour >= start && hour < end);
   else
      return (hour >= start || hour < end);
}

//+------------------------------------------------------------------+
//| Check session breakout in trend direction                        |
//+------------------------------------------------------------------+
bool CheckSessionBreakout(int trendDir)
{
   if(g_SessionHigh == 0 || g_SessionLow >= DBL_MAX) return false;

   // Check if the last closed candle broke the session range
   double close1 = iClose(_Symbol, EMA_Timeframe, 1);
   double high1  = iHigh(_Symbol, EMA_Timeframe, 1);
   double low1   = iLow(_Symbol, EMA_Timeframe, 1);

   if(trendDir == 1)
   {
      // For BUY: high or close broke above session high
      bool broke = (high1 > g_SessionHigh) || (close1 > g_SessionHigh);
      if(broke && DebugLog)
         Print("[", BotName, "] Session breakout UP: High=", high1,
               " > SessionHigh=", g_SessionHigh);
      return broke;
   }

   if(trendDir == -1)
   {
      // For SELL: low or close broke below session low
      bool broke = (low1 < g_SessionLow) || (close1 < g_SessionLow);
      if(broke && DebugLog)
         Print("[", BotName, "] Session breakout DOWN: Low=", low1,
               " < SessionLow=", g_SessionLow);
      return broke;
   }

   return false;
}

//+------------------------------------------------------------------+
//| Check if in trading session                                      |
//+------------------------------------------------------------------+
bool IsInTradingSession()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);

   int gmtHour = dt.hour - BrokerGMTOffset;
   if(gmtHour < 0) gmtHour += 24;
   if(gmtHour >= 24) gmtHour -= 24;

   return IsHourInRange(gmtHour, LondonStartGMT, LondonEndGMT) ||
          IsHourInRange(gmtHour, NewYorkStartGMT, NewYorkEndGMT);
}

//+------------------------------------------------------------------+
//| Check news filter                                                |
//+------------------------------------------------------------------+
bool IsNewsTime()
{
   datetime now = TimeCurrent();
   MqlCalendarValue values[];

   datetime from = now - MinsBeforeNews * 60;
   datetime to   = now + MinsAfterNews * 60;

   if(CalendarValueHistory(values, from, to))
   {
      for(int i = 0; i < ArraySize(values); i++)
      {
         MqlCalendarEvent event;
         if(CalendarEventById(values[i].event_id, event))
         {
            if(event.importance == CALENDAR_IMPORTANCE_HIGH)
            {
               MqlCalendarCountry country;
               if(CalendarCountryById(event.country_id, country))
               {
                  if(StringFind(country.currency, "USD") >= 0)
                     return true;
               }
            }
         }
      }
   }
   return false;
}

//+------------------------------------------------------------------+
//| Calculate lot size based on risk percent                         |
//+------------------------------------------------------------------+
double CalculateLotSize(double slPriceDistance)
{
   if(slPriceDistance <= 0) return SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(CentAccount) equity /= 100.0;

   double riskAmount = equity * (RiskPercent / 100.0);

   // How much does 1 lot lose per $1 move in price?
   // For Gold: 1 lot = 100 oz. A $1 move = $100 per lot.
   // tickValue / tickSize gives the dollar value per minimum price movement per lot.
   double valuePerPointPerLot = g_TickValue / g_TickSize;

   // Total loss per lot at SL distance
   double lossPerLot = slPriceDistance * valuePerPointPerLot;

   if(lossPerLot <= 0) return SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

   double lots = riskAmount / lossPerLot;

   // Normalize
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);

   lots = MathFloor(lots / lotStep) * lotStep;
   lots = MathMax(lots, minLot);
   lots = MathMin(lots, maxLot);

   if(DebugLog)
      Print("[", BotName, "] LOT CALC: Equity=", equity, " Risk$=", riskAmount,
            " SL_Dist=", slPriceDistance, " LossPerLot=", lossPerLot, " => Lots=", lots);

   return NormalizeDouble(lots, 2);
}

//+------------------------------------------------------------------+
//| Find swing extreme for SL placement                              |
//+------------------------------------------------------------------+
double FindSwingExtreme(int trendDir, int lookback)
{
   if(trendDir == 1)
   {
      double swingLow = iLow(_Symbol, EMA_Timeframe, 1);
      for(int i = 2; i <= lookback + 1; i++)
      {
         double low = iLow(_Symbol, EMA_Timeframe, i);
         if(low < swingLow) swingLow = low;
      }
      return swingLow;
   }
   else
   {
      double swingHigh = iHigh(_Symbol, EMA_Timeframe, 1);
      for(int i = 2; i <= lookback + 1; i++)
      {
         double high = iHigh(_Symbol, EMA_Timeframe, i);
         if(high > swingHigh) swingHigh = high;
      }
      return swingHigh;
   }
}

//+------------------------------------------------------------------+
//| Execute a trade                                                  |
//+------------------------------------------------------------------+
void ExecuteTrade(int trendDir, double currentATR)
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

   // --- Calculate Stop Loss (price distance) ---
   double atrSL = currentATR * SL_ATR_Mult;
   double swingExtreme = FindSwingExtreme(trendDir, g_SwingLookback);

   double entryPrice, sl, tp;
   double slPriceDistance;

   if(trendDir == 1) // BUY
   {
      entryPrice = ask;
      double swingDist = entryPrice - swingExtreme;
      slPriceDistance = MathMax(atrSL, swingDist);
      slPriceDistance = MathMax(slPriceDistance, currentATR * 0.5);  // Minimum 0.5 ATR

      sl = NormalizeDouble(entryPrice - slPriceDistance, digits);
      tp = NormalizeDouble(entryPrice + slPriceDistance * RR_Ratio, digits);
   }
   else // SELL
   {
      entryPrice = bid;
      double swingDist = swingExtreme - entryPrice;
      slPriceDistance = MathMax(atrSL, swingDist);
      slPriceDistance = MathMax(slPriceDistance, currentATR * 0.5);

      sl = NormalizeDouble(entryPrice + slPriceDistance, digits);
      tp = NormalizeDouble(entryPrice - slPriceDistance * RR_Ratio, digits);
   }

   // --- Lot Size ---
   double lots = CalculateLotSize(slPriceDistance);

   Print("[", BotName, "] === EXECUTING ", (trendDir == 1) ? "BUY" : "SELL", " ===");
   Print("[", BotName, "] Entry: ", entryPrice, " | SL: ", sl, " | TP: ", tp,
         " | SL Dist: $", slPriceDistance, " | Lots: ", lots, " | ATR: ", currentATR);

   // --- Send Order ---
   MqlTradeRequest request = {};
   MqlTradeResult  result  = {};

   request.action    = TRADE_ACTION_DEAL;
   request.symbol    = _Symbol;
   request.volume    = lots;
   request.type      = (trendDir == 1) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   request.price     = (trendDir == 1) ? ask : bid;
   request.sl        = sl;
   request.tp        = tp;
   request.deviation = 50;
   request.magic     = MagicNumber;
   request.comment   = StringFormat("%s_%s", BotName, (trendDir == 1) ? "BUY" : "SELL");
   request.type_filling = ORDER_FILLING_IOC;

   if(!OrderSend(request, result))
   {
      int err = GetLastError();
      Print("[", BotName, "] ORDER FAILED (IOC): Error ", err, " - ", ErrorDescription(err));

      // Retry with FOK
      request.type_filling = ORDER_FILLING_FOK;
      if(!OrderSend(request, result))
      {
         err = GetLastError();
         Print("[", BotName, "] ORDER FAILED (FOK): Error ", err, " - ", ErrorDescription(err));

         // Retry with RETURN
         request.type_filling = ORDER_FILLING_RETURN;
         if(!OrderSend(request, result))
         {
            err = GetLastError();
            Print("[", BotName, "] ORDER FAILED (ALL): Error ", err);
            return;
         }
      }
   }

   if(result.retcode == TRADE_RETCODE_DONE || result.retcode == TRADE_RETCODE_PLACED)
   {
      g_LastTradeBar = Bars(_Symbol, EMA_Timeframe);
      g_TotalTrades++;
      Print("[", BotName, "] TRADE #", g_TotalTrades, " OPENED: ",
            (trendDir == 1) ? "BUY" : "SELL",
            " | Lots: ", lots, " | Entry: ", entryPrice,
            " | SL: ", sl, " | TP: ", tp);

      if(NotifyOnTrade)
         SendNotification(StringFormat("[%s] %s: %.2f lots @ %.2f | SL: %.2f | TP: %.2f",
                          BotName, (trendDir == 1) ? "BUY" : "SELL",
                          lots, entryPrice, sl, tp));
   }
   else
   {
      Print("[", BotName, "] ORDER RETCODE: ", result.retcode);
   }
}

//+------------------------------------------------------------------+
//| Simple error description                                         |
//+------------------------------------------------------------------+
string ErrorDescription(int errorCode)
{
   switch(errorCode)
   {
      case 10004: return "Requote";
      case 10006: return "Request rejected";
      case 10007: return "Request canceled by trader";
      case 10010: return "Only part filled";
      case 10011: return "Trade error";
      case 10013: return "Request rejected - invalid request";
      case 10014: return "Invalid volume";
      case 10015: return "Invalid price";
      case 10016: return "Invalid stops";
      case 10017: return "Trade disabled";
      case 10018: return "Market closed";
      case 10019: return "Not enough money";
      case 10020: return "Price changed";
      case 10021: return "No quotes";
      case 10024: return "Too many requests";
      case 10026: return "Autotrading disabled";
      case 10030: return "Invalid fill type";
      default: return "Unknown error " + IntegerToString(errorCode);
   }
}

//+------------------------------------------------------------------+
//| Manage open trades                                               |
//+------------------------------------------------------------------+
void ManageOpenTrades(double emaFast, double emaMid)
{
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;

      double entryPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double currentSL  = PositionGetDouble(POSITION_SL);
      double currentTP  = PositionGetDouble(POSITION_TP);
      long   posType    = PositionGetInteger(POSITION_TYPE);
      double currentPrice = (posType == POSITION_TYPE_BUY) ?
                            SymbolInfoDouble(_Symbol, SYMBOL_BID) :
                            SymbolInfoDouble(_Symbol, SYMBOL_ASK);

      // --- Structure-Shift Break-Even ---
      if(UseStructureBE && !IsTicketBE(ticket))
      {
         bool structureShift = false;

         if(posType == POSITION_TYPE_BUY)
         {
            double hl = FindHigherLow(entryPrice);
            structureShift = (hl > entryPrice);
         }
         else
         {
            double lh = FindLowerHigh(entryPrice);
            structureShift = (lh > 0 && lh < entryPrice);
         }

         if(structureShift)
         {
            double newSL;
            double buffer = g_TickSize * 50;  // Small buffer

            if(posType == POSITION_TYPE_BUY)
            {
               double higherLow = FindHigherLow(entryPrice);
               newSL = MathMax(higherLow - buffer, entryPrice + buffer);
            }
            else
            {
               double lowerHigh = FindLowerHigh(entryPrice);
               newSL = MathMin(lowerHigh + buffer, entryPrice - buffer);
            }

            bool shouldMove = false;
            if(posType == POSITION_TYPE_BUY && newSL > currentSL)
               shouldMove = true;
            if(posType == POSITION_TYPE_SELL && (newSL < currentSL || currentSL == 0))
               shouldMove = true;

            if(shouldMove)
            {
               MqlTradeRequest req = {};
               MqlTradeResult  res = {};
               req.action   = TRADE_ACTION_SLTP;
               req.position = ticket;
               req.symbol   = _Symbol;
               req.sl       = NormalizeDouble(newSL, digits);
               req.tp       = currentTP;

               if(OrderSend(req, res) && res.retcode == TRADE_RETCODE_DONE)
               {
                  MarkTicketBE(ticket);
                  Print("[", BotName, "] STRUCTURE BE: #", ticket, " SL -> ", newSL);
                  if(NotifyOnBE)
                     SendNotification(StringFormat("[%s] SL moved to BE | #%d | SL: %.2f",
                                      BotName, ticket, newSL));
               }
            }
         }
      }

      // --- Trailing Stop (after BE) ---
      if(TrailMode != TRAIL_OFF && IsTicketBE(ticket))
      {
         double trailEMA = (TrailMode == TRAIL_EMA20) ? emaFast : emaMid;
         double trailBuffer = g_TickSize * 100;
         double newTrailSL;

         if(posType == POSITION_TYPE_BUY)
         {
            newTrailSL = trailEMA - trailBuffer;
            if(newTrailSL > currentSL && newTrailSL < currentPrice)
            {
               MqlTradeRequest req = {};
               MqlTradeResult  res = {};
               req.action   = TRADE_ACTION_SLTP;
               req.position = ticket;
               req.symbol   = _Symbol;
               req.sl       = NormalizeDouble(newTrailSL, digits);
               req.tp       = currentTP;
               if(!OrderSend(req, res))
                  Print("[", BotName, "] Trail update failed: ", GetLastError());
            }
         }
         else
         {
            newTrailSL = trailEMA + trailBuffer;
            if(newTrailSL < currentSL && newTrailSL > currentPrice)
            {
               MqlTradeRequest req = {};
               MqlTradeResult  res = {};
               req.action   = TRADE_ACTION_SLTP;
               req.position = ticket;
               req.symbol   = _Symbol;
               req.sl       = NormalizeDouble(newTrailSL, digits);
               req.tp       = currentTP;
               if(!OrderSend(req, res))
                  Print("[", BotName, "] Trail update failed: ", GetLastError());
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Find higher low above reference price                            |
//+------------------------------------------------------------------+
double FindHigherLow(double refPrice)
{
   for(int i = 2; i <= g_SwingLookback + 2; i++)
   {
      double low_prev = iLow(_Symbol, EMA_Timeframe, i + 1);
      double low_curr = iLow(_Symbol, EMA_Timeframe, i);
      double low_next = iLow(_Symbol, EMA_Timeframe, i - 1);

      if(low_curr < low_prev && low_curr < low_next)
      {
         if(low_curr > refPrice)
            return low_curr;
      }
   }
   return 0;
}

//+------------------------------------------------------------------+
//| Find lower high below reference price                            |
//+------------------------------------------------------------------+
double FindLowerHigh(double refPrice)
{
   for(int i = 2; i <= g_SwingLookback + 2; i++)
   {
      double high_prev = iHigh(_Symbol, EMA_Timeframe, i + 1);
      double high_curr = iHigh(_Symbol, EMA_Timeframe, i);
      double high_next = iHigh(_Symbol, EMA_Timeframe, i - 1);

      if(high_curr > high_prev && high_curr > high_next)
      {
         if(high_curr < refPrice)
            return high_curr;
      }
   }
   return 0;
}

//+------------------------------------------------------------------+
//| Ticket BE tracking                                               |
//+------------------------------------------------------------------+
bool IsTicketBE(ulong ticket)
{
   for(int i = 0; i < ArraySize(g_ManagedTickets); i++)
      if(g_ManagedTickets[i] == ticket) return g_StructureBE_Done[i];
   return false;
}

void MarkTicketBE(ulong ticket)
{
   for(int i = 0; i < ArraySize(g_ManagedTickets); i++)
   {
      if(g_ManagedTickets[i] == ticket) { g_StructureBE_Done[i] = true; return; }
   }
   int size = ArraySize(g_ManagedTickets);
   ArrayResize(g_ManagedTickets, size + 1);
   ArrayResize(g_StructureBE_Done, size + 1);
   g_ManagedTickets[size]   = ticket;
   g_StructureBE_Done[size] = true;
}

//+------------------------------------------------------------------+
//| Count open trades                                                |
//+------------------------------------------------------------------+
int CountOpenTrades()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) == MagicNumber &&
         PositionGetString(POSITION_SYMBOL) == _Symbol)
         count++;
   }
   return count;
}

//+------------------------------------------------------------------+
//| Update dashboard                                                 |
//+------------------------------------------------------------------+
void UpdateDashboard(double price, double emaF, double emaM, double emaS, double atrVal)
{
   int openTrades = CountOpenTrades();

   double floatingPL = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) == MagicNumber &&
         PositionGetString(POSITION_SYMBOL) == _Symbol)
         floatingPL += PositionGetDouble(POSITION_PROFIT);
   }

   string sessionStr = g_SessionActive ? "ACTIVE" : "CLOSED";
   string pendingStr = (g_PendingDirection != 0) ?
      StringFormat("PENDING %s", g_PendingDirection == 1 ? "BUY" : "SELL") : "NONE";

   string dash = StringFormat(
      "=== %s v1.10 ===\n"
      "Status:     %s\n"
      "Trend:      %s (EMA %d)\n"
      "Pullback:   %s\n"
      "Triggers:   %s\n"
      "Pending:    %s\n"
      "---\n"
      "EMA %d:     %.2f\n"
      "EMA %d:     %.2f\n"
      "EMA %d:     %.2f\n"
      "ATR(%d):    %.2f ($%.2f)\n"
      "---\n"
      "Session:    %s\n"
      "Sess High:  %.2f\n"
      "Sess Low:   %.2f\n"
      "---\n"
      "Open:       %d / %d\n"
      "Float P/L:  %.2f\n"
      "Risk:       %.1f%% | R:R 1:%.1f\n"
      "Signals:    %d | Trades: %d\n",
      BotName,
      g_DashState,
      g_TrendDir, EMA_Slow,
      g_PullbackStatus,
      g_TriggerStatus,
      pendingStr,
      EMA_Fast, emaF,
      EMA_Mid,  emaM,
      EMA_Slow, emaS,
      ATR_Period, atrVal, atrVal,
      sessionStr,
      g_SessionHigh,
      (g_SessionLow < DBL_MAX) ? g_SessionLow : 0.0,
      openTrades, g_MaxOpenTrades,
      floatingPL,
      RiskPercent, RR_Ratio,
      g_TotalSignals, g_TotalTrades
   );

   Comment(dash);
}
//+------------------------------------------------------------------+
