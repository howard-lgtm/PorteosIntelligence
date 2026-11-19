import SwiftUI

// MARK: - RealEstateSensitivityModule
// Enhanced sensitivity analysis with upside/downside/stress scenarios
// Matches HospitalitySensitivityBlock pattern for consistency

struct RealEstateSensitivityModule: View {

    let deal: PropertyDeal

    private var accent: Color { ProfileType.realEstate.accentColor }

    private func inputs(gpiPct: Double = 0, vacancyPp: Double = 0, opexPct: Double = 0) -> RealEstateCalculator.FullInputs {
        let scaledGPI = deal.grossPotentialIncome * (1 + gpiPct / 100)
        let scaledVacancy = deal.vacancyRate + vacancyPp  // Percentage point change
        let scaledOpEx = deal.operatingExpenses * (1 + opexPct / 100)
        
        return RealEstateCalculator.FullInputs(
            grossPotentialIncome:   max(0, scaledGPI),
            vacancyRate:            min(100, max(0, scaledVacancy)),
            otherIncome:            deal.otherIncome,
            operatingExpenses:      max(0, scaledOpEx),
            opexPropertyManagement: deal.opexPropertyManagement,
            opexPropertyTax:        deal.opexPropertyTax,
            opexInsurance:          deal.opexInsurance,
            opexUtilities:          deal.opexUtilities,
            opexMaintenance:        deal.opexMaintenance,
            opexCapitalReserves:    deal.opexCapitalReserves,
            purchasePrice:          deal.purchasePrice,
            closingCosts:           deal.closingCosts,
            renovationBudget:       deal.renovationBudget,
            loanAmount:             deal.loanAmount,
            interestRate:           deal.interestRate,
            amortizationMonths:     deal.amortizationMonths,
            exitCapRate:            deal.exitCapRate
        )
    }

    private var base: RealEstateCalculator.FullMetrics {
        RealEstateCalculator.calculateFull(inputs: inputs())
    }

    private struct Row {
        let label: String
        let deltaPct: Double  // % of base NOI
        let suffix: String
    }

    private var rows: [Row] {
        let b = base
        guard b.netOperatingIncome > 0 else {
            return [
                Row(label: "Insufficient data", deltaPct: 0, suffix: "")
            ]
        }
        
        // Upside scenarios (favorable)
        let gpiUp      = RealEstateCalculator.calculateFull(inputs: inputs(gpiPct: +10))
        let vacancyDown = RealEstateCalculator.calculateFull(inputs: inputs(vacancyPp: -5))
        let opexDown   = RealEstateCalculator.calculateFull(inputs: inputs(opexPct: -10))
        
        // Downside scenarios (adverse)
        let gpiDown    = RealEstateCalculator.calculateFull(inputs: inputs(gpiPct: -10))
        let vacancyUp   = RealEstateCalculator.calculateFull(inputs: inputs(vacancyPp: +5))
        let opexUp     = RealEstateCalculator.calculateFull(inputs: inputs(opexPct: +10))
        
        // Combined stress (all three factors adverse)
        let stress     = RealEstateCalculator.calculateFull(inputs: inputs(gpiPct: -10, vacancyPp: +5, opexPct: +10))
        
        return [
            // Upside (favorable)
            Row(label: "GPI +10%",          deltaPct: ((gpiUp.netOperatingIncome - b.netOperatingIncome) / b.netOperatingIncome) * 100,      suffix: "NOI"),
            Row(label: "Vacancy −5pp",      deltaPct: ((vacancyDown.netOperatingIncome - b.netOperatingIncome) / b.netOperatingIncome) * 100, suffix: "NOI"),
            Row(label: "OpEx −10%",         deltaPct: ((opexDown.netOperatingIncome - b.netOperatingIncome) / b.netOperatingIncome) * 100,    suffix: "NOI"),
            
            // Downside (adverse)
            Row(label: "GPI −10%",          deltaPct: ((gpiDown.netOperatingIncome - b.netOperatingIncome) / b.netOperatingIncome) * 100,     suffix: "NOI"),
            Row(label: "Vacancy +5pp",      deltaPct: ((vacancyUp.netOperatingIncome - b.netOperatingIncome) / b.netOperatingIncome) * 100,    suffix: "NOI"),
            Row(label: "OpEx +10%",         deltaPct: ((opexUp.netOperatingIncome - b.netOperatingIncome) / b.netOperatingIncome) * 100,       suffix: "NOI"),
            
            // Combined stress
            Row(label: "Combined Stress",   deltaPct: ((stress.netOperatingIncome - b.netOperatingIncome) / b.netOperatingIncome) * 100,       suffix: "NOI"),
        ]
    }

    var body: some View {
        sensitivityBlock(rows: rows)
    }

    private func sensitivityBlock(rows: [Row]) -> some View {
        let maxMag = max(rows.map { abs($0.deltaPct) }.max() ?? 1, 1)
        return TerminalBlock(command: "08 // SENSITIVITY_ANALYSIS", accentColor: accent, contentPadding: 0) {
            VStack(spacing: DesignTokens.gridRowSpacing) {
                ForEach(0..<rows.count, id: \.self) { index in
                    let row = rows[index]
                    let fillRatio = abs(row.deltaPct) / maxMag
                    let impactText = fmt(row.deltaPct, suffix: row.suffix)
                    let color = row.deltaPct < 0 ? DesignTokens.statusWarn : DesignTokens.statusGo
                    
                    SensitivityImpactRow(
                        label: row.label,
                        fillRatio: fillRatio,
                        impactText: impactText,
                        accent: accent,
                        impactColor: color
                    )
                }
            }
            .padding(DesignTokens.blockGutter)
        }
    }

    private func fmt(_ deltaPct: Double, suffix: String) -> String {
        let sign = deltaPct >= 0 ? "+" : "−"
        let absV = abs(deltaPct)
        return "\(sign)\(String(format: "%.1f", absV))% \(suffix)"
    }
}
