//+------------------------------------------------------------------+
//|                        XAUUSD_GridEA.mq5                         |
//|            Production-Grade Controlled Grid Trading EA            |
//|            For XAUUSD H1 — Single Basket Architecture             |
//|            Version 1.6 — Manual Grid Table (CSV Input)           |
//+------------------------------------------------------------------+
//
//  CHANGELOG v1.6 — Manual Grid Table
//  ====================================
//  REPLACED: Automatic block lot model + repeating distance pattern
//  WITH:     Two CSV string inputs — one for lots, one for distances.
//            Both cover all 100 grid levels explicitly.
//
//  HOW TO ENTER YOUR GRID TABLE:
//  --------------------------------
//  GridLots     = "0.01,0.01,0.01,0.02,0.02,..."  (100 values)
//  GridDistances= "100,100,200,300,400,..."        (99 values)
//                  ↑ distances[i] = gap from level i to level i+1
//                  Level 1 has no distance (it's the entry)
//                  So you need 99 values for 100 levels.
//
//  If you provide FEWER than 100 values:
//    - Missing lot values → last provided value is repeated
//    - Missing distance values → last provided value is repeated
//  This means you can enter just 10 values and the rest auto-fill.
//
//  VALIDATION on startup:
//    EA prints the full parsed table to the Journal on OnInit.
//    Check Journal to confirm your values loaded correctly.
//
//  RETAINED FROM v1.5:
//  - Controlled basket loss exit (MaxBasketLossPct)
//  - Trend re-entry guard after loss
//  - Consecutive candle trend detector (TrendPauseCandles)
//  - Per-basket level cap (MaxLevelsPerBasket)
//  - Progressive TP widening (TP_StepPoints)
//  - Basket cooldown (CooldownBars)
//  - Equity throttle + ATR brake + spread filter
//  - Dynamic TP pushed to every position broker-side
//  - Full filter-status dashboard
//  - Cent/USD account scaling (LotScaleFactor)
//
//+------------------------------------------------------------------+
#property copyright   "Institutional Grid System"
#property version     "1.06"
#property strict

#include <Trade/Trade.mqh>

//+------------------------------------------------------------------+
//| Constants                                                        |
//+------------------------------------------------------------------+
#define MAX_GRID_LEVELS 100

//+------------------------------------------------------------------+
//| Enumerations                                                     |
//+------------------------------------------------------------------+
enum ENUM_ENTRY_MODE
{
   ENTRY_IMMEDIATE = 0,  // Immediate Entry
   ENTRY_PULLBACK  = 1   // Pullback Entry
};

enum ENUM_GRID_VERSION
{
   GRID_V1 = 1,      // Bucksbell v1 Preset
   GRID_V2 = 2,      // Bucksbell v2 Preset
   GRID_V3 = 3,      // Bucksbell v3 Preset
   GRID_V4 = 4,      // Bucksbell v4 Preset
   GRID_V5 = 5,      // Bucksbell v5 Preset
   GRID_V6 = 6,      // Bucksbell v6 Preset
   GRID_V7 = 7,      // Bucksbell v7 Preset (Master Template)
   GRID_V8 = 8,      // Bucksbell v8 Preset
   GRID_V9 = 9,      // Bucksbell v9 Preset
   GRID_V10 = 10,    // Bucksbell v10 Preset
   GRID_V11 = 11,    // Bucksbell v11 Trend Sustainer Preset
   GRID_V12 = 12,    // Bucksbell v12 Passive protection Preset
   GRID_V13 = 13,    // Bucksbell v13 All-Star Preset
   GRID_CUSTOM = 0   // Custom (Use CSV inputs below)
};

//+------------------------------------------------------------------+
//| Input Parameters                                                 |
//+------------------------------------------------------------------+
input group "=== ACCOUNT TYPE ==="
input bool   CentAccount        = false;  // true = cent account
input double LotScaleFactor     = 1.0;   // Lot multiplier (0.01 for USD→cent simulation)

input group "=== MANUAL GRID TABLE ==="
// ─── LOT SIZES ─────────────────────────────────────────────────────
// Enter the lot size for each grid level, comma-separated.
// 100 values = levels 1 through 100.
// Fewer values: last value repeats for remaining levels.
// Example friend bot: "0.01,0.01,0.01,0.02,0.02,0.02,0.03,..."
input group "=== GRID PRESET SELECTOR ==="
input ENUM_GRID_VERSION GridVersion = GRID_V7; // Choose Grid Preset Version
input string CustomBotName = "Bucksbell_Custom"; // Custom Bot Name (if Preset is Custom)

input group "=== MANUAL GRID TABLE (Only if Preset is Custom) ==="
// Enter the lot size for each grid level, comma-separated (used only if Custom selected)
input string GridLots =
   "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
   "0.11,0.12,0.13,0.13,0.15,0.17,0.17,0.19,0.20,0.21,"
   "0.23,0.24,0.26,0.27,0.28,0.29,0.30,0.31,0.32,0.33,"
   "0.34,0.35,0.36,0.37,0.38,0.39,0.40,0.41,0.42,0.43,"
   "0.44,0.45,0.46,0.47,0.48,0.49,0.50,0.51,0.52,0.53,"
   "0.54,0.55,0.56,0.57,0.58,0.59,0.60,0.61,0.62,0.63,"
   "0.64,0.65,0.66,0.67,0.68,0.69,0.70,0.71,0.72,0.73,"
   "0.74,0.75,0.76,0.77,0.78,0.79,0.80,0.81,0.82,0.83,"
   "0.84,0.85,0.86,0.87,0.88,0.89,0.90,0.91,0.92,0.93,"
   "0.94,0.95,0.96,0.97,0.98,0.99";

// ─── GRID DISTANCES ────────────────────────────────────────────────
// Distance in points from level N to level N+1.
// 99 values cover gaps: L1→L2, L2→L3, ... L99→L100.
// Fewer values: last value repeats.
// Example: "100,100,200,300,400,500,100,100,200,300,..."
// Distance in points from level N to level N+1 (used only if Custom selected)
input string GridDistances =
   "100,100,110,120,150,130,140,110,110,145,"
   "160,110,180,150,100,200,100,200,100,200,"
   "100,200,100,200,100,200,100,200,100,200,"
   "100,200,100,200,100,200,100,200,100,200,"
   "100,200,100,200,100,200,100,200,100,200,"
   "100,200,100,200,150,200,250,150,250,200,"
   "150,200,250,150,200,250,150,200,250,150,"
   "250,200,150,200,250,150,200,250,150,200,"
   "150,250,200,250,150,200,250,150,200,250,"
   "200,150,250,150,200,250,150,200,150,250,"
   "200,250,150,200,250,150,200,250,150,200,"
   "250,150,200,250";

input group "=== MOBILE NOTIFICATIONS ==="
input bool   NotifyOnBasketClose = false;  // Send push notification when basket closes
input bool   NotifyOnDDStretch   = false;  // Send push notification when survival throttle engages
input double NotifyOnDDPct       = 15.0;  // Send alert if drawdown crosses this %
input bool   NotifyDailySummary  = false;  // Send a daily stats summary at midnight
input bool   NotifyOnNewsBlock   = false;  // Send push notification when news blackout starts

input group "=== CORE SETTINGS ==="
input int    MaxLevels          = 100;   // Absolute max levels
input int    MaxLevelsPerBasket = 100;   // Max levels per basket session (increased for deep grids)
input int    MagicNumber        = 202401;


input group "=== TREND ENGINE ==="
input int    EMA_Period         = 50;

input group "=== ENTRY SETTINGS ==="
input ENUM_ENTRY_MODE EntryMode = ENTRY_IMMEDIATE;
input int    PullbackPoints     = 200;
input int    CooldownBars       = 0;     // H1 bars to wait after basket close

input group "=== TAKE PROFIT & TRAILING ==="
input int    TP_Points          = 800;   // Base basket TP in points
input int    TP_StepPoints      = 50;    // TP reduction per added level (compresses TP)
input int    TP_MinPoints       = 400;   // Minimum TP distance (guarantees profit on deep grids)
input bool   UseTrailingStop    = false;  // Enable Basket Trailing Stop
input int    TrailingStartPts   = 400;   // Start trailing when profit reaches X points
input int    TrailingStepPts    = 150;   // Trail behind price by X points

input group "=== RISK MANAGEMENT ==="
input double EquityStopPercent  = 0.0;  // Hard equity stop (% balance)
input double MaxBasketLossPct   = 100;  // Early basket exit if loss > X% balance

input group "=== SURVIVAL THROTTLE ==="
input double DD_Level1_Pct      = 2.5;  // DD% to trigger Level 1 stretch
input double DD_Level1_Mult     = 3;   // Multiplier for Level 1 stretch (e.g., 1.5x distance)
input double DD_Level2_Pct      = 5.0;  // DD% to trigger Level 2 stretch
input double DD_Level2_Mult     = 6;   // Multiplier for Level 2 stretch (e.g., 2.0x distance)
input double DD_Level3_Pct      = 12.5; // DD% to trigger Level 3 stretch
input double DD_Level3_Mult     = 10;   // Multiplier for Level 3 stretch (e.g., 10x distance)
input double DD_Pause_Pct       = 50.0;  // DD% to pause new grid entries
input double MaxLotSize         = 100.0;  // Absolute max lot size safety limit

input group "=== TREND FILTER ==="
input int    TrendPauseCandles  = 0;     // Consecutive adverse H1 candles = pause grid
input int    TrendReentryGuard  = 0;     // Clean bars required before same-dir re-entry

input group "=== FILTERS ==="
input int    MaxSpreadPoints    = 500;
input int    ATR_Period         = 14;
input double ATR_Multiplier     = 2.0;
input bool   UseATR_Distance    = true;  // Stretch grid dynamically during high volatility
input double ATR_Stretch_Trigger = 1.5;  // Volatility ratio to trigger stretch (1.2 = 20% spike)
input double ATR_Stretch_Max    = 10;   // Maximum stretch multiplier (e.g., 2.5x distance)
input int    MaxEMADistance     = 100000;

input group "=== AUTO NEWS FILTER (MQL5 CALENDAR) ==="
input bool   UseNewsFilter      = true;  // Enable Auto News Filter
input bool   FilterHighImpact   = true;  // Block on High Impact
input bool   FilterMedImpact    = false; // Block on Medium Impact
input string NewsCurrency       = "USD"; // Currency to track (e.g. USD)
input int    MinsBeforeNews     = 30;    // Pause X mins before news
input int    MinsAfterNews      = 20;    // Pause X mins after news
input bool   BlockGridOnNews    = true;  // Block grid expansion during news (Level 2+)

input group "=== EXTREME CRASH PROTECTION ==="
input bool            UseCrashProtection      = true;       // Enable Extreme Crash Protection
input ENUM_TIMEFRAMES CrashTimeframe          = PERIOD_M15; // Timeframe for crash detection (M5 or M15)
input int             CrashVelocityBars       = 2;          // Velocity: number of bars to check
input int             CrashVelocityPoints     = 5000;        // Velocity: points move limit across bars
input double          CrashSingleBarATR_Mult  = 5.0;        // Velocity: current bar vs ATR multiplier
input int             CrashMinGridLevel       = 3;          // Stress: minimum grid level exposure
input double          CrashMinDrawdownPct     = 2.0;        // Stress: minimum floating drawdown %
input int             CrashHaltMinutes        = 60;         // Cooldown halt duration in minutes

input group "=== SESSION / ENTRY HOURS MATRIX (MODE A) ==="
input bool   UseEntrySessionFilter = true;          // Only open NEW Level 1 baskets in allowed UTC hours
input int    BrokerGMTOffset       = 3;             // Broker server GMT offset (Vantage=+3/+2, Exness=0)
input string AllowedEntryHoursUTC  = "2,3,4,8,9";   // Allowed UTC hours (0-23); e.g. 2,3,4 or 2,3,4,8,9 or 2,3,4,8,9,17,23
input int    EntryCutoffMinutes    = 45;            // Stop NEW L1 entries X mins before window ends (0=off)
input bool   BlockGridOutsideHours = false;         // false = Mode A (keep averaging/closing open baskets 24/7)


//+------------------------------------------------------------------+
//| Parsed Grid Arrays (filled from CSV strings in OnInit)           |
//+------------------------------------------------------------------+
double g_LotTable[MAX_GRID_LEVELS];       // Lot per level [0]=L1 [99]=L100
int    g_DistTable[MAX_GRID_LEVELS];      // Dist[i] = gap from level i+1 to i+2
                                          // Dist[0] = gap L1→L2, Dist[98] = gap L99→L100

//+------------------------------------------------------------------+
//| Global State                                                     |
//+------------------------------------------------------------------+
CTrade trade;
string g_BotName = "";

//=====================================================
// LIFETIME PERFORMANCE TELEMETRY
//=====================================================

