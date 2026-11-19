import SwiftUI

// MARK: - ExitScenarioComparison
// Multi-exit scenario comparison showing returns at 3, 5, 7, and 10 year holds
// Terminal aesthetic with side-by-side comparison

struct ExitScenarioComparison: View {
    
    let scenarios: [RealEstateCalculator.ExitScenario]
    let currencyCode: String
    let accentColor: Color
    
    private let tp1 = DesignTokens.textPrimary
    private let tp2 = DesignTokens.textSecondary
    private let tp3 = DesignTokens.textDim
    private let border = DesignTokens.dividerStructural
    
    // Find best IRR to highlight optimal hold period
    private var bestIRRIndex: Int {
        scenarios.enumerated().max(by: { $0.element.irr < $1.element.irr })?.offset ?? 1
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header row with hold periods
            headerRow
            
            TerminalStructuralDivider()
            
            // Metrics rows
            metricRow(label: "EXIT VALUE", values: scenarios.map { $0.exitValue }, formatter: formatCurrency)
            metricDivider()
            metricRow(label: "LOAN BALANCE", values: scenarios.map { $0.loanBalance }, formatter: formatCurrency)
            metricDivider()
            metricRow(label: "EQUITY @ EXIT", values: scenarios.map { $0.equityAtExit }, formatter: formatCurrency, highlight: true)
            metricDivider()
            metricRow(label: "TOTAL CASH FLOW", values: scenarios.map { $0.totalCashFlow }, formatter: formatCurrency)
            metricDivider()
            metricRow(label: "EQUITY MULTIPLE", values: scenarios.map { $0.equityMultiple }, formatter: formatMultiple)
            metricDivider()
            metricRow(label: "IRR", values: scenarios.map { $0.irr }, formatter: formatPercent, highlightBest: true)
        }
    }
    
    private var headerRow: some View {
        HStack(spacing: 0) {
            Text("HOLD PERIOD")
                .porteosMeta()
                .foregroundStyle(tp3)
                .frame(width: 140, alignment: .leading)
            
            ForEach(scenarios.indices, id: \.self) { index in
                Text("\(scenarios[index].holdPeriodYears) YR")
                    .porteosMeta()
                    .foregroundStyle(index == bestIRRIndex ? accentColor : tp3)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(DesignTokens.surfacePanel.opacity(0.3))
    }
    
    private func metricRow(
        label: String,
        values: [Double],
        formatter: @escaping (Double) -> String,
        highlight: Bool = false,
        highlightBest: Bool = false
    ) -> some View {
        HStack(spacing: 0) {
            Text(label)
                .porteosRowLabel()
                .foregroundStyle(tp2)
                .frame(width: 140, alignment: .leading)
            
            ForEach(0..<values.count, id: \.self) { index in
                let value = values[index]
                let isBest = highlightBest && index == bestIRRIndex
                let formattedValue = formatter(value)
                
                Text(formattedValue)
                    .porteosRowValue()
                    .foregroundStyle(isBest ? accentColor : (highlight ? tp1 : tp2))
                    .fontWeight(isBest ? .medium : .regular)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
    
    private func metricDivider() -> some View {
        Divider()
            .background(border.opacity(0.2))
    }
    
    private func formatCurrency(_ value: Double) -> String {
        if value == 0 { return "—" }
        let absValue = abs(value)
        let sign = value < 0 ? "-" : ""
        
        if absValue >= 1_000_000 {
            return "\(sign)\(formatMoney(absValue / 1_000_000, decimals: 2))M"
        } else if absValue >= 1000 {
            return "\(sign)\(formatMoney(absValue / 1000, decimals: 1))K"
        } else {
            return "\(sign)\(formatMoney(absValue, decimals: 0))"
        }
    }
    
    private func formatMoney(_ value: Double, decimals: Int) -> String {
        value.formatted(.number.precision(.fractionLength(decimals)))
    }
    
    private func formatMultiple(_ value: Double) -> String {
        if value == 0 { return "—" }
        return "\(value.formatted(.number.precision(.fractionLength(2))))x"
    }
    
    private func formatPercent(_ value: Double) -> String {
        if value == 0 { return "—" }
        return "\(value.formatted(.number.precision(.fractionLength(1))))%"
    }
}

// MARK: - Preview
#Preview {
    let sampleInputs = RealEstateCalculator.FullInputs(
        grossPotentialIncome: 1_000_000,
        vacancyRate: 5,
        otherIncome: 50_000,
        operatingExpenses: 400_000,
        opexPropertyManagement: 0,
        opexPropertyTax: 0,
        opexInsurance: 0,
        opexUtilities: 0,
        opexMaintenance: 0,
        opexCapitalReserves: 0,
        purchasePrice: 10_000_000,
        closingCosts: 300_000,
        renovationBudget: 500_000,
        loanAmount: 7_000_000,
        interestRate: 4.5,
        amortizationMonths: 360,
        exitCapRate: 6.5
    )
    
    let sampleScenarios = RealEstateCalculator.exitScenarios(
        inputs: sampleInputs,
        noiGrowthRate: 0.02
    )
    
    ExitScenarioComparison(
        scenarios: sampleScenarios,
        currencyCode: "EUR",
        accentColor: ProfileType.realEstate.accentColor
    )
    .frame(width: 660)
    .padding()
    .background(DesignTokens.canvasBase)
}
