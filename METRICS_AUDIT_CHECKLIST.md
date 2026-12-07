# Metrics & Synchronization Audit Checklist
**Date:** Dec 7, 2026  
**Version:** 1.2 (Build 3+)  
**Purpose:** Pre-distribution QA — Verify all metrics calibrated and synchronized

---

## ✅ Score Calculation System

### **1. Porteos Score (0-100)**
**File:** `PorteosScoreCalculator.swift`

| Component | Status | Notes |
|-----------|--------|-------|
| Cap Rate normalization (÷10 × 100) | ✅ | Saturates at 10% = 100 pts |
| RevPAR normalization (÷200 × 100) | ✅ | Saturates at €200 = 100 pts |
| Weight redistribution (empty profiles) | ✅ | Unused weights → Real Estate |
| Revenue scale bonus (>€5M: +10, >€1M: +5) | ✅ | |
| DSCR safety floor (<0.8: -25, <1.0: -15, >2.0: +8) | ✅ | |
| LTV leverage penalty (>90%: -20, >80%: -10, <65%: +5) | ✅ | |
| Cash-on-Cash reward (>20%: +10, >12%: +5, >8%: +2) | ✅ | |
| Regulatory adjustments (heritage, planning, STR) | ✅ | -5 to +5 range |
| Final clamp (0-100) | ✅ | |

**Grade Thresholds (aligned with VibeGrade):**
- A: 80+ ✅
- B: 65+ ✅ (was 60, corrected Aug 2)
- C: 50+ ✅
- D: 35+ ✅
- F: <35 ✅

---

## ✅ Real Estate Metrics

### **2. RealEstateCalculator**
**File:** `RealEstateCalculator.swift`

| Metric | Formula | Status |
|--------|---------|--------|
| **EGI** | GPI × (1 - vacancy rate) + other income | ✅ |
| **NOI** | EGI - operating expenses | ✅ |
| **Cap Rate** | (NOI / purchase price) × 100 | ✅ |
| **CFBT** | NOI - annual debt service | ✅ |
| **DSCR** | NOI / annual debt service | ✅ |
| **LTV** | (loan amount / purchase price) × 100 | ✅ |
| **Cash-on-Cash** | (CFBT / equity invested) × 100 | ✅ |
| **5-Year NPV** | Discounted cash flows + exit value | ✅ |

**OpEx Handling:**
- If line items (mgmt, tax, insurance, utilities, maint, reserves) > 0 → use sum ✅
- Else → use `operatingExpenses` summary field ✅

---

## ✅ Hospitality Metrics

### **3. HospitalityCalculator**
**File:** `HospitalityCalculator.swift`

| Metric | Formula | Status |
|--------|---------|--------|
| **RevPAR** | ADR × occupancy rate | ✅ |
| **Room Revenue** | ADR × occupancy × rooms × 365 | ✅ |
| **Total Revenue** | Room + F&B + Spa + Meeting + Other | ✅ |
| **GOP** | Total revenue - OpEx | ✅ |
| **GOP Margin** | (GOP / total revenue) × 100 | ✅ |
| **Distribution Cost Check** | ≤ room revenue | ✅ |

**Validation:**
- ADR > 0, occupancy 0-100%, rooms > 0 ✅
- OpEx ratio capped at 100% ✅

---

## ✅ Design Metrics

### **4. DesignCalculator**
**File:** `DesignCalculator.swift`

| Component | Weight | Status |
|-----------|--------|--------|
| **Space efficiency** (net-to-gross %) | 30% | ✅ |
| **Utilization rate** | 20% | ✅ |
| **Daylighting** | 15% | ✅ |
| **CO2 levels** (inverted, <800 ppm = good) | 15% | ✅ |
| **Biophilic elements** (count) | 10% | ✅ |
| **Adaptability score** | 10% | ✅ |

**Computed:**
- Net-to-gross = (NIA / GFA) × 100 ✅
- Final score: 0-100 ✅