double g_MaxFloatingDD_Daily = 0.0;
double g_MaxFloatingDD_AllTime = 0.0;
double g_MaxFloatingProfit_Daily = 0.0;
double g_MaxFloatingProfit_AllTime = 0.0;

double g_MaxLotsOpen_Daily = 0.0;
double g_MaxLotsOpen_AllTime = 0.0;

double g_MaxMarginUsedPct_Daily = 0.0;
double g_MaxMarginUsedPct_AllTime = 0.0;
int    g_MaxGridDepth_Daily = 0;
int    g_MaxGridDepth_AllTime = 0;

double g_WorstFloatingDDPct_Daily = 0.0;
double g_WorstFloatingDDPct_AllTime = 0.0;

double g_MaxBasketExcursion_Daily = 0.0;
double g_MaxBasketExcursion_AllTime = 0.0;

datetime g_LastDailyLogDate = 0;
double g_DayStartBalance = 0.0;

bool g_NotifiedDD_Level1 = false;
bool g_NotifiedDD_Level2 = false;
bool g_NotifiedDD_Level3 = false;
bool g_NotifiedDD_Custom = false;
bool g_NotifiedNewsBlock = false;
datetime g_LastNewsNotifiedTime = 0;

bool     g_BasketActive     = false;
int      g_BasketDirection  = 0;
int      g_GridLevel        = 0;
double   g_LastTradePrice   = 0.0;
double   g_CurrentTP        = 0.0;

datetime g_LastBarTime      = 0;
double   g_ATR_Average      = 0.0;
datetime g_LastBasketCloseBar = 0;

int      g_LastLossDirection  = 0;
datetime g_LastLossBar        = 0;
int      g_BarsSinceAdverse   = 0;

bool     g_TradingHalted      = false;
datetime g_CrashHaltUntil     = 0;

double   g_Point              = 0.0;
int      g_Digits             = 0;
double   g_RealBalance        = 0.0;

string   g_BlockReason        = "";
int      g_ConsecutiveAdverseCandles = 0;
bool     g_AllowedHoursUTC[24];
string   g_ParsedHoursSummary = "ALL";

enum CLOSE_REASON { CLOSE_TP, CLOSE_LOSS_EXIT, CLOSE_EQUITY_STOP };

//+------------------------------------------------------------------+
//| ParseCSVDoubles — parse comma-separated string into double array |
//| If fewer values than 'count', last value repeats.                |
//+------------------------------------------------------------------+
int ParseCSVDoubles(string csv, double &arr[], int count)
{
   StringTrimLeft(csv);
   StringTrimRight(csv);

   // Split by comma
   string parts[];
   int n = StringSplit(csv, ',', parts);

   int filled = 0;
   double lastVal = 0.0;

   for(int i = 0; i < count; i++)
   {
      if(i < n && i < ArraySize(parts))
      {
         string s = parts[i];
         StringTrimLeft(s);
         StringTrimRight(s);
         if(StringLen(s) > 0)
         {
            lastVal = StringToDouble(s);
            filled++;
         }
      }
      arr[i] = lastVal;
   }
   return filled;
}

//+------------------------------------------------------------------+
//| ParseCSVInts — parse comma-separated string into int array      |
//+------------------------------------------------------------------+
int ParseCSVInts(string csv, int &arr[], int count)
{
   StringTrimLeft(csv);
   StringTrimRight(csv);

   string parts[];
   int n = StringSplit(csv, ',', parts);

   int filled  = 0;
   int lastVal = 100;

   for(int i = 0; i < count; i++)
   {
      if(i < n && i < ArraySize(parts))
      {
         string s = parts[i];
         StringTrimLeft(s);
         StringTrimRight(s);
         if(StringLen(s) > 0)
         {
            lastVal = (int)StringToInteger(s);
            filled++;
         }
      }
      arr[i] = lastVal;
   }
   return filled;
}

//+------------------------------------------------------------------+
//| ValidateAndPrintGridTable — prints full parsed table to Journal  |
//| Call in OnInit so user can verify values loaded correctly        |
//+------------------------------------------------------------------+
void ValidateAndPrintGridTable()
{
   Print("=== GRID TABLE VALIDATION (v1.6) ===");
   Print("Level | Lot    | Distance to next | Cumul. distance from L1");

   int cumDist = 0;
   for(int i = 0; i < MAX_GRID_LEVELS; i++)
   {
      int level = i + 1;
      int dist  = (i < MAX_GRID_LEVELS - 1) ? g_DistTable[i] : 0;
      cumDist  += (i > 0) ? g_DistTable[i - 1] : 0;

      if(level <= 20 || level % 10 == 0 || level == MAX_GRID_LEVELS)
      {
         Print(StringFormat("L%-3d  | %.2f   | %4d pts          | %5d pts",
                            level, g_LotTable[i], dist, cumDist));
      }
   }
   Print("=== END GRID TABLE ===");
}

//+------------------------------------------------------------------+
//| GetLotForLevel — returns scaled lot for given level (1-based)   |
//+------------------------------------------------------------------+
double GetLotForLevel(int level)
{
   int idx = level - 1;
   if(idx < 0) idx = 0;
   if(idx >= MAX_GRID_LEVELS) idx = MAX_GRID_LEVELS - 1;

   double lot = g_LotTable[idx] * LotScaleFactor;

   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double lotStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(lot < minLot) lot = minLot;
   if(lot > MaxLotSize) lot = MaxLotSize; // Hard safety cap
   lot = MathRound(lot / lotStep) * lotStep;
   return NormalizeDouble(lot, 2);
}

//+------------------------------------------------------------------+
//| GetDistanceForLevel — returns distance (pts) from level to next  |
//| GetDistanceForLevel(2) = gap between L1 and L2                   |
//| i.e., how far price must move from L(n-1) to trigger L(n)        |
//+------------------------------------------------------------------+
int GetDistanceForLevel(int level)
{
   // DistTable[i] = distance from level (i+1) to level (i+2)
   // So distance to trigger level N = DistTable[N-2]
   int idx = level - 2;
   if(idx < 0) idx = 0;
   if(idx >= MAX_GRID_LEVELS - 1) idx = MAX_GRID_LEVELS - 2;
   return g_DistTable[idx];
}

//+------------------------------------------------------------------+
//| GetDynamicTP — base TP widens with grid depth                    |
//+------------------------------------------------------------------+
int GetDynamicTP(int level)
{
   int tp = TP_Points - (level - 1) * TP_StepPoints;
   if(tp < TP_MinPoints) tp = TP_MinPoints; // Ensures basket always closes in profit
   return tp;
}

//+------------------------------------------------------------------+
//| GetThrottledDistance — DD-adjusted, ATR-adjusted                 |
//+------------------------------------------------------------------+
int GetThrottledDistance(int level, string &throttleStatus)
{
   double dd = GetEquityDrawdownPct();
   throttleStatus = "Normal";
   if(DD_Pause_Pct > 0 && dd >= DD_Pause_Pct) 
   {
      throttleStatus = "PAUSED (>=" + DoubleToString(DD_Pause_Pct, 1) + "% DD)";
      return -1;
   }
   
   int base = GetDistanceForLevel(level);
   
   // 1. Apply Drawdown Stretch (Highest Priority)
   if(DD_Level3_Pct > 0 && dd >= DD_Level3_Pct) 
   {
      throttleStatus = "x" + DoubleToString(DD_Level3_Mult, 1) + " Stretch (>=" + DoubleToString(DD_Level3_Pct, 1) + "% DD)";
      return (int)MathRound(base * DD_Level3_Mult);
   }
   if(DD_Level2_Pct > 0 && dd >= DD_Level2_Pct) 
   {
      throttleStatus = "x" + DoubleToString(DD_Level2_Mult, 1) + " Stretch (>=" + DoubleToString(DD_Level2_Pct, 1) + "% DD)";
      return (int)MathRound(base * DD_Level2_Mult);
   }
   if(DD_Level1_Pct > 0 && dd >= DD_Level1_Pct) 
   {
      throttleStatus = "x" + DoubleToString(DD_Level1_Mult, 1) + " Stretch (>=" + DoubleToString(DD_Level1_Pct, 1) + "% DD)";
      return (int)MathRound(base * DD_Level1_Mult);
   }

   // 2. Apply Volatility Stretch (ATR)
   if(UseATR_Distance)
   {
      double currentATR, avgATR;
      if(GetATR(currentATR, avgATR) && avgATR > 0)
      {
         double volatilityRatio = currentATR / avgATR;
         if(volatilityRatio > ATR_Stretch_Trigger) 
         {
            // Stretch the distance proportionally (capped by ATR_Stretch_Max)
            double stretch = MathMin(volatilityRatio, ATR_Stretch_Max);
            throttleStatus = "ATR Stretch (x" + DoubleToString(stretch, 2) + ")";
            base = (int)MathRound(base * stretch);
         }
      }
   }
   
   return base;
}

//+------------------------------------------------------------------+
//| Account helpers                                                  |
//+------------------------------------------------------------------+
double GetRealBalance()
{
   double b = AccountInfoDouble(ACCOUNT_BALANCE);
   return CentAccount ? b / 100.0 : b;
}

double GetRealEquity()
{
   double e = AccountInfoDouble(ACCOUNT_EQUITY);
   return CentAccount ? e / 100.0 : e;
}

double GetEquityDrawdownPct()
{
   double b = GetRealBalance();
   double e = GetRealEquity();
   if(b <= 0.0) return 0.0;
   return (b - e) / b * 100.0;
}

//+------------------------------------------------------------------+
//| GetEMA                                                           |
//+------------------------------------------------------------------+
double GetEMA()
{
   int h = iMA(_Symbol, PERIOD_H1, EMA_Period, 0, MODE_EMA, PRICE_CLOSE);
   if(h == INVALID_HANDLE) return 0.0;
   double buf[1];
   if(CopyBuffer(h, 0, 0, 1, buf) < 1) { IndicatorRelease(h); return 0.0; }
   IndicatorRelease(h);
   return buf[0];
}

//+------------------------------------------------------------------+
//| GetATR                                                           |
//+------------------------------------------------------------------+
bool GetATR(double &cur, double &avg)
{
   int h = iATR(_Symbol, PERIOD_H1, ATR_Period);
   if(h == INVALID_HANDLE) return false;
   double buf[21];
   if(CopyBuffer(h, 0, 0, 21, buf) < 21) { IndicatorRelease(h); return false; }
   IndicatorRelease(h);
   cur = buf[0];
   double s = 0;
   for(int i = 1; i <= 20; i++) s += buf[i];
   avg = s / 20.0;
   return true;
}

//+------------------------------------------------------------------+
//| UpdateConsecutiveAdverseCandles                                  |
//+------------------------------------------------------------------+
void UpdateConsecutiveAdverseCandles()
{
   if(!g_BasketActive) { g_ConsecutiveAdverseCandles = 0; return; }
   int need = TrendPauseCandles + 2;
   double op[], cl[];
   ArraySetAsSeries(op, true); ArraySetAsSeries(cl, true);
   if(CopyOpen (_Symbol, PERIOD_H1, 1, need, op) < need) return;
   if(CopyClose(_Symbol, PERIOD_H1, 1, need, cl) < need) return;
   int cnt = 0;
   for(int i = 0; i < TrendPauseCandles; i++)
   {
      bool bear = cl[i] < op[i], bull = cl[i] > op[i];
      if(g_BasketDirection ==  1 && bear) cnt++;
      else if(g_BasketDirection == -1 && bull) cnt++;
      else break;
   }
   g_ConsecutiveAdverseCandles = cnt;
}

//+------------------------------------------------------------------+
//| UpdateBarsSinceAdverse                                           |
//+------------------------------------------------------------------+
void UpdateBarsSinceAdverse(int pendDir)
{
   if(g_LastLossDirection == 0 || pendDir != g_LastLossDirection)
   { g_BarsSinceAdverse = TrendReentryGuard; return; }
   int need = TrendReentryGuard + 2;
   double op[], cl[];
   ArraySetAsSeries(op, true); ArraySetAsSeries(cl, true);
   if(CopyOpen (_Symbol, PERIOD_H1, 1, need, op) < need) return;
   if(CopyClose(_Symbol, PERIOD_H1, 1, need, cl) < need) return;
   int clean = 0;
   for(int i = 0; i < TrendReentryGuard; i++)
   {
      if((pendDir ==  1 && cl[i] < op[i]) ||
         (pendDir == -1 && cl[i] > op[i])) break;
      clean++;
   }
   g_BarsSinceAdverse = clean;
}

//+------------------------------------------------------------------+
//| CountPositions                                                   |
//+------------------------------------------------------------------+
int CountPositions()
{
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
      if(PositionGetSymbol(i) == _Symbol &&
         PositionGetInteger(POSITION_MAGIC) == MagicNumber)
         n++;
   return n;
}

