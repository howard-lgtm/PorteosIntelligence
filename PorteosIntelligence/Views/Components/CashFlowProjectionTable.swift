import SwiftUI

// MARK: - CashFlowProjectionTable
// 10-year cash flow projection table for Real Estate Dashboard
// Terminal aesthetic with monospaced columns

struct CashFlowProjectionTable: View {
    
    let projections: [RealEstateCalculator.YearlyProjection]
    let currencyCode: String
    let accentColor: Color
    
    private let tp1 = DesignTokens.textPrimary
    private let tp2 = DesignTokens.textSecondary
    private let tp3 = DesignTokens.textDim
    private let border = DesignTokens.dividerStructural
    
    var body: some View {
        VStack(spacing: 0) {
            // Header row
            headerRow
            
            TerminalStructuralDivider()
            
            // Data rows
            ForEach(0..<projections.count, id: \.self) { index in
                let projection = projections[index]
                let isLast = index == projections.count - 1
                
                dataRow(projection: projection, isLastRow: isLast)
                
                if !isLast {
                    Divider()
                        .background(border.opacity(0.3))
                }
            }
        }
    }
    
    private var headerRow: some View {
        HStack(spacing: 0) {
            headerCell("YR", width: 40, alignment: .leading)
            headerCell("NOI", width: 100, alignment: .trailing)
            headerCell("DEBT SVC", width: 100, alignment: .trailing)
            headerCell("CF (TAX)", width: 100, alignment: .trailing)
            headerCell("LOAN BAL", width: 110, alignment: .trailing)
            headerCell("CUM. CF", width: 100, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(DesignTokens.surfacePanel.opacity(0.3))
    }
    
    private func headerCell(_ text: String, width: CGFloat, alignment: Alignment) -> some View {
        Text(text)
            .porteosMeta()
            .foregroundStyle(tp3)
            .frame(width: width, alignment: alignment)
    }
    
    private func dataRow(projection: RealEstateCalculator.YearlyProjection, isLastRow: Bool) -> some View {
        HStack(spacing: 0) {
            // Year
            Text("\(projection.year)")
                .porteosRowValue()
                .foregroundStyle(isLastRow ? accentColor : tp2)
                .frame(width: 40, alignment: .leading)
            
            // NOI
            Text(formatCurrency(projection.noi))
                .porteosRowValue()
                .foregroundStyle(tp1)
                .frame(width: 100, alignment: .trailing)
            
            // Debt Service
            Text(formatCurrency(projection.debtService))
                .porteosRowValue()
                .foregroundStyle(tp2)
                .frame(width: 100, alignment: .trailing)
            
            // Cash Flow After Tax
            Text(formatCurrency(projection.cashFlowAfterTax))
                .porteosRowValue()
                .foregroundStyle(cashFlowColor(projection.cashFlowAfterTax))
                .frame(width: 100, alignment: .trailing)
            
            // Loan Balance
            Text(formatCurrency(projection.loanBalance))
                .porteosRowValue()
                .foregroundStyle(tp3)
                .frame(width: 110, alignment: .trailing)
            
            // Cumulative Cash Flow
            Text(formatCurrency(projection.cumulativeCashFlow))
                .porteosRowValue()
                .foregroundStyle(cumulativeColor(projection.cumulativeCashFlow))
                .fontWeight(isLastRow ? .medium : .regular)
                .frame(width: 100, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isLastRow ? accentColor.opacity(0.05) : Color.clear)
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
    
    private func cashFlowColor(_ cf: Double) -> Color {
        if cf < 0 { return DesignTokens.statusCritical }
        if cf > 0 { return DesignTokens.statusGo }
        return tp2
    }
    
    private func cumulativeColor(_ cumCF: Double) -> Color {
        if cumCF < 0 { return DesignTokens.statusCritical }
        if cumCF > 0 { return accentColor }
        return tp2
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
        exitCapRate: 0
    )
    
    let sampleProjections = RealEstateCalculator.tenYearProjection(
        inputs: sampleInputs,
        noiGrowthRate: 0.02
    )
    
    CashFlowProjectionTable(
        projections: sampleProjections,
        currencyCode: "EUR",
        accentColor: ProfileType.realEstate.accentColor
    )
    .frame(width: 660)
    .padding()
    .background(DesignTokens.canvasBase)
}