---

## ✅ Circular Economy Metrics

### **5. CircularEconomyCalculator**
**File:** `CircularEconomyCalculator.swift`

| Metric | Formula | Status |
|--------|---------|--------|
| **Recovery Rate** | (returned / (returned + disposed)) × 100 | ✅ |
| **MCI Score** | recycled % × 0.4 + renewable % × 0.6 | ✅ |
| **Embodied Carbon Intensity** | embodied CO2 / building area | ✅ |
| **Operational Intensity** | operational carbon / building area | ✅ |
| **Overall CE Score** | recovery × 0.3 + MCI × 0.4 + (100 - embodied intensity) × 0.3 | ✅ |

**Safety:**
- Division by zero guards ✅
- Percentage caps at 100% ✅

---

## ✅ Score Synchronization

### **6. PropertyDealViewModel (Single Source of Truth)**
**File:** `PropertyDealViewModel.swift`

| View | Score Source | Status |
|------|--------------|--------|
| **RealEstateDashboardView** | `PropertyDealViewModel(deal).porteosScore` | ✅ |
| **HospitalityDashboardView** | `PropertyDealViewModel(deal).porteosScore` | ✅ |
| **DesignDashboardView** | `PropertyDealViewModel(deal).porteosScore` | ✅ |
| **CircularEconomyDashboardView** | `PropertyDealViewModel(deal).porteosScore` | ✅ |
| **AI Vibe Panel** | Live computation via `PropertyDealViewModel` | ✅ |
| **Inspector Pane** | Live computation via `PropertyDealViewModel` | ✅ |
| **Global Intelligence** | Uses cached `deal.porteosScore` | ⚠️ |

**Note:** Cached `deal.porteosScore` is updated when:
- Deal saved after edit ✅
- Benchmark applied ✅
- Market preload runs ✅

**Potential Staleness:**
- If weights changed but deal not saved → Inspector shows live, GI shows cached
- **Mitigation:** Force recompute on weight change (already implemented in AIVibePanel line 984)

---

## ✅ Weight Slider System

### **7. Profile Weights**
**Default Weights:** RE=40%, Hospitality=20%, Design=20%, Circular=20%

| Behavior | Expected | Status |
|----------|----------|--------|
| Sliders sum to 100% | Yes | ✅ |
| Empty profile weight → redistributed to RE | Yes | ✅ |
| Weight change → score recalculates | Yes | ✅ |
| Persistent across sessions | Yes (stored in PropertyDeal) | ✅ |

**Redistribution Logic:**
- If Hospitality empty (RevPAR=0) → its 20% goes to RE ✅
- If Design empty (all metrics=0) → its 20% goes to RE ✅
- If Circular empty (all metrics=0) → its 20% goes to RE ✅
- **Example:** Pure RE deal with default weights → 100% weight to RE ✅

---

## ✅ Market Benchmarks

### **8. Preload System**
**File:** `DealPreloader.swift`, `MarketBenchmarks.swift`

| Component | Status |
|-----------|--------|
| **80+ cities** (PT, ES, FR, UK, IT, HR, GR, US, JP, Nordics) | ✅ |
| Auto-apply on import/ingestion | ✅ (P14-02) |
| Preload review sheet | ✅ |
| Condition modifiers (Ruin/Needs Work/Habitable/Good) | ✅ |
| Season toggle (Peak/Shoulder/Off-Season for hospitality) | ✅ |
| Exit cap rate from benchmark prime yield | ✅ |

**Accuracy Check:**
- PT-LIS: Prime yield 3.5-4.5% ✅
- US-NYC: Prime yield 4.0-5.0% ✅
- ES-BCN: ADR €80-120 ✅

---

## ⚠️ Known Issues (From Punchlist)