//+------------------------------------------------------------------+
//| BasketAveragePrice                                               |
//+------------------------------------------------------------------+
double BasketAveragePrice()
{
   double tl = 0, ws = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetSymbol(i) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      double lot = PositionGetDouble(POSITION_VOLUME);
      tl += lot; ws += PositionGetDouble(POSITION_PRICE_OPEN) * lot;
   }
   return (tl > 0) ? ws / tl : 0.0;
}

//+------------------------------------------------------------------+
//| GetBasketFloatingPnL                                             |
//+------------------------------------------------------------------+
double GetBasketFloatingPnL()
{
   double t = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetSymbol(i) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      t += PositionGetDouble(POSITION_PROFIT);
   }
   return t;
}

//+------------------------------------------------------------------+
//| UpdateAllTPs — push dynamic TP to every position                 |
//+------------------------------------------------------------------+
void UpdateAllTPs()
{
   if(!g_BasketActive) return;
   double avg = BasketAveragePrice();
   if(avg == 0.0) return;
   int    tpPts   = GetDynamicTP(g_GridLevel);
   double offset  = tpPts * g_Point;
   double tpPrice = (g_BasketDirection == 1) ? avg + offset : avg - offset;
   tpPrice        = NormalizeDouble(tpPrice, g_Digits);
   g_CurrentTP    = tpPrice;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetSymbol(i) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      ulong  t  = PositionGetInteger(POSITION_TICKET);
      double ct = PositionGetDouble(POSITION_TP);
      if(MathAbs(ct - tpPrice) < g_Point * 0.5) continue;
      double sl = PositionGetDouble(POSITION_SL);
      if(!trade.PositionModify(t, sl, tpPrice))
         Print("UpdateAllTPs failed ticket=", t, " err=", GetLastError());
   }
   Print("UpdateAllTPs: Avg=", DoubleToString(avg, g_Digits),
         " DynTP=", tpPts, "pts  NewTP=", DoubleToString(tpPrice, g_Digits));
}

