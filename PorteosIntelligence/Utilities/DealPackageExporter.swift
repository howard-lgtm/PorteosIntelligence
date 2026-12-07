import Foundation
import SwiftData
import CryptoKit
import UniformTypeIdentifiers

// MARK: - DealPackageExporter
//
// Exports one or more PropertyDeals as a secure `.porteos` package (ZIP with manifest + JSON + images).
// Package structure:
//   manifest.json          — schema version, checksums, metadata
//   deals/{uuid}.json      — full deal snapshot
//   media/{uuid}/{id}.jpg  — images
//
// Security:
//   - SHA-256 checksums for all files + package
//   - Schema version validation
//   - 100MB package size limit
//   - Sandboxed extraction on import

struct DealPackageExporter {
    
    // MARK: - Public API
    
    /// Exports deals as a `.porteos` package (ZIP archive).
    /// Returns the package data ready to write to disk.
    static func exportPackage(deals: [PropertyDeal]) throws -> Data {
        guard !deals.isEmpty else {
            throw ExportError.noDeals
        }
        
        // Create temp directory for package assembly
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("porteos-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }
        
        // Write deals and media
        var dealManifests: [[String: Any]] = []
        
        for deal in deals {
            let dealManifest = try writeDeal(deal, to: tempDir)
            dealManifests.append(dealManifest)
        }
        
        // Write manifest
        let manifest = createManifest(deals: dealManifests)
        let manifestData = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        try manifestData.write(to: tempDir.appendingPathComponent("manifest.json"))
        
        // Create ZIP
        let zipData = try createZip(from: tempDir)
        
        // Verify size limit (100 MB)
        guard zipData.count <= 100_000_000 else {
            throw ExportError.packageTooLarge(size: zipData.count)
        }
        
        return zipData
    }
    
    // MARK: - Private Helpers
    
    private static func writeDeal(_ deal: PropertyDeal, to baseDir: URL) throws -> [String: Any] {
        let dealDir = baseDir.appendingPathComponent("deals")
        let mediaDir = baseDir.appendingPathComponent("media").appendingPathComponent(deal.id.uuidString)
        
        try FileManager.default.createDirectory(at: dealDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: mediaDir, withIntermediateDirectories: true)
        
        // Write deal JSON
        let dealDict = createDealDict(deal)
        let dealData = try JSONSerialization.data(withJSONObject: dealDict, options: [.prettyPrinted, .sortedKeys])
        let dealFile = dealDir.appendingPathComponent("\(deal.id.uuidString).json")
        try dealData.write(to: dealFile)
        
        // Write images
        var imageManifests: [[String: Any]] = []
        for (index, image) in deal.images.enumerated() {
            let imageFile = mediaDir.appendingPathComponent("\(image.id.uuidString).jpg")
            let imageData = image.imageData
            try imageData.write(to: imageFile)
            
            imageManifests.append([
                "id": image.id.uuidString,
                "filename": "\(image.id.uuidString).jpg",
                "isHero": image.isHero,
                "order": index,
                "checksum": sha256(imageData)
            ])
        }
        
        // Return manifest entry
        return [
            "uuid": deal.id.uuidString,
            "name": deal.propertyName,
            "checksum": sha256(dealData),
            "images": imageManifests,
            "mediaChecksum": imageManifests.isEmpty ? "" : sha256(imageManifests.map { $0["checksum"] as? String ?? "" }.joined().data(using: .utf8) ?? Data())
        ]
    }
    
    private static func createDealDict(_ deal: PropertyDeal) -> [String: Any] {
        let iso = ISO8601DateFormatter()
        
        let dict: [String: Any] = [
            // Identity
            "id": deal.id.uuidString,
            "createdAt": iso.string(from: deal.createdAt),
            "updatedAt": iso.string(from: deal.updatedAt),
            
            // Base
            "propertyName": deal.propertyName,
            "address": deal.address,
            "propertyType": deal.propertyType,
            "totalArea": deal.totalArea,
            "landArea": deal.landArea,
            "locationCity": deal.locationCity,
            "locationCountry": deal.locationCountry,
            
            // GPS
            "latitude": deal.latitude as Any,
            "longitude": deal.longitude as Any,
            "geocodeStatus": deal.geocodeStatusRaw,
            "marketId": deal.marketId,
            
            // Regulatory
            "zoningClass": deal.zoningClass,
            "floorAreaRatio": deal.floorAreaRatio,
            "maxBuildingHeight": deal.maxBuildingHeight,
            "maxBedroomsOrUnits": deal.maxBedroomsOrUnits,
            "planningStatus": deal.planningStatus,
            "heritageOrListed": deal.heritageOrListed,
            "strLicenceStatus": deal.strLicenceStatus,
            
            // Financials
            "purchasePrice": deal.purchasePrice,
            "closingCosts": deal.closingCosts,
            "renovationBudget": deal.renovationBudget,
            "grossPotentialIncome": deal.grossPotentialIncome,
            "vacancyRate": deal.vacancyRate,
            "otherIncome": deal.otherIncome,
            "operatingExpenses": deal.operatingExpenses,
            "loanAmount": deal.loanAmount,
            "interestRate": deal.interestRate,
            "amortizationMonths": deal.amortizationMonths,
            "exitCapRate": deal.exitCapRate,
            
            // OpEx Breakdown
            "opexPropertyManagement": deal.opexPropertyManagement,
            "opexPropertyTax": deal.opexPropertyTax,
            "opexInsurance": deal.opexInsurance,
            "opexUtilities": deal.opexUtilities,
            "opexMaintenance": deal.opexMaintenance,
            "opexCapitalReserves": deal.opexCapitalReserves,
            
            // Hospitality
            "hospitalityRoomCount": deal.hospitalityRoomCount,
            "hospitalityADR": deal.hospitalityADR,
            "hospitalityOccupancyRate": deal.hospitalityOccupancyRate,
            "hospitalityFBRevenue": deal.hospitalityFBRevenue,
            "hospitalitySpaRevenue": deal.hospitalitySpaRevenue,
            "hospitalityMeetingRevenue": deal.hospitalityMeetingRevenue,
            "hospitalityOtherRevenue": deal.hospitalityOtherRevenue,
            "hospitalityOpExRatio": deal.hospitalityOpExRatio,
            "hospitalityDirectBookingPct": deal.hospitalityDirectBookingPct,
            "hospitalityOTABookingPct": deal.hospitalityOTABookingPct,
            "hospitalityDistributionCost": deal.hospitalityDistributionCost,
            
            // Circular
            "circularTotalConstructionCost": deal.circularTotalConstructionCost,
            "circularRepurposedMaterialCost": deal.circularRepurposedMaterialCost,
            "circularCO2Embodied": deal.circularCO2Embodied,
            "circularKgMaterialsUsed": deal.circularKgMaterialsUsed,
            "circularKgMaterialsReturned": deal.circularKgMaterialsReturned,
            "circularKgMaterialsDisposed": deal.circularKgMaterialsDisposed,
            "circularRecycledContentPct": deal.circularRecycledContentPct,
            "circularRenewableContentPct": deal.circularRenewableContentPct,
            "circularWasteGenerated": deal.circularWasteGenerated,
            "circularOperationalCarbon": deal.circularOperationalCarbon,
            "circularBuildingAreaM2": deal.circularBuildingAreaM2,
            "circularWaterRecyclingRate": deal.circularWaterRecyclingRate,
            
            // Design
            "designGFA": deal.designGFA,
            "designNIA": deal.designNIA,
            "designCirculationPct": deal.designCirculationPct,
            "designSpaceUtilization": deal.designSpaceUtilization,
            "designDaylighting": deal.designDaylighting,
            "designCO2ppm": deal.designCO2ppm,
            "designACH": deal.designACH,
            "designThermalComfort": deal.designThermalComfort,
            "designAcousticComfort": deal.designAcousticComfort,
            "designBiophilicCount": deal.designBiophilicCount,
            "designGreenWallM2": deal.designGreenWallM2,
            "designViewsToNaturePct": deal.designViewsToNaturePct,
            "designNaturalMaterialsPct": deal.designNaturalMaterialsPct,
            "designMovablePartitionPct": deal.designMovablePartitionPct,
            "designMultiUseSpaces": deal.designMultiUseSpaces,
            "designAdaptabilityScore": deal.designAdaptabilityScore,
            
            // Profile Weights
            "weightRealEstate": deal.weightRealEstate,
            "weightHospitality": deal.weightHospitality,
            "weightDesign": deal.weightDesign,
            "weightCircular": deal.weightCircular,
            
            // Score & Metadata
            "porteosScore": deal.porteosScore as Any,
            "notes": deal.notes,
            "tags": deal.tags,
            "isFavorite": deal.isFavorite,
            "status": deal.status.rawValue,
            "aiAnalysisText": deal.aiAnalysisText as Any,
            
            // Comparables
            "comparablesData": deal.comparablesData?.base64EncodedString() as Any
        ]
        
        return dict
    }
    
    private static func createManifest(deals: [[String: Any]]) -> [String: Any] {
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        let deviceName = Host.current().localizedName ?? "Unknown"
        
        return [
            "format": "porteos-deal-package",
            "schemaVersion": 1,
            "appVersion": "\(appVersion) (\(buildNumber))",
            "exportedAt": ISO8601DateFormatter().string(from: Date()),
            "exportedBy": deviceName,
            "dealCount": deals.count,
            "deals": deals
        ]
    }
    
    private static func createZip(from directory: URL) throws -> Data {
        let zipPath = directory.deletingLastPathComponent().appendingPathComponent("\(directory.lastPathComponent).zip")
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-r", "-q", zipPath.path, "."]
        process.currentDirectoryURL = directory
        
        try process.run()
        process.waitUntilExit()
        
        guard process.terminationStatus == 0 else {
            throw ExportError.zipFailed
        }
        
        let zipData = try Data(contentsOf: zipPath)
        try? FileManager.default.removeItem(at: zipPath)
        
        return zipData
    }
    
    private static func sha256(_ data: Data) -> String {
        let hash = SHA256.hash(data: data)
        return hash.compactMap { String(format: "%02x", $0) }.joined()
    }
    
    // MARK: - Errors
    
    enum ExportError: LocalizedError {
        case noDeals
        case packageTooLarge(size: Int)
        case zipFailed
        
        var errorDescription: String? {
            switch self {
            case .noDeals:
                return "No deals selected for export"
            case .packageTooLarge(let size):
                return "Package too large (\(size / 1_000_000) MB). Maximum is 100 MB."
            case .zipFailed:
                return "Failed to create package archive"
            }
        }
    }
}