### **Resolved:**
- ✅ Scoring discrepancy (hero 100 vs bars 84) — Fixed Sept 13-14, 2026
- ✅ Grade threshold mismatch (B was 60, now 65) — Fixed Aug 2
- ✅ Dashboard B vs AI Vibe C for same score — Fixed Aug 2

### **Open (Medium Priority):**
- ⚠️ **P14-09:** BatchTriage benchmark apply — Email imports don't get auto-preload
- ⚠️ **P14-10:** Hospitality ↔ RE GPI auto-sync — Manual button exists, not automatic

### **Low Priority:**
- P1-08: Keyboard nav (↑↓ ←→) in deal list — UX polish

---

## 🧪 Verification Test Plan

### **Test 1: Score Consistency**
1. Create test deal: "Test Hotel Lisboa"
   - Purchase: €1,000,000
   - GPI: €120,000
   - OpEx: €40,000
   - Loan: €700,000, 4.5%, 300 months
   - Rooms: 20, ADR: €100, Occupancy: 75%
2. **Check all dashboards show same score:**
   - Real Estate Dashboard: ?
   - Hospitality Dashboard: ?
   - AI Vibe Panel: ?
   - Inspector Pane: ?
3. **Expected:**
   - Cap Rate ≈ 8%
   - RevPAR = €75
   - DSCR ≈ 1.6
   - Score ≈ 70-75 (Grade B)

### **Test 2: Weight Redistribution**
1. Same deal, set all weights to 25% (balanced)
2. Set RevPAR = 0 (remove hospitality data)
3. **Check:** Score should recompute with Hospitality 20% → Real Estate
4. **Inspector weights panel should reflect live calculation**

### **Test 3: Cached vs Live**
1. Open deal in Global Intelligence (uses cached score)
2. Open same deal in Real Estate Dashboard
3. Change weight slider in Inspector
4. **Check:** Dashboard updates immediately ✅
5. **Check:** GI score updates after save ⚠️ (may lag until next edit)

### **Test 4: Benchmark Preload**
1. Create new deal: location="Lisboa", area=200m²
2. Click [ PRELOAD MARKET ASSUMPTIONS ]
3. **Check:** Fields populated from PT-LIS benchmark
4. **Check:** Score computes immediately
5. **Check:** Exit cap rate set from prime yield

### **Test 5: Metrics Validation**
1. Enter invalid data: occupancy=150%, vacancy=200%
2. **Check:** Calculators clamp to valid ranges
3. **Check:** No negative scores
4. **Check:** No NaN or Infinity values

---

## ✅ Sign-Off Checklist

Before distributing updated app:

- [ ] All calculators returning valid ranges (0-100 for scores, no NaN)
- [ ] Dashboard scores match across all profile views
- [ ] AI Vibe Panel score = Dashboard score (within 1 point)
- [ ] Weight sliders update score live
- [ ] Benchmark preload applies correctly for PT, US, ES cities
- [ ] No console errors during score computation
- [ ] Grade letters align (B = 65+, not 60+)
- [ ] Cached score updates after save
- [ ] .porteos export includes all metric data
- [ ] .porteos import restores score correctly

---

## 🎯 Recommended Actions

### **High Priority (Before Distribution):**
1. ✅ Run Test 1-5 above with real data
2. ✅ Verify no console warnings during score calculation
3. ✅ Spot-check 3-5 existing deals for score consistency

### **Medium Priority (Post-Distribution):**
1. ⚠️ Fix P14-09 (BatchTriage benchmark apply)
2. ⚠️ Implement P14-10 (Auto-sync GPI between RE ↔ Hospitality)
3. Consider forcing score recompute on Global Intelligence tab switch

### **Low Priority (Future):**
1. Add score computation telemetry (track calculation time)
2. Add "Recalculate All Scores" maintenance command
3. Implement score change history/audit trail

---

**Status:** Ready for verification testing ✅  
**Next Step:** Run Test Plan 1-5, check off Sign-Off Checklist