//+------------------------------------------------------------------+
//| ManageTrailingStop                                               |
//+------------------------------------------------------------------+
void ManageTrailingStop()
{
   if(!UseTrailingStop || !g_BasketActive) return;
   
   double avg = BasketAveragePrice();
   if(avg == 0.0) return;
   
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   
   double currentProfitPts = 0;
   double newSL = 0;
   
   if(g_BasketDirection == 1) // BUY Basket
   {
      currentProfitPts = (bid - avg) / g_Point;
      if(currentProfitPts >= TrailingStartPts)
      {
         newSL = bid - (TrailingStepPts * g_Point);
      }
   }
   else if(g_BasketDirection == -1) // SELL Basket
   {
      currentProfitPts = (avg - ask) / g_Point;
      if(currentProfitPts >= TrailingStartPts)
      {
         newSL = ask + (TrailingStepPts * g_Point);
      }
   }
   
   if(newSL > 0)
   {
      newSL = NormalizeDouble(newSL, g_Digits);
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         if(PositionGetSymbol(i) != _Symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
         
         ulong t = PositionGetInteger(POSITION_TICKET);
         double currentSL = PositionGetDouble(POSITION_SL);
         double currentTP = PositionGetDouble(POSITION_TP);
         
         // Only move SL if it locks in MORE profit
         bool shouldModify = false;
         if(g_BasketDirection == 1 && (currentSL == 0 || newSL > currentSL)) shouldModify = true;
         if(g_BasketDirection == -1 && (currentSL == 0 || newSL < currentSL)) shouldModify = true;
         
         if(shouldModify)
         {
            if(!trade.PositionModify(t, newSL, currentTP))
            {
               Print("TrailingStop failed ticket=", t, " err=", GetLastError());
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| GetBasketInfo                                                    |
//+------------------------------------------------------------------+
bool GetBasketInfo(int &dir, double &avgP, double &totL,
                   double &lastP, int &lvl)
{
   totL = 0; double ws = 0; lastP = 0; lvl = 0; dir = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetSymbol(i) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      double lot = PositionGetDouble(POSITION_VOLUME);
      double op  = PositionGetDouble(POSITION_PRICE_OPEN);
      int    tp  = (int)PositionGetInteger(POSITION_TYPE);
      if(dir == 0) dir = (tp == POSITION_TYPE_BUY) ? 1 : -1;
      totL += lot; ws += op * lot; lvl++;
      if(lastP == 0.0) { lastP = op; continue; }
      if(dir ==  1 && op < lastP) lastP = op;
      if(dir == -1 && op > lastP) lastP = op;
   }
   if(lvl == 0) return false;
   avgP = ws / totL;
   return true;
}

//+------------------------------------------------------------------+
//| GetFirstOrderPrice                                               |
//+------------------------------------------------------------------+
double GetFirstOrderPrice(int dir)
{
   double firstP = 0.0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      if(PositionGetSymbol(i) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      if(firstP == 0.0) { firstP = op; continue; }
      if(dir == 1 && op > firstP) firstP = op; // For BUY, highest price is first
      if(dir == -1 && op < firstP) firstP = op; // For SELL, lowest price is first
   }
   return firstP;
}

//+------------------------------------------------------------------+
//| GetLastOrderPrice                                                |
//+------------------------------------------------------------------+
double GetLastOrderPrice(int dir)
{
   double w = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetSymbol(i) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      if(w == 0.0) { w = op; continue; }
      if(dir ==  1 && op < w) w = op;
      if(dir == -1 && op > w) w = op;
   }
   return w;
}

//+------------------------------------------------------------------+
//| CheckSpread                                                      |
//+------------------------------------------------------------------+
bool CheckSpread()
{
   double currentSpreadPrice = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double maxAllowedSpreadPrice = MaxSpreadPoints * 0.01;
   return (currentSpreadPrice <= maxAllowedSpreadPrice);
}

//+------------------------------------------------------------------+
//| CheckVolatilityBrake                                             |
//+------------------------------------------------------------------+
bool CheckVolatilityBrake()
{
   double c, a;
   if(!GetATR(c, a)) return true;
   if(a == 0) return true;
   return (c <= a * ATR_Multiplier);
}

//+------------------------------------------------------------------+
//| CheckCooldown                                                    |
//+------------------------------------------------------------------+
bool CheckCooldown()
{
   if(CooldownBars <= 0 || g_LastBasketCloseBar == 0) return true;
   int el = Bars(_Symbol, PERIOD_H1, g_LastBasketCloseBar, iTime(_Symbol, PERIOD_H1, 0));
   return (el >= CooldownBars);
}


//+------------------------------------------------------------------+
//| TriggerCrashAlert — Send Push and print to Journal               |
//+------------------------------------------------------------------+
void TriggerCrashAlert(string reason)
{
   string msg = StringFormat("🚨 [%s] EMERGENCY CIRCUIT BREAKER DETECTED!\nReason: %s\nTrading halted for %d minutes.", 
                             g_BotName, reason, CrashHaltMinutes);
   SendNotification(msg);
   Print(msg);
}

//+------------------------------------------------------------------+
//| IsCrashProtectionActive — Emergency Circuit Breaker Check        |
//+------------------------------------------------------------------+
bool IsCrashProtectionActive(string &reason)
{
   if(!UseCrashProtection) return false;

   datetime now = TimeCurrent();

   // 1. Check if we are currently in a halt cooldown
   if(g_CrashHaltUntil > 0)
   {
      if(now < g_CrashHaltUntil)
      {
         int minsLeft = (int)((g_CrashHaltUntil - now) / 60);
         reason = StringFormat("Crash Halt Cooldown (%dm left)", minsLeft);
         return true;
      }
      else
      {
         g_CrashHaltUntil = 0; // Cooldown expired
      }
   }

   // We only activate if there is an active basket with market exposure
   if(!g_BasketActive || g_GridLevel <= 0) return false;

   // 2. Condition 3: Basket Stress (Exposure Check)
   double dd = GetEquityDrawdownPct();
   bool isStressed = (g_GridLevel >= CrashMinGridLevel) || (dd >= CrashMinDrawdownPct);
   if(!isStressed) return false;

   // 3. Condition 2: Extreme Velocity Move & Condition 1: Direction Conflict
   
   // --- Velocity Check A: Cumulative Move ---
   double opens[];
   ArraySetAsSeries(opens, true);
   int copiedOpens = CopyOpen(_Symbol, CrashTimeframe, 0, CrashVelocityBars, opens);
   if(copiedOpens >= CrashVelocityBars)
   {
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double oldestOpen = opens[CrashVelocityBars - 1];
      
      if(g_BasketDirection == 1) // BUY Basket (conflicts with BEARISH move)
      {
         double dropPoints = (oldestOpen - bid) / g_Point;
         if(dropPoints >= CrashVelocityPoints)
         {
            g_CrashHaltUntil = now + (CrashHaltMinutes * 60);
            reason = StringFormat("Bearish Crash: dropped %.1f pts > %d in %d bars", dropPoints, CrashVelocityPoints, CrashVelocityBars);
            TriggerCrashAlert(reason);
            return true;
         }
      }
      else if(g_BasketDirection == -1) // SELL Basket (conflicts with BULLISH move)
      {
         double risePoints = (bid - oldestOpen) / g_Point;
         if(risePoints >= CrashVelocityPoints)
         {
            g_CrashHaltUntil = now + (CrashHaltMinutes * 60);
            reason = StringFormat("Bullish Spike: rose %.1f pts > %d in %d bars", risePoints, CrashVelocityPoints, CrashVelocityBars);
            TriggerCrashAlert(reason);
            return true;
         }
      }
   }

   // --- Velocity Check B: Single Candle Explosion vs ATR ---
   double currentATR = 0.0;
   int atrHandle = iATR(_Symbol, CrashTimeframe, 14);
   if(atrHandle != INVALID_HANDLE)
   {
      double atrBuf[1];
      if(CopyBuffer(atrHandle, 0, 0, 1, atrBuf) > 0)
      {
         currentATR = atrBuf[0];
      }
      IndicatorRelease(atrHandle);
   }

   if(currentATR > 0)
   {
      double currentOpen[], currentHigh[], currentLow[];
      if(CopyOpen(_Symbol, CrashTimeframe, 0, 1, currentOpen) > 0 &&
         CopyHigh(_Symbol, CrashTimeframe, 0, 1, currentHigh) > 0 &&
         CopyLow(_Symbol, CrashTimeframe, 0, 1, currentLow) > 0)
      {
         double barRange = currentHigh[0] - currentLow[0];
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         
         bool isSingleBarExplosion = (barRange > CrashSingleBarATR_Mult * currentATR);
         if(isSingleBarExplosion)
         {
            if(g_BasketDirection == 1 && bid < currentOpen[0]) // BUY basket + Bearish candle
            {
               g_CrashHaltUntil = now + (CrashHaltMinutes * 60);
               reason = StringFormat("Bearish Single Bar Explosion (%.1f pts > %.1f ATR)", barRange / g_Point, CrashSingleBarATR_Mult);
               TriggerCrashAlert(reason);
               return true;
            }
            else if(g_BasketDirection == -1 && bid > currentOpen[0]) // SELL basket + Bullish candle
            {
               g_CrashHaltUntil = now + (CrashHaltMinutes * 60);
               reason = StringFormat("Bullish Single Bar Explosion (%.1f pts > %.1f ATR)", barRange / g_Point, CrashSingleBarATR_Mult);
               TriggerCrashAlert(reason);
               return true;
            }
         }
      }
   }

   return false;
}

//+------------------------------------------------------------------+
//| Auto News Filter (MQL5 Calendar)                                 |
//+------------------------------------------------------------------+
string g_NextNewsEventName = "None";
datetime g_NextNewsEventTime = 0;

bool IsNewsTime()
{
   if(!UseNewsFilter) return false;

   datetime now = TimeCurrent();
   datetime todayStart = now - (now % 86400); // Start of today
   datetime tomorrowEnd = todayStart + 172800; // End of tomorrow

   MqlCalendarEvent events[];
   if(CalendarEventByCurrency(NewsCurrency, events))
   {
      // Reset before scanning
      g_NextNewsEventTime = 0;
      g_NextNewsEventName = "None";

      bool currentlyInBlackout = false;

      for(int i = 0; i < ArraySize(events); i++)
      {
         // Filter by impact
         bool isHigh = (events[i].importance == CALENDAR_IMPORTANCE_HIGH);
         bool isMed  = (events[i].importance == CALENDAR_IMPORTANCE_MODERATE);
         
         if((isHigh && FilterHighImpact) || (isMed && FilterMedImpact))
         {
            MqlCalendarValue values[];
            if(CalendarValueHistoryByEvent(events[i].id, values, todayStart, tomorrowEnd))
            {
               for(int j = 0; j < ArraySize(values); j++)
               {
                  datetime newsTime = values[j].time;
                  
                  // Find the next upcoming news event for the dashboard
                  if(newsTime > now && (g_NextNewsEventTime == 0 || newsTime < g_NextNewsEventTime))
                  {
                     g_NextNewsEventTime = newsTime;
                     g_NextNewsEventName = events[i].name;
                  }

                  // Check if we are currently inside the blackout window
                  datetime blockStart = newsTime - (MinsBeforeNews * 60);
                  datetime blockEnd   = newsTime + (MinsAfterNews * 60);

                  if(now >= blockStart && now <= blockEnd)
                  {
                     currentlyInBlackout = true;
                  }
               }
            }
         }
      }
      return currentlyInBlackout;
   }
   return false;
}

//+------------------------------------------------------------------+
//| CloseAllPositions                                                |
//+------------------------------------------------------------------+
void CloseAllPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetSymbol(i) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
      ulong t = PositionGetInteger(POSITION_TICKET);
      if(!trade.PositionClose(t))
         Print("CloseAll failed ticket=", t, " err=", GetLastError());
   }
}

//+------------------------------------------------------------------+
//| ResetBasketState                                                 |
//+------------------------------------------------------------------+
void ResetBasketState(CLOSE_REASON reason)
{
   if(reason == CLOSE_LOSS_EXIT)
   {
      g_LastLossDirection = g_BasketDirection;
      g_LastLossBar       = iTime(_Symbol, PERIOD_H1, 0);
      Print("Loss exit recorded. Dir=", g_LastLossDirection,
            " Level=", g_GridLevel);
            
      if(NotifyOnBasketClose)
      {
         string msg = StringFormat("🔴 [%s] BASKET CLOSED IN LOSS! Level: %d, Loss: %.2f%%", g_BotName, g_GridLevel, MaxBasketLossPct);
         SendNotification(msg);
      }
   }
   else if (reason == CLOSE_EQUITY_STOP)
   {
      if(NotifyOnBasketClose)
      {
         string msg = StringFormat("🚨 [%s] EMERGENCY EQUITY STOP HIT! All positions closed.", g_BotName);
         SendNotification(msg);
      }
   }
   else if (reason == CLOSE_TP)
   {
      if(NotifyOnBasketClose)
      {
         string msg = StringFormat("🟢 [%s] BASKET CLOSED IN PROFIT! Level reached: %d", g_BotName, g_GridLevel);
         SendNotification(msg);
      }
   }
   
   g_BasketActive              = false;
   g_BasketDirection           = 0;
   g_GridLevel                 = 0;
   g_LastTradePrice            = 0.0;
   g_CurrentTP                 = 0.0;
   g_BlockReason               = "";
   g_ConsecutiveAdverseCandles = 0;
   g_LastBasketCloseBar        = iTime(_Symbol, PERIOD_H1, 0);
   
   // Reset Notification flags for the next basket
   g_NotifiedDD_Level1 = false;
    g_NotifiedDD_Level2 = false;
    g_NotifiedDD_Level3 = false;
    g_NotifiedDD_Custom = false;
}

//+------------------------------------------------------------------+
//| CheckEquityStop                                                  |
//+------------------------------------------------------------------+
bool CheckEquityStop()
{
   double b = GetRealBalance(), e = GetRealEquity();
   if(b <= 0) return false;
   if((e / b) * 100.0 < EquityStopPercent)
   {
      Print("EQUITY STOP. RealEq=", e, " RealBal=", b);
      CloseAllPositions();
      ResetBasketState(CLOSE_EQUITY_STOP);
      g_TradingHalted = true;
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| CheckBasketLossExit                                              |
//+------------------------------------------------------------------+
void CheckBasketLossExit()
{
   if(!g_BasketActive || MaxBasketLossPct <= 0) return;
   double pnl     = GetBasketFloatingPnL();
   if(pnl >= 0) return;
   double realBal = GetRealBalance();
   if(realBal <= 0) return;
   double lossPct = MathAbs(pnl) / realBal * 100.0;
   if(lossPct >= MaxBasketLossPct)
   {
      Print("BASKET LOSS EXIT — Loss=", lossPct, "% >= ", MaxBasketLossPct,
            "% Level=", g_GridLevel, " PnL=", pnl);
      CloseAllPositions();
      ResetBasketState(CLOSE_LOSS_EXIT);
   }
}

//+------------------------------------------------------------------+
//| OpenTrade                                                        |
//+------------------------------------------------------------------+
bool OpenTrade(int dir, double lot, double tpPrice, string comment)
{
   if(!CheckSpread()) { g_BlockReason = "Spread too wide"; return false; }
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   tpPrice    = NormalizeDouble(tpPrice, g_Digits);
   bool ok    = (dir == 1)
                ? trade.Buy(lot,  _Symbol, ask, 0.0, tpPrice, comment)
                : trade.Sell(lot, _Symbol, bid, 0.0, tpPrice, comment);
   if(!ok) Print("OpenTrade failed dir=", dir, " lot=", lot,
                 " TP=", tpPrice, " err=", GetLastError());
   return ok;
}

//+------------------------------------------------------------------+
//| StartBasket — opens level 1 trade                                |
//+------------------------------------------------------------------+
void StartBasket(int dir)
{
   double lot = GetLotForLevel(1);
   double ref = (dir == 1) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                           : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   int    tpPts  = GetDynamicTP(1);
   double initTP = NormalizeDouble((dir == 1) ? ref + tpPts * g_Point
                                              : ref - tpPts * g_Point,
                                    g_Digits);
   if(!OpenTrade(dir, lot, initTP,
                 StringFormat("Grid L1 %s", dir == 1 ? "BUY" : "SELL"))) return;

   g_BasketActive              = true;
   g_BasketDirection           = dir;
   g_GridLevel                 = 1;
   g_LastTradePrice            = ref;
   g_BlockReason               = "";
   g_ConsecutiveAdverseCandles = 0;

   UpdateAllTPs();

   Print("StartBasket L1 ", dir == 1 ? "BUY" : "SELL",
         " lot=", lot, " ref=", ref, " TP=", g_CurrentTP);
}

//+------------------------------------------------------------------+
//| CheckGridExpansion                                               |
//|                                                                  |
//| Gate sequence:                                                   |
//|  1. Per-basket level cap                                         |
//|  2. Consecutive adverse candle trend detector                    |
//|  3. ATR volatility brake                                         |
//|  4. Equity drawdown throttle                                     |
//|  5. Price distance trigger (uses manual DistTable)               |
//|  6. Spread check (inside OpenTrade)                              |
//+------------------------------------------------------------------+
void CheckGridExpansion()
{
   if(!g_BasketActive) return;

   // Gate 1: level caps
   if(g_GridLevel >= MaxLevels || g_GridLevel >= MaxLevelsPerBasket)
   {
      g_BlockReason = StringFormat("Level cap %d/%d", g_GridLevel, MaxLevelsPerBasket);
      return;
   }

   // Gate 1.5: Extreme Crash Protection (circuit breaker)
   string crashReason = "";
   if(IsCrashProtectionActive(crashReason))
   {
      g_BlockReason = crashReason;
      return;
   }

   // Gate 1.7: News filter check (blocks grid additions during news)
   if(BlockGridOnNews && IsNewsTime())
   {
      g_BlockReason = "News blackout window";
      return;
   }

   // Gate 1.8: Optional strict grid hours block (disabled in recommended Mode A)
   if(UseEntrySessionFilter && BlockGridOutsideHours && !IsEntryWindowOpen(false))
   {
      g_BlockReason = StringFormat("Grid paused: UTC %02d outside matrix", GetCurrentUTCHour());
      return;
   }

   // Gate 2: consecutive candle trend detector
   if(TrendPauseCandles > 0 && g_ConsecutiveAdverseCandles >= TrendPauseCandles)
   {
      g_BlockReason = StringFormat("Trend pause: %d/%d adverse candles",
                                   g_ConsecutiveAdverseCandles, TrendPauseCandles);
      return;
   }

   // Gate 3: ATR volatility brake
   if(!CheckVolatilityBrake())
   {
      g_BlockReason = "ATR spike";
      return;
   }

   // Gate 4: DD throttle
   int nextLevel = g_GridLevel + 1;
   string throttleStatus = "";
   int dist      = GetThrottledDistance(nextLevel, throttleStatus);
   if(dist < 0)
   {
      g_BlockReason = throttleStatus;
      return;
   }

   // Gate 5: price trigger
   double bid  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double last = GetLastOrderPrice(g_BasketDirection);

   if(g_BasketDirection == 1)
   {
      double trigger = last - dist * g_Point;
      if(bid > trigger)
      {
         g_BlockReason = StringFormat("BUY wait: need %.5f now %.5f (%.1f pts)",
                                      trigger, bid, (bid - trigger) / g_Point);
         return;
      }
   }
   else
   {
      double trigger = last + dist * g_Point;
      if(bid < trigger)
      {
         g_BlockReason = StringFormat("SELL wait: need %.5f now %.5f (%.1f pts)",
                                      trigger, bid, (trigger - bid) / g_Point);
         return;
      }
   }

   // All gates passed — open next level
   double lot  = GetLotForLevel(nextLevel);
   string comm = StringFormat("Grid L%d %s", nextLevel,
                              g_BasketDirection == 1 ? "BUY" : "SELL");

   if(OpenTrade(g_BasketDirection, lot, g_CurrentTP, comm))
   {
      g_GridLevel      = nextLevel;
      g_LastTradePrice = (g_BasketDirection == 1)
                         ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                         : SymbolInfoDouble(_Symbol, SYMBOL_BID);
      g_BlockReason    = "";
      UpdateAllTPs();
      Print("Grid L", g_GridLevel, " lot=", lot, " TP=", g_CurrentTP,
            " DD=", DoubleToString(GetEquityDrawdownPct(), 1), "%");
   }
}

//+------------------------------------------------------------------+
//| CheckBasketTP — soft backup TP check                             |
//+------------------------------------------------------------------+
void CheckBasketTP()
{
   if(!g_BasketActive) return;
   double avg  = BasketAveragePrice();
   if(avg == 0) return;
   double bid  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   int    tpPts = GetDynamicTP(g_GridLevel);
   bool hit = (g_BasketDirection ==  1 && bid >= avg + tpPts * g_Point) ||
              (g_BasketDirection == -1 && bid <= avg - tpPts * g_Point);
   if(hit)
   {
      Print("Basket TP hit. Avg=", avg, " Bid=", bid, " L=", g_GridLevel);
      CloseAllPositions();
      ResetBasketState(CLOSE_TP);
   }
}

//+------------------------------------------------------------------+
//| Session / Entry Hours Matrix Helpers                             |
//+------------------------------------------------------------------+
void ParseEntryHoursMatrix()
{
   for(int h = 0; h < 24; h++) g_AllowedHoursUTC[h] = false;
   if(!UseEntrySessionFilter)
   {
      g_ParsedHoursSummary = "ALL (24/7)";
      return;
   }

   string csv = AllowedEntryHoursUTC;
   StringTrimLeft(csv);
   StringTrimRight(csv);
   string parts[];
   int n = StringSplit(csv, ',', parts);
   string summary = "";
   int count = 0;
   for(int i = 0; i < n; i++)
   {
      string s = parts[i];
      StringTrimLeft(s);
      StringTrimRight(s);
      if(StringLen(s) == 0) continue;
      int h = (int)StringToInteger(s);
      if(h >= 0 && h <= 23 && !g_AllowedHoursUTC[h])
      {
         g_AllowedHoursUTC[h] = true;
         summary += (count > 0 ? "," : "") + StringFormat("%02d", h);
         count++;
      }
   }
   g_ParsedHoursSummary = (count > 0) ? summary : "NONE";
   Print("Session Matrix initialized (BrokerGMTOffset=", BrokerGMTOffset,
         "): Allowed UTC hours = [", g_ParsedHoursSummary,
         "] | CutoffMins=", EntryCutoffMinutes,
         " | BlockGridOutsideHours=", BlockGridOutsideHours ? "true" : "false");
}

int GetCurrentUTCHour()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   return (((dt.hour - BrokerGMTOffset) % 24) + 24) % 24;
}

bool IsEntryWindowOpen(bool applyCutoff)
{
   if(!UseEntrySessionFilter) return true;
   int utcH = GetCurrentUTCHour();
   if(utcH < 0 || utcH > 23) return false;
   if(!g_AllowedHoursUTC[utcH]) return false;

   if(applyCutoff && EntryCutoffMinutes > 0)
   {
      int nextUtcH = (utcH + 1) % 24;
      if(!g_AllowedHoursUTC[nextUtcH])
      {
         MqlDateTime dt;
         TimeToStruct(TimeCurrent(), dt);
         int cutoffMin = MathMax(0, 60 - EntryCutoffMinutes);
         if(dt.min >= cutoffMin) return false;
      }
   }
   return true;
}

//+------------------------------------------------------------------+
//| EvaluateEntry                                                    |
//+------------------------------------------------------------------+
void EvaluateEntry()
{
   if(g_TradingHalted || g_BasketActive) return;
   if(CountPositions() > 0) return;
   if(!CheckSpread()) return;

   // Session / Entry Hours Matrix (Mode A: blocks NEW L1 baskets only)
   if(!IsEntryWindowOpen(true))
   {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      g_BlockReason = StringFormat("Session Matrix: UTC %02d:%02d (Management Only)", GetCurrentUTCHour(), dt.min);
      return;
   }

   // News Filter Check
   if(IsNewsTime())
   {
      g_BlockReason = "News blackout window";
      return;
   }

   // Cooldown
   if(!CheckCooldown())
   {
      int el = (g_LastBasketCloseBar > 0)
               ? Bars(_Symbol, PERIOD_H1, g_LastBasketCloseBar, iTime(_Symbol, PERIOD_H1, 0))
               : 0;
      g_BlockReason = StringFormat("Cooldown: %d/%d bars", el, CooldownBars);
      return;
   }

   double ema = GetEMA();
   if(ema == 0) return;

   double bid    = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   int    dir    = (bid > ema) ? 1 : -1;
   double edist  = MathAbs(bid - ema) / g_Point;

   // Trend re-entry guard
   if(TrendReentryGuard > 0 && dir == g_LastLossDirection)
   {
      UpdateBarsSinceAdverse(dir);
      if(g_BarsSinceAdverse < TrendReentryGuard)
      {
         g_BlockReason = StringFormat("Re-entry guard: %d/%d clean bars",
                                      g_BarsSinceAdverse, TrendReentryGuard);
         return;
      }
   }

   // EMA distance filter
   if(edist > MaxEMADistance)
   {
      g_BlockReason = StringFormat("EMA dist %.0f > %d", edist, MaxEMADistance);
      return;
   }

   // Pullback mode
   if(EntryMode == ENTRY_PULLBACK && edist > PullbackPoints)
   {
      g_BlockReason = StringFormat("Pullback: %.0f > %d", edist, PullbackPoints);
      return;
   }

   g_BlockReason = "";
   StartBasket(dir);
}

//+------------------------------------------------------------------+
//| SyncBasketState                                                  |
//+------------------------------------------------------------------+
void SyncBasketState()
{
   int d = 0; double av = 0, tl = 0, lp = 0; int lv = 0;
   bool has = GetBasketInfo(d, av, tl, lp, lv);
   if(has)
   {
      g_BasketActive    = true;
      g_BasketDirection = d;
      g_GridLevel       = lv;
      g_LastTradePrice  = lp;
      UpdateAllTPs();
   }
   else if(g_BasketActive)
      ResetBasketState(CLOSE_TP);
}

//+------------------------------------------------------------------+
//| UpdateATRAverage                                                 |
//+------------------------------------------------------------------+
void UpdateATRAverage()
{
   double c, a;
   if(GetATR(c, a)) g_ATR_Average = a;
}


void UpdateTelemetry()
{
   double floatingPnL = 0;
   if(g_BasketActive)
   {
      floatingPnL = GetBasketFloatingPnL();
      
      // Calculate Excursion (How many points basket survived)
        double firstP = GetFirstOrderPrice(g_BasketDirection);
        double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
        double excursion = 0.0;
        
        // Use standard points format (e.g., 4114.78 - 4103.15 = 11.63)
        if(g_BasketDirection == 1 && firstP > 0 && bid < firstP) 
        {
           excursion = firstP - bid;
        }
        if(g_BasketDirection == -1 && firstP > 0 && ask > firstP) 
        {
           excursion = ask - firstP;
        }
        
        if(excursion > g_MaxBasketExcursion_Daily) g_MaxBasketExcursion_Daily = excursion;
        if(excursion > g_MaxBasketExcursion_AllTime) g_MaxBasketExcursion_AllTime = excursion;
   }

   if(floatingPnL < g_MaxFloatingDD_Daily) g_MaxFloatingDD_Daily = floatingPnL;
   if(floatingPnL < g_MaxFloatingDD_AllTime) g_MaxFloatingDD_AllTime = floatingPnL;

   if(floatingPnL > g_MaxFloatingProfit_Daily) g_MaxFloatingProfit_Daily = floatingPnL;
   if(floatingPnL > g_MaxFloatingProfit_AllTime) g_MaxFloatingProfit_AllTime = floatingPnL;

   double totalLots = 0;

   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      if(PositionGetSymbol(i)!=_Symbol)
         continue;

      if(PositionGetInteger(POSITION_MAGIC)!=MagicNumber)
         continue;

      totalLots += PositionGetDouble(POSITION_VOLUME);
   }

   if(totalLots > g_MaxLotsOpen_Daily) g_MaxLotsOpen_Daily = totalLots;
   if(totalLots > g_MaxLotsOpen_AllTime) g_MaxLotsOpen_AllTime = totalLots;

   if(g_GridLevel > g_MaxGridDepth_Daily) g_MaxGridDepth_Daily = g_GridLevel;
   if(g_GridLevel > g_MaxGridDepth_AllTime) g_MaxGridDepth_AllTime = g_GridLevel;

   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double margin = AccountInfoDouble(ACCOUNT_MARGIN);

   if(equity > 0)
   {
      double marginPct = (margin/equity)*100.0;

      if(marginPct > g_MaxMarginUsedPct_Daily) g_MaxMarginUsedPct_Daily = marginPct;
      if(marginPct > g_MaxMarginUsedPct_AllTime) g_MaxMarginUsedPct_AllTime = marginPct;

   }
   double bal = GetRealBalance();

   if(bal > 0)
   {
      double ddPctDaily = MathAbs(g_MaxFloatingDD_Daily) / bal * 100.0;
      double ddPctAllTime = MathAbs(g_MaxFloatingDD_AllTime) / bal * 100.0;
      
      double currentDDPct = MathAbs(floatingPnL) / bal * 100.0;

      if(ddPctDaily > g_WorstFloatingDDPct_Daily) g_WorstFloatingDDPct_Daily = ddPctDaily;
      if(ddPctAllTime > g_WorstFloatingDDPct_AllTime) g_WorstFloatingDDPct_AllTime = ddPctAllTime;
      
      // Handle Push Notifications for Drawdown
      if(g_BasketActive)
      {
         if(NotifyOnDDStretch && DD_Level1_Pct > 0 && currentDDPct >= DD_Level1_Pct && !g_NotifiedDD_Level1)
         {
            g_NotifiedDD_Level1 = true;
            SendNotification(StringFormat("⚠️ [%s] SURVIVAL THROTTLE ENGAGED! Drawdown crossed %.1f%%. Grid distance is now stretching (x%.1f) to protect margin.", g_BotName, DD_Level1_Pct, DD_Level1_Mult));
         }
         if(NotifyOnDDStretch && DD_Level2_Pct > 0 && currentDDPct >= DD_Level2_Pct && !g_NotifiedDD_Level2)
          {
             g_NotifiedDD_Level2 = true;
             SendNotification(StringFormat("🚨 [%s] SEVERE DRAWDOWN! Crossed %.1f%%. Grid distance is now stretching (x%.1f).", g_BotName, DD_Level2_Pct, DD_Level2_Mult));
          }
          if(NotifyOnDDStretch && DD_Level3_Pct > 0 && currentDDPct >= DD_Level3_Pct && !g_NotifiedDD_Level3)
          {
             g_NotifiedDD_Level3 = true;
             SendNotification(StringFormat("🚨 [%s] CRITICAL DRAWDOWN! Crossed %.1f%%. Grid distance is now at extreme stretch (x%.1f).", g_BotName, DD_Level3_Pct, DD_Level3_Mult));
          }
         if(NotifyOnDDPct > 0 && currentDDPct >= NotifyOnDDPct && !g_NotifiedDD_Custom)
         {
            g_NotifiedDD_Custom = true;
            SendNotification(StringFormat("⚠️ [%s] DRAWDOWN ALERT: Current floating drawdown has crossed %.1f%%", g_BotName, NotifyOnDDPct));
         }
      }
   }
}

void WriteDailyStats()
{
   datetime now = TimeCurrent();

   MqlDateTime t;
   TimeToStruct(now,t);

   static int lastDay = -1;

   // Only log at the very beginning of a new day (00:00 server time)
   if(lastDay == t.day)
      return;

   // If this is the very first time the bot is launched, initialize and create the empty file with headers
   if(lastDay == -1)
   {
      lastDay = t.day;
      g_DayStartBalance = GetRealBalance();
      
      string initFilename = StringFormat("%s_%I64d_DailyStats.csv", g_BotName, AccountInfoInteger(ACCOUNT_LOGIN));
      
      // Auto-detect and backup old 10-column stats files to prevent mismatched columns
      if(FileIsExist(initFilename, FILE_COMMON))
      {
         int fileCheck = FileOpen(initFilename, FILE_READ|FILE_TXT|FILE_COMMON);
         if(fileCheck != INVALID_HANDLE)
         {
            ulong fSize = FileSize(fileCheck);
            string firstLine = "";
            if(fSize > 0)
               firstLine = FileReadString(fileCheck);
            FileClose(fileCheck);
            
            if(fSize > 0 && StringFind(firstLine, "MaxExcursionPts_AllTime") == -1)
            {
               Print("Old CSV format detected for ", initFilename, ". Renaming to backup.");
               string backupFilename = StringFormat("%s_%I64d_DailyStats_old.csv", g_BotName, AccountInfoInteger(ACCOUNT_LOGIN));
               if(FileIsExist(backupFilename, FILE_COMMON))
                  FileDelete(backupFilename, FILE_COMMON);
               FileMove(initFilename, FILE_COMMON, backupFilename, FILE_COMMON);
            }
         }
      }
      
      int initFile = FileOpen(initFilename, FILE_READ|FILE_WRITE|FILE_CSV|FILE_COMMON);
      if(initFile != INVALID_HANDLE)
      {
         if(FileSize(initFile) == 0)
         {
            FileWrite(initFile, "Date", "Balance", "Equity", "DailyPnL", 
                       "MaxDD_Daily", "MaxDD_AllTime", 
                       "WorstDDPct_Daily", "WorstDDPct_AllTime",
                       "MaxLots_Daily", "MaxLots_AllTime", 
                       "MaxGrid_Daily", "MaxGrid_AllTime", 
                       "MaxMarginPct_Daily", "MaxMarginPct_AllTime",
                       "MaxExcursionPts_Daily", "MaxExcursionPts_AllTime");
          }
          FileClose(initFile);
       }
       return;
    }

    lastDay = t.day;

    double balance = GetRealBalance();
    double equity  = GetRealEquity();

    double dailyPnL = balance - g_DayStartBalance;

    string filename =
       StringFormat(
          "%s_%I64d_DailyStats.csv",
          g_BotName,
          AccountInfoInteger(ACCOUNT_LOGIN)
       );

    int file =
       FileOpen(
          filename,
          FILE_READ|FILE_WRITE|FILE_CSV|FILE_COMMON
       );

    if(file != INVALID_HANDLE)
    {
       if(FileSize(file) == 0)
       {
          FileWrite(
             file,
             "Date", "Balance", "Equity", "DailyPnL", 
             "MaxDD_Daily", "MaxDD_AllTime", 
             "WorstDDPct_Daily", "WorstDDPct_AllTime",
             "MaxLots_Daily", "MaxLots_AllTime", 
             "MaxGrid_Daily", "MaxGrid_AllTime", 
             "MaxMarginPct_Daily", "MaxMarginPct_AllTime",
             "MaxExcursionPts_Daily", "MaxExcursionPts_AllTime"
          );
       }

       FileSeek(file,0,SEEK_END);

       // Write the stats for the day that just finished
       FileWrite(
          file,
          TimeToString(now - 86400, TIME_DATE), // Log the previous day's date
          balance,
          equity,
          dailyPnL,
          g_MaxFloatingDD_Daily,
          g_MaxFloatingDD_AllTime,
          g_WorstFloatingDDPct_Daily,
          g_WorstFloatingDDPct_AllTime,
          g_MaxLotsOpen_Daily,
          g_MaxLotsOpen_AllTime,
          g_MaxGridDepth_Daily,
          g_MaxGridDepth_AllTime,
          g_MaxMarginUsedPct_Daily,
          g_MaxMarginUsedPct_AllTime,
          g_MaxBasketExcursion_Daily,
          g_MaxBasketExcursion_AllTime
       );

       FileClose(file);
    }
    
    // Send Daily Summary Push Notification
    if(NotifyDailySummary)
    {
       string msg = StringFormat("📊 [%s] DAILY SUMMARY\n"
                                 "Date: %s\n"
                                 "Profit: $%.2f\n"
                                 "Worst DD: %.2f%%\n"
                                 "Max Grid Lvl: %d\n"
                                 "Balance: $%.2f",
                                 g_BotName, TimeToString(now - 86400, TIME_DATE),
                                 dailyPnL, g_WorstFloatingDDPct_Daily, g_MaxGridDepth_Daily, balance);
       SendNotification(msg);
    }

    // Reset daily trackers for the new day
    g_DayStartBalance = balance;
    g_MaxFloatingDD_Daily = 0.0;
    g_MaxFloatingProfit_Daily = 0.0;
    g_MaxLotsOpen_Daily = 0.0;
    g_MaxMarginUsedPct_Daily = 0.0;
    g_MaxGridDepth_Daily = 0;
    g_WorstFloatingDDPct_Daily = 0.0;
    g_MaxBasketExcursion_Daily = 0;
}

//+------------------------------------------------------------------+
//| OnInit                                                           |
//+------------------------------------------------------------------+
int OnInit()
{
      g_Digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   
   // Auto-adjust point for Gold (XAUUSD) brokers with 3 digits
   // Standard Gold uses 2 decimal places (where point is 0.01).
   // If a broker uses 3 decimal places (point is 0.001), we scale g_Point to 0.01 so that
   // all point-based input parameters (distances, TP, trailing) function identically.
   if(g_Digits == 3)
   {
      g_Point = 0.01;
   }
   else
   {
      g_Point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   }

   // ── Preset Selector Injection ────────────────────────────────────
   string activeLots = "";
   string activeDist = "";

   switch(GridVersion)
   {
      case GRID_V1:
         g_BotName = "Bucksbell_v1";
         activeLots = "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.11,0.12,0.13,0.13,0.15,0.17,0.17,0.19,0.20,0.21,"
                      "0.23,0.24,0.26,0.27,0.28,0.29,0.30,0.31,0.32,0.33,"
                      "0.34,0.35,0.36,0.37,0.38,0.39,0.40,0.41,0.42,0.43,"
                      "0.44,0.45,0.46,0.47,0.48,0.49,0.50,0.51,0.52,0.53,"
                      "0.54,0.55,0.56,0.57,0.58,0.59,0.60,0.61,0.62,0.63,"
                      "0.64,0.65,0.66,0.67,0.68,0.69,0.70,0.71,0.72,0.73,"
                      "0.74,0.75,0.76,0.77,0.78,0.79,0.80,0.81,0.82,0.83,"
                      "0.84,0.85,0.86,0.87,0.88,0.89,0.90,0.91,0.92,0.93,"
                      "0.94,0.95,0.96,0.97,0.98,0.99";
         activeDist = "100,130,150,100,110,100,130,110,140,130,"
                      "110,120,200,250,100,300,150,200,250,100,"
                      "300,200,150,250,300,100,200,150,250,100,"
                      "300,150,200,300,250,100,150,200,300,250,"
                      "150,100,200,250,100,300,200,150,250,300,"
                      "100,150,200,100,250,300,150,200,100,250,"
                      "300,200,150,300,100,250,150,200,300,250,"
                      "100,200,150,250,300,150,100,200,250,100,"
                      "300,150,200,300,250,100,200,150,300,100,"
                      "250,150,200,250,150,300,100,200,250,300,"
                      "150,100,200,100,250,300,200,150,100,250,"
                      "150,300,200";
         break;
      case GRID_V2:
         g_BotName = "Bucksbell_v2";
         activeLots = "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.11,0.12,0.13,0.13,0.15,0.17,0.17,0.19,0.20,0.21,"
                      "0.23,0.24,0.26,0.27,0.28,0.29,0.30,0.31,0.32,0.33,"
                      "0.34,0.35,0.36,0.37,0.38,0.39,0.40,0.41,0.42,0.43,"
                      "0.44,0.45,0.46,0.47,0.48,0.49,0.50,0.51,0.52,0.53,"
                      "0.54,0.55,0.56,0.57,0.58,0.59,0.60,0.61,0.62,0.63,"
                      "0.64,0.65,0.66,0.67,0.68,0.69,0.70,0.71,0.72,0.73,"
                      "0.74,0.75,0.76,0.77,0.78,0.79,0.80,0.81,0.82,0.83,"
                      "0.84,0.85,0.86,0.87,0.88,0.89,0.90,0.91,0.92,0.93,"
                      "0.94,0.95,0.96,0.97,0.98,0.99";
         activeDist = "110,100,125,140,159,117,110,183,214,127,"
                      "201,156,239,145,172,220,118,249,134,190,"
                      "208,161,176,223,142,198,115,231,169,204,"
                      "150,187,241,132,178,212,124,193,159,225,"
                      "146,217,181,137,206,171,248,152,195,121,"
                      "234,165,209,140,186,219,130,202,174,228,"
                      "148,191,157,244,166,211,136,184,227,143,"
                      "199,160,235,125,188,216,153,203,170,242,"
                      "138,194,155,221,129,207,147,230,163,182,"
                      "246,135,200,168,224,151,192,141,213,177,"
                      "233,158,205,122,240,173";
         break;
      case GRID_V3:
         g_BotName = "Bucksbell_v3";
         activeLots = "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.11,0.12,0.13,0.13,0.15,0.17,0.17,0.19,0.20,0.21,"
                      "0.23,0.24,0.26,0.27,0.28,0.29,0.30,0.31,0.32,0.33,"
                      "0.34,0.35,0.36,0.37,0.38,0.39,0.40,0.41,0.42,0.43,"
                      "0.44,0.45,0.46,0.47,0.48,0.49,0.50,0.51,0.52,0.53,"
                      "0.54,0.55,0.56,0.57,0.58,0.59,0.60,0.61,0.62,0.63,"
                      "0.64,0.65,0.66,0.67,0.68,0.69,0.70,0.71,0.72,0.73,"
                      "0.74,0.75,0.76,0.77,0.78,0.79,0.80,0.81,0.82,0.83,"
                      "0.84,0.85,0.86,0.87,0.88,0.89,0.90,0.91,0.92,0.93,"
                      "0.94,0.95,0.96,0.97,0.98,0.99";
         activeDist = "100,200,300,400,500,600,700,800,900,1000,"
                      "1100,1200,1300,100,200,300,400,500,600,700,"
                      "800,900,1000,1100,1200,1300,100,200,300,400,"
                      "500,600,700,800,900,1000,1100,1200,1300,100,"
                      "200,300,400,500,600,700,800,900,1000,1100,"
                      "1200,1300,100,200,300,400,500,600,700,800,"
                      "900,1000,1100,1200,1300,100,200,300,400,500,"
                      "600,700,800,900,1000,1100,1200,1300,100,200,"
                      "300,400,500,600,700,800,900,1000,1100,1200,"
                      "1300,100,200,300,400,500,600,700,800,900,"
                      "1000,1100,1200,1300,100,200,300,400,500,600,"
                      "700,800,900,1000,1100,1200,1300,100,200,300,"
                      "400,500,600,700,800,900,1000,1100,1200,1300,"
                      "100,200,300,400,500,600,700,800,900,1000,"
                      "1100,1200,1300,100,200,300,400,500,600,700,"
                      "800,900,1000,1100,1200,1300,100,200,300,400,"
                      "500,600,700,800,900,1000,1100,1200,1300,100,"
                      "200,300,400,500,600,700,800,900,1000,1100,"
                      "1200,1300,100,200";
         break;
      case GRID_V4:
         g_BotName = "Bucksbell_v4";
         activeLots = "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.11,0.12,0.13,0.13,0.15,0.17,0.17,0.19,0.20,0.21,"
                      "0.23,0.24,0.26,0.27,0.28,0.29,0.30,0.31,0.32,0.33,"
                      "0.34,0.35,0.36,0.37,0.38,0.39,0.40,0.41,0.42,0.43,"
                      "0.44,0.45,0.46,0.47,0.48,0.49,0.50,0.51,0.52,0.53,"
                      "0.54,0.55,0.56,0.57,0.58,0.59,0.60,0.61,0.62,0.63,"
                      "0.64,0.65,0.66,0.67,0.68,0.69,0.70,0.71,0.72,0.73,"
                      "0.74,0.75,0.76,0.77,0.78,0.79,0.80,0.81,0.82,0.83,"
                      "0.84,0.85,0.86,0.87,0.88,0.89,0.90,0.91,0.92,0.93,"
                      "0.94,0.95,0.96,0.97,0.98,0.99";
         activeDist = "700,600,500,400,300,200,100,700,600,500,"
                      "400,300,200,100,700,600,500,400,300,200,"
                      "100,700,600,500,400,300,200,100,700,600,"
                      "500,400,300,200,100,700,600,500,400,300,"
                      "200,100,700,600,500,400,300,200,100,700,"
                      "600,500,400,300,200,100,700,600,500,400,"
                      "300,200,100,700,600,500,400,300,200,100";
         break;
      case GRID_V5:
         g_BotName = "Bucksbell_v5";
         activeLots = "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.11,0.12,0.13,0.13,0.15,0.17,0.17,0.19,0.20,0.21,"
                      "0.23,0.24,0.26,0.27,0.28,0.29,0.30,0.31,0.32,0.33,"
                      "0.34,0.35,0.36,0.37,0.38,0.39,0.40,0.41,0.42,0.43,"
                      "0.44,0.45,0.46,0.47,0.48,0.49,0.50,0.51,0.52,0.53,"
                      "0.54,0.55,0.56,0.57,0.58,0.59,0.60,0.61,0.62,0.63,"
                      "0.64,0.65,0.66,0.67,0.68,0.69,0.70,0.71,0.72,0.73,"
                      "0.74,0.75,0.76,0.77,0.78,0.79,0.80,0.81,0.82,0.83,"
                      "0.84,0.85,0.86,0.87,0.88,0.89,0.90,0.91,0.92,0.93,"
                      "0.94,0.95,0.96,0.97,0.98,0.99";
         activeDist = "300,350,400,300,350,400,300,350,400,300,"
                      "350,400,300,350,400,300,350,400,300,350,"
                      "400,300,350,400,300,350,400,300,350,400,"
                      "300,350,400,300,350,400,300,350,400,300,"
                      "350,400,300,350,400,300,350,400,300,350,"
                      "400,300,350,400,300,350,400,300,350,400,"
                      "300,350,400,300,350,400,300,350,400,300,"
                      "350,400,300,350,400,300,350,400,300,350,"
                      "400,300,350,400,300,350,400,300,350,400,"
                      "300,350,400,300,350,400,300,350,400,300";
         break;
      case GRID_V6:
         g_BotName = "Bucksbell_v6";
         activeLots = "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.11,0.12,0.13,0.13,0.15,0.17,0.17,0.19,0.20,0.21,"
                      "0.23,0.24,0.26,0.27,0.28,0.29,0.30,0.31,0.32,0.33,"
                      "0.34,0.35,0.36,0.37,0.38,0.39,0.40,0.41,0.42,0.43,"
                      "0.44,0.45,0.46,0.47,0.48,0.49,0.50,0.51,0.52,0.53,"
                      "0.54,0.55,0.56,0.57,0.58,0.59,0.60,0.61,0.62,0.63,"
                      "0.64,0.65,0.66,0.67,0.68,0.69,0.70,0.71,0.72,0.73,"
                      "0.74,0.75,0.76,0.77,0.78,0.79,0.80,0.81,0.82,0.83,"
                      "0.84,0.85,0.86,0.87,0.88,0.89,0.90,0.91,0.92,0.93,"
                      "0.94,0.95,0.96,0.97,0.98,0.99";
         activeDist = "100,200,300,400,500,600,700,800,900,1000,"
                      "1100,1200,1300,1400,1500,100,200,300,400,500,600,700,"
                      "800,900,1000,1100,1200,1300,1400,1500,100,200,300,400,"
                      "500,600,700,800,900,1000,1100,1200,1300,1400,1500,100,"
                      "200,300,400,500,600,700,800,900,1000,1100,"
                      "1200,1300,1400,1500,100,200,300,400,500,600,700,800,"
                      "900,1000,1100,1200,1300,1400,1500,100,200,300,400,500,"
                      "600,700,800,900,1000,1100,1200,1300,1400,1500,100,200,"
                      "300,400,500,600,700,800,900,1000,1100,1200,"
                      "1300,1400,1500,100,200,300,400,500,600,700,800,900,"
                      "1000,1100,1200,1300,1400,1500,100,200,300,400,500,600,"
                      "700,800,900,1000,1100,1200,1300,1400,1500,100,200,300,"
                      "400,500,600,700,800,900,1000,1100,1200,1300,1400,1500,"
                      "100,200,300,400,500,600,700,800,900,1000,"
                      "1100,1200,1300,1400,1500,100,200,300,400,500,600,700,"
                      "800,900,1000,1100,1200,1300,1400,1500,100,200,300,400,"
                      "500,600,700,800,900,1000,1100,1200,1300,1400,1500,100,"
                      "200,300,400,500,600,700,800,900,1000,1100,"
                      "1200,1300,1400,1500";
         break;
      case GRID_V7:
         g_BotName = "Bucksbell_v7";
         activeLots = "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.11,0.12,0.13,0.13,0.15,0.17,0.17,0.19,0.20,0.21,"
                      "0.23,0.24,0.26,0.27,0.28,0.29,0.30,0.31,0.32,0.33,"
                      "0.34,0.35,0.36,0.37,0.38,0.39,0.40,0.41,0.42,0.43,"
                      "0.44,0.45,0.46,0.47,0.48,0.49,0.50,0.51,0.52,0.53,"
                      "0.54,0.55,0.56,0.57,0.58,0.59,0.60,0.61,0.62,0.63,"
                      "0.64,0.65,0.66,0.67,0.68,0.69,0.70,0.71,0.72,0.73,"
                      "0.74,0.75,0.76,0.77,0.78,0.79,0.80,0.81,0.82,0.83,"
                      "0.84,0.85,0.86,0.87,0.88,0.89,0.90,0.91,0.92,0.93,"
                      "0.94,0.95,0.96,0.97,0.98,0.99";
         activeDist = "100,100,110,120,150,130,140,110,110,145,"
                      "160,110,180,150,100,200,100,200,100,200,"
                      "100,200,100,200,100,200,100,200,100,200,"
                      "100,200,100,200,100,200,100,200,100,200,"
                      "100,200,100,200,100,200,100,200,100,200,"
                      "100,200,100,200,150,200,250,150,250,200,"
                      "150,200,250,150,200,250,150,200,250,150,"
                      "250,200,150,200,250,150,200,250,150,200,"
                      "150,250,200,250,150,200,250,150,200,250,"
                      "200,150,250,150,200,250,150,200,150,250,"
                      "200,250,150,200,250,150,200,250,150,200,"
                      "250,150,200,250";
         break;
      case GRID_V8:
         g_BotName = "Bucksbell_v8";
         activeLots = "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.11,0.12,0.13,0.13,0.15,0.17,0.17,0.19,0.20,0.21,"
                      "0.23,0.24,0.26,0.27,0.28,0.29,0.30,0.31,0.32,0.33,"
                      "0.34,0.35,0.36,0.37,0.38,0.39,0.40,0.41,0.42,0.43,"
                      "0.44,0.45,0.46,0.47,0.48,0.49,0.50,0.51,0.52,0.53,"
                      "0.54,0.55,0.56,0.57,0.58,0.59,0.60,0.61,0.62,0.63,"
                      "0.64,0.65,0.66,0.67,0.68,0.69,0.70,0.71,0.72,0.73,"
                      "0.74,0.75,0.76,0.77,0.78,0.79,0.80,0.81,0.82,0.83,"
                      "0.84,0.85,0.86,0.87,0.88,0.89,0.90,0.91,0.92,0.93,"
                      "0.94,0.95,0.96,0.97,0.98,0.99";
         activeDist = "110,120,200,250,100,300,150,200,250,100,"
                      "300,350,400,300,350,400,300,350,400,300,"
                      "350,400,300,350,400,300,350,400,300,350,"
                      "400,300,350,400,300,350,400,300,350,400,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "400,300,350,400,300,350,400,300,350,400,"
                      "300,350,400,300,350,400,300,350,400,300";
         break;
      case GRID_V9:
         g_BotName = "Bucksbell_v9";
         activeLots = "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,";
         activeDist = 
                      "300,350,400,300,350,400,300,350,400,300,"
                      "350,400,300,350,400,300,350,400,300,350,"
                      "400,300,350,400,300,350,400,300,350,400,"
                      "300,350,400,300,350,400,300,350,400,300,"
                      "350,400,300,350,400,300,350,400,300,350,"
                      "400,300,350,400,300,350,400,300,350,400,"
                      "300,350,400,300,350,400,300,350,400,300,"
                      "350,400,300,350,400,300,350,400,300,350,"
                      "400,300,350,400,300,350,400,300,350,400,"
                      "300,350,400,300,350,400,300,350,400,300";
         break;
      case GRID_V10:
         g_BotName = "Bucksbell_v10";
         activeLots = "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.11,0.12,0.13,0.13,0.15,0.17,0.17,0.19,0.20,0.21,"
                      "0.23,0.24,0.26,0.27,0.28,0.29,0.30,0.31,0.32,0.33,"
                      "0.34,0.35,0.36,0.37,0.38,0.39,0.40,0.41,0.42,0.43,"
                      "0.44,0.45,0.46,0.47,0.48,0.49,0.50,0.51,0.52,0.53,"
                      "0.54,0.55,0.56,0.57,0.58,0.59,0.60,0.61,0.62,0.63,"
                      "0.64,0.65,0.66,0.67,0.68,0.69,0.70,0.71,0.72,0.73,"
                      "0.74,0.75,0.76,0.77,0.78,0.79,0.80,0.81,0.82,0.83,"
                      "0.84,0.85,0.86,0.87,0.88,0.89,0.90,0.91,0.92,0.93,"
                      "0.94,0.95,0.96,0.97,0.98,0.99";
         activeDist = "500,650,700,500,650,700,500,650,700,500,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "300,350,400,300,350,400,300,350,400,300,"
                      "350,400,300,350,400,300,350,400,300,350,"
                      "400,300,350,400,300,350,400,300,350,400,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "300,350,400,300,350,400,300,350,400,300"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "500,650,700,500,650,700,500,650,700,500,"
                      "400,300,350,400,300,350,400,300,350,400,"
                      "300,350,400,300,350,400,300,350,400,300";
         break;
      case GRID_V11:
         g_BotName = "Bucksbell_v11";
         activeLots = "0.01,0.01,0.01,0.01,0.01,0.01,0.01,0.01,0.01,0.01,"
                      "0.01,0.01,0.01,0.01,0.01,"
                      "0.02,0.02,0.02,0.02,0.02,0.02,0.02,0.02,0.02,0.02,"
                      "0.02,0.02,0.02,0.02,0.02,"
                      "0.03,0.03,0.03,0.03,0.03,0.03,0.03,0.03,0.03,0.03,"
                      "0.03,0.03,0.03,0.03,0.03,"
                      "0.04,0.04,0.04,0.04,0.04,0.04,0.04,0.04,0.04,0.04,"
                      "0.04,0.04,0.04,0.04,0.04,"
                      "0.05,0.05,0.05,0.05,0.05,0.05,0.05,0.05,0.05,0.05,"
                      "0.05,0.05,0.05,0.05,0.05,"
                      "0.06,0.06,0.06,0.06,0.06,0.06,0.06,0.06,0.06,0.06,"
                      "0.06,0.06,0.06,0.06,0.06,"
                      "0.08,0.08,0.08,0.08,0.08,0.08,0.08,0.08,0.08,0.08";
         activeDist = "200,200,200,200,200,200,200,200,200,200,"
                      "300,300,300,300,300,300,300,300,300,300,"
                      "300,300,300,300,300,"
                      "400,400,400,400,400,400,400,400,400,400,"
                      "400,400,400,400,400,400,400,400,400,400,"
                      "400,400,400,400,400,"
                      "500,500,500,500,500,500,500,500,500,500,"
                      "500,500,500,500,500,500,500,500,500,500,"
                      "500,500,500,500,500,"
                      "600,600,600,600,600,600,600,600,600,600,"
                      "600,600,600,600,600,600,600,600,600,600,"
                      "600,600,600,600";
         break;
      case GRID_V12:
         g_BotName = "Bucksbell_v12";
         activeLots = "0.01,0.01,0.01,0.01,0.01,0.01,0.01,0.01,0.01,0.01,"
                      "0.01,0.01,0.01,0.01,0.01,"
                      "0.02,0.02,0.02,0.02,0.02,0.02,0.02,0.02,0.02,0.02,"
                      "0.02,0.02,0.02,0.02,0.02,"
                      "0.03,0.03,0.03,0.03,0.03,0.03,0.03,0.03,0.03,0.03,"
                      "0.03,0.03,0.03,0.03,0.03,"
                      "0.04,0.04,0.04,0.04,0.04,0.04,0.04,0.04,0.04,0.04,"
                      "0.04,0.04,0.04,0.04,0.04,"
                      "0.05,0.05,0.05,0.05,0.05,0.05,0.05,0.05,0.05,0.05,"
                      "0.05,0.05,0.05,0.05,0.05,"
                      "0.06,0.06,0.06,0.06,0.06,0.06,0.06,0.06,0.06,0.06,"
                      "0.06,0.06,0.06,0.06,0.06,"
                      "0.08,0.08,0.08,0.08,0.08,0.08,0.08,0.08,0.08,0.08";
         activeDist = "500,500,500,500,500,500,500,500,500,500,"
                      "500,500,500,500,500,"
                      "800,800,800,800,800,800,800,800,800,800,"
                      "800,800,800,800,800,800,800,800,800,800,"
                      "800,800,800,800,800,"
                      "1100,1100,1100,1100,1100,1100,1100,1100,1100,1100,"
                      "1100,1100,1100,1100,1100,1100,1100,1100,1100,1100,"
                      "1100,1100,1100,1100,1100,1100,1100,1100,1100,1100,"
                      "1400,1400,1400,1400,1400,1400,1400,1400,1400,1400,"
                      "1400,1400,1400,1400,1400,1400,1400,1400,1400,1400,"
                      "1400,1400,1400,1400,1400,1400,1400,1400,1400";
         break;
      case GRID_V13:
         g_BotName = "Bucksbell_v13";
         activeLots = "0.01,0.02,0.03,0.04,0.05,0.06,0.07,0.08,0.09,0.10,"
                      "0.11,0.12,0.13,0.13,0.14,0.15,0.16,0.16,0.17,0.18,"
                      "0.19,0.20,0.21,0.23,0.26,0.28,0.31,0.33,0.35,0.40,"
                      "0.43,0.46,0.48,0.50,0.53,0.56,0.60,0.63,0.65,0.67,"
                      "0.69,0.71,0.74,0.77,0.80,0.84,0.88,0.93,0.95,0.98,"
                      "1.00,1.10,1.20,1.30,1.50,1.60,1.80,1.95,2.00,2.10,"
                      "2.20,2.30,2.40,2.50,2.60,2.70,2.80,2.90,3.10,3.30,"
                      "3.60,3.80,3.90,4.00,4.10,4.20,4.30,4.40,4.50,4.60,"
                      "4.70,4.80,4.90,5.00,5.10,5.20,5.30,5.40,5.50,5.60,"
                      "5.70,5.80,5.90,6.00,6.10,6.20,6.30,6.40,6.50,6.60";
         activeDist = "100,100,100,100,100,150,150,150,200,200,"
                      "200,250,250,250,250,250,250,300,300,300,"
                      "300,300,300,300,300,300,300,300,500,300,"
                      "300,300,300,300,300,300,300,300,300,300,"
                      "300,300,300,300,500,300,300,300,300,300,"
                      "300,300,300,300,350,350,350,350,350,350,"
                      "380,380,380,380,390,400,400,400,400,400,"
                      "400,400,430,430,430,430,430,430,400,430,"
                      "430,470,470,470,470,470,470,470,470,500,"
                      "500,500,500,500,500,500,500,500,500";
         break;
      case GRID_CUSTOM: 
      default:
         g_BotName = CustomBotName;
         activeLots = GridLots;
         activeDist = GridDistances;
         break;
   }

   int lotsFound = ParseCSVDoubles(activeLots,      g_LotTable,  MAX_GRID_LEVELS);
   int distFound = ParseCSVInts   (activeDist,      g_DistTable, MAX_GRID_LEVELS - 1);

   Print("GridLots parsed: ",      lotsFound, " values (remaining filled by last value)");
   Print("GridDistances parsed: ", distFound, " values (remaining filled by last value)");

   // Validate: warn if any lot is zero or negative
   for(int i = 0; i < MAX_GRID_LEVELS; i++)
   {
      if(g_LotTable[i] <= 0)
      {
         Print("WARNING: Level ", i+1, " lot = ", g_LotTable[i],
               " — invalid, setting to 0.01");
         g_LotTable[i] = 0.01;
      }
   }
   for(int i = 0; i < MAX_GRID_LEVELS - 1; i++)
   {
      if(g_DistTable[i] <= 0)
      {
         Print("WARNING: Distance[", i, "] = ", g_DistTable[i],
               " — invalid, setting to 100");
         g_DistTable[i] = 100;
      }
   }

   // Print full table to Journal for verification
   ValidateAndPrintGridTable();
   ParseEntryHoursMatrix();

   // ── Trade setup ──────────────────────────────────────────────────
   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(30);
   trade.SetTypeFilling(ORDER_FILLING_FOK);

   SyncBasketState();
   UpdateATRAverage();
   UpdateConsecutiveAdverseCandles();

   g_RealBalance = GetRealBalance();
   g_DayStartBalance = GetRealBalance();

   Print("GridEA v1.6 ready. L1_lot=", GetLotForLevel(1),
         " L1→L2_dist=", GetDistanceForLevel(2), " pts",
         " RealBal=", g_RealBalance,
         " Basket=", g_BasketActive, " Lvl=", g_GridLevel);
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| OnDeinit                                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   Comment("");
   Print("GridEA v1.6 stopped. reason=", reason);
}

//+------------------------------------------------------------------+
//| SimulateSurvivalExcursion                                        |
//+------------------------------------------------------------------+
double SimulateSurvivalExcursion(int &maxLevelReached)
{
   double balance = GetRealBalance();
   if(balance <= 0) { maxLevelReached = 0; return 0; }
   
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0) { maxLevelReached = 0; return 0; }
   
   double pointValue = (g_Point / tickSize) * tickValue;
   
   double currentExcursionPts = 0;
   double totalLots = GetLotForLevel(1);
   int currentLevel = 1;
   double floatingLoss = 0;
   
   while(floatingLoss < balance && currentLevel <= MAX_GRID_LEVELS)
   {
       double currentDD = (floatingLoss / balance) * 100.0;
       if(DD_Pause_Pct > 0 && currentDD >= DD_Pause_Pct)
       {
           double remainingBalance = balance - floatingLoss;
           if(totalLots > 0) currentExcursionPts += remainingBalance / (totalLots * pointValue);
           break;
       }
       
       if(currentLevel < MAX_GRID_LEVELS && currentLevel < MaxLevels)
       {
           int baseDist = GetDistanceForLevel(currentLevel + 1);
           int stretchedDist = baseDist;
           
           if(DD_Level3_Pct > 0 && currentDD >= DD_Level3_Pct)
               stretchedDist = (int)MathRound(baseDist * DD_Level3_Mult);
           else if(DD_Level2_Pct > 0 && currentDD >= DD_Level2_Pct)
               stretchedDist = (int)MathRound(baseDist * DD_Level2_Mult);
           else if(DD_Level1_Pct > 0 && currentDD >= DD_Level1_Pct)
               stretchedDist = (int)MathRound(baseDist * DD_Level1_Mult);
               
           double lossIncrement = totalLots * stretchedDist * pointValue;
           
           if(floatingLoss + lossIncrement >= balance)
           {
               double remainingBalance = balance - floatingLoss;
               currentExcursionPts += remainingBalance / (totalLots * pointValue);
               break;
           }
           else
           {
               floatingLoss += lossIncrement;
               currentExcursionPts += stretchedDist;
               currentLevel++;
               totalLots += GetLotForLevel(currentLevel);
           }
       }
       else
       {
           double remainingBalance = balance - floatingLoss;
           if(totalLots > 0) currentExcursionPts += remainingBalance / (totalLots * pointValue);
           break;
       }
   }
   
   maxLevelReached = currentLevel;
   return currentExcursionPts;
}

//+------------------------------------------------------------------+
//| OnTick                                                           |
//+------------------------------------------------------------------+
void OnTick()
{
   if(g_TradingHalted) { Comment("HALTED — Equity stop."); return; }
   if(CheckEquityStop()) return;
UpdateTelemetry();
WriteDailyStats();
   datetime bar = iTime(_Symbol, PERIOD_H1, 0);
   if(bar != g_LastBarTime)
   {
      g_LastBarTime = bar;
      SyncBasketState();
      UpdateATRAverage();
      UpdateConsecutiveAdverseCandles();
      g_RealBalance = GetRealBalance();
   }

   // Detect manual position closures or additions on every tick
   int currentPositions = CountPositions();
   if((g_BasketActive && currentPositions != g_GridLevel) || (!g_BasketActive && currentPositions > 0))
   {
      Print("Position count changed! Expected: ", g_GridLevel, " Actual: ", currentPositions, " -> Resyncing basket state.");
      SyncBasketState();
   }

   if(g_BasketActive)
   {
      CheckBasketLossExit();
      if(g_BasketActive) 
      { 
         CheckBasketTP(); 
         ManageTrailingStop(); // <-- Added Trailing Stop execution
         CheckGridExpansion(); 
      }
   }
   else
   {
      EvaluateEntry();
   }
   
   // Update block reason if crash protection is active
   string crashCheckReason = "";
   if(IsCrashProtectionActive(crashCheckReason))
   {
      g_BlockReason = crashCheckReason;
   }

   // ── Dashboard ────────────────────────────────────────────────────
   double realBal = GetRealBalance(), realEq = GetRealEquity();
   double dd      = GetEquityDrawdownPct();
   double avg     = g_BasketActive ? BasketAveragePrice() : 0.0;
   double bid     = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ema     = GetEMA();
   double emaDist = (ema > 0) ? MathAbs(bid - ema) / g_Point : 0;
   int    spread  = (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   int    dynTP   = GetDynamicTP(g_GridLevel > 0 ? g_GridLevel : 1);
   double pnl     = g_BasketActive ? GetBasketFloatingPnL() : 0.0;
   double lossPct = (realBal > 0 && pnl < 0) ? MathAbs(pnl) / realBal * 100.0 : 0.0;

   // Next level info
   double nextTrigger = 0.0;
   double nextLot     = 0.0;
   string currentThrottleStatus = "Normal";
   if(g_BasketActive && g_GridLevel < MaxLevelsPerBasket)
   {
      int nl = g_GridLevel + 1;
      int nd = GetThrottledDistance(nl, currentThrottleStatus);
      double lp = GetLastOrderPrice(g_BasketDirection);
      if(nd > 0 && lp > 0)
         nextTrigger = (g_BasketDirection == 1)
                       ? lp - nd * g_Point
                       : lp + nd * g_Point;
      nextLot = GetLotForLevel(nl);
   }

   double cATR = 0, aATR = 0;
   GetATR(cATR, aATR);

   int cdLeft = 0;
   if(g_LastBasketCloseBar > 0 && !g_BasketActive)
   {
      int el = Bars(_Symbol, PERIOD_H1, g_LastBasketCloseBar, iTime(_Symbol, PERIOD_H1, 0));
      cdLeft = MathMax(0, CooldownBars - el);
   }

   double projectedProfit = 0.0;
   if(g_BasketActive && g_CurrentTP > 0)
   {
      double totalLots = 0;
      double avgPrice = BasketAveragePrice();
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         if(PositionGetSymbol(i) != _Symbol) continue;
         if(PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
         totalLots += PositionGetDouble(POSITION_VOLUME);
      }
      
      // Calculate expected profit based on average price and TP distance
      double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      
      if(g_BasketDirection == 1) // BUY
      {
         projectedProfit = ((g_CurrentTP - avgPrice) / tickSize) * tickValue * totalLots;
      }
      else if(g_BasketDirection == -1) // SELL
      {
         projectedProfit = ((avgPrice - g_CurrentTP) / tickSize) * tickValue * totalLots;
      }
   }

   string block = (g_BlockReason != "") ? "BLOCK: " + g_BlockReason : (g_BasketActive ? "MONITORING" : "WAITING FOR ENTRY");
   if(g_TradingHalted) block = "HALTED (Equity Stop)";
   
   string crashStatus = "OFF";
   if(UseCrashProtection)
   {
      datetime now = TimeCurrent();
      if(g_CrashHaltUntil > now)
      {
         int minsLeft = (int)((g_CrashHaltUntil - now) / 60);
         crashStatus = StringFormat("ACTIVE (Halt %dm left)", minsLeft);
      }
      else
      {
         crashStatus = "ON (Ready)";
      }
   }
   
   // Force the news filter to run to update the next event text
   bool isNewsBlackout = false;
   if(UseNewsFilter) isNewsBlackout = IsNewsTime();
   if(!g_BasketActive && isNewsBlackout) 
   {
      block = "BLOCK: News blackout window";
      
      // Send push notification when entering a new news blackout
      if(NotifyOnNewsBlock && g_NextNewsEventTime > 0 && g_NextNewsEventTime != g_LastNewsNotifiedTime)
      {
         g_LastNewsNotifiedTime = g_NextNewsEventTime;
         string msg = StringFormat("🛑 [%s] NEWS BLACKOUT ACTIVE!\nEvent: %s\nTime: %s", 
                                   g_BotName, g_NextNewsEventName, 
                                   TimeToString(g_NextNewsEventTime, TIME_DATE|TIME_MINUTES));
         SendNotification(msg);
      }
   }

   string nextNewsStr = "None";
   if(UseNewsFilter && g_NextNewsEventTime > 0)
   {
      nextNewsStr = StringFormat("%s (%s)", TimeToString(g_NextNewsEventTime, TIME_DATE|TIME_MINUTES), g_NextNewsEventName);
   }

   int survivalMaxLvl = 0;
   double survivalEst = SimulateSurvivalExcursion(survivalMaxLvl);
   string survivalPriceStr = "N/A";
   if(survivalEst > 0)
   {
       if(g_BasketActive && avg > 0)
       {
           double p = (g_BasketDirection == 1) ? avg - (survivalEst * g_Point) : avg + (survivalEst * g_Point);
           survivalPriceStr = DoubleToString(p, g_Digits);
       }
       else
       {
           double pBuy = bid - (survivalEst * g_Point);
           double pSell = bid + (survivalEst * g_Point);
           survivalPriceStr = StringFormat("B<%.2f/S>%.2f", pBuy, pSell);
       }
   }

   string sessionStr = "OFF (24/7)";
   if(UseEntrySessionFilter)
   {
      MqlDateTime dtNow;
      TimeToStruct(TimeCurrent(), dtNow);
      int utcH = GetCurrentUTCHour();
      sessionStr = StringFormat("ON [%s | -%dm] | UTC %02d:%02d (%s)",
                                g_ParsedHoursSummary, EntryCutoffMinutes, utcH, dtNow.min,
                                IsEntryWindowOpen(true) ? "ENTRY OPEN" : "MGMT ONLY");
   }

   Comment(StringFormat(
      "=== XAUUSD Grid EA v1.6 [Manual Table]%s ===\n"
      "Account: %s | Bal: %.2f | Eq: %.2f | DD: %.2f%%\n"
      "--------------------------------------------------\n"
      "BASKET STATUS:\n"
      "Active: %s | Dir: %s | Level: %d\n"
      "Avg Price: %.5f | Next Lot: %.2f\n"
      "Current TP: %.5f (%d pts)\n"
      "Floating PnL: %.2f (%.2f%%)\n"
      "Expected TP Profit: $%.2f\n"
      "Next Trigger: %s\n"
      "Est. Survival Limit: %s (Max Lvl %d)\n"
      "Max DD ($): %.2f [All-Time: %.2f]\n"
      "Worst DD %%: %.2f%% [All-Time: %.2f%%]\n"
      "Max Lots: %.2f [All-Time: %.2f]\n"
      "Max Grid Lvl: %d [All-Time: %d]\n"
      "Max Margin: %.2f%% [All-Time: %.2f%%]\n"
      "Max Excursion: %.2f pts [All-Time: %.2f pts]\n"
      "--------------------------------------------------\n"
      "FILTERS & SYSTEM:\n"
      "Session Matrix: %s\n"
      "News Filter: %s\n"
      "Next High Impact News: %s\n"
      "EMA(%d): %.5f (Dist: %.0f) | ATR: %.2f (Avg: %.2f)\n"
      "Spread: %d | Adv. Candles: %d\n"
      "Survival Throttle: %s | Crash Filter: %s\n"
      "Cooldown Bars Left: %d | Last Loss: %s\n"
      "Status: %s\n"
      "==================================================",
      CentAccount ? " [CENT]" : "",
      AccountInfoString(ACCOUNT_SERVER), realBal, realEq, dd,
      g_BasketActive ? "YES" : "NO",
      g_BasketDirection == 1 ? "BUY" : (g_BasketDirection == -1 ? "SELL" : "NONE"),
      g_GridLevel,
      avg, nextLot,
      g_CurrentTP, dynTP,
      pnl, lossPct,
      projectedProfit,
      nextTrigger > 0 ? DoubleToString(nextTrigger, g_Digits) : "N/A",
      survivalPriceStr, survivalMaxLvl,
      g_MaxFloatingDD_Daily, g_MaxFloatingDD_AllTime,
      g_WorstFloatingDDPct_Daily, g_WorstFloatingDDPct_AllTime,
      g_MaxLotsOpen_Daily, g_MaxLotsOpen_AllTime,
      g_MaxGridDepth_Daily, g_MaxGridDepth_AllTime,
      g_MaxMarginUsedPct_Daily, g_MaxMarginUsedPct_AllTime,
      g_MaxBasketExcursion_Daily, g_MaxBasketExcursion_AllTime,
      sessionStr,
      UseNewsFilter ? (isNewsBlackout ? "ACTIVE (Blackout)" : "ON (Clear)") : "OFF",
      nextNewsStr,
      EMA_Period, ema, emaDist, cATR, aATR,
      spread, g_ConsecutiveAdverseCandles,
      currentThrottleStatus, crashStatus,
      cdLeft,
      g_LastLossDirection ==  1 ? "BUY" : (g_LastLossDirection == -1 ? "SELL" : "None"),
      block
   ));
}
//+------------------------------------------------------------------+
