import Foundation
import SwiftData
import CryptoKit

// MARK: - DealPackageImporter
//
// Imports `.porteos` packages with validation:
//   - Schema version check
//   - SHA-256 checksum verification
//   - File size limits (100MB package, 10MB JSON, 20MB images)
//   - Sandboxed extraction
//   - UUID collision detection (skip/replace)

struct DealPackageImporter {
    
    // MARK: - Public API
    
    /// Imports a `.porteos` package. Returns result with counts and any errors.
    static func importPackage(
        _ packageData: Data,
        replaceExisting: Bool = false,
        context: ModelContext
    ) throws -> ImportResult {
        // 1. Size check
        guard packageData.count <= 100_000_000 else {
            throw ImportError.packageTooLarge(size: packageData.count)
        }
        
        // 2. Extract to temp directory
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("porteos-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }
        
        try extractZip(packageData, to: tempDir)
        
        // 3. Read and validate manifest
        let manifest = try readManifest(from: tempDir)
        try validateManifest(manifest)
        
        // 4. Import deals
        var imported = 0
        var skipped = 0
        var replaced = 0
        var errors: [String] = []
        
        guard let dealsArray = manifest["deals"] as? [[String: Any]] else {
            throw ImportError.invalidManifest(reason: "Missing 'deals' array")
        }
        
        for dealManifest in dealsArray {
            do {
                let result = try importDeal(
                    dealManifest,
                    from: tempDir,
                    replaceExisting: replaceExisting,
                    context: context
                )
                
                switch result {
                case .imported:
                    imported += 1
                case .replaced:
                    replaced += 1
                case .skipped:
                    skipped += 1
                }
            } catch {
                let name = dealManifest["name"] as? String ?? "Unknown"
                errors.append("\(name): \(error.localizedDescription)")
            }
        }
        
        // Save context
        try context.save()
        
        return ImportResult(
            imported: imported,
            skipped: skipped,
            replaced: replaced,
            errors: errors
        )
    }
    
    // MARK: - Private Helpers
    
    private static func extractZip(_ data: Data, to directory: URL) throws {
        let zipPath = directory.deletingLastPathComponent().appendingPathComponent("\(directory.lastPathComponent).zip")
        try data.write(to: zipPath)
        
        defer {
            try? FileManager.default.removeItem(at: zipPath)
        }
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-q", "-o", zipPath.path, "-d", directory.path]
        
        try process.run()
        process.waitUntilExit()
        
        guard process.terminationStatus == 0 else {
            throw ImportError.extractionFailed
        }
    }
    
    private static func readManifest(from directory: URL) throws -> [String: Any] {
        let manifestPath = directory.appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: manifestPath.path) else {
            throw ImportError.manifestMissing
        }
        
        let data = try Data(contentsOf: manifestPath)
        guard let manifest = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ImportError.invalidManifest(reason: "Not a valid JSON object")
        }
        
        return manifest
    }
    
    private static func validateManifest(_ manifest: [String: Any]) throws {
        // Check format
        guard let format = manifest["format"] as? String,
              format == "porteos-deal-package" else {
            throw ImportError.invalidManifest(reason: "Unknown format")
        }
        
        // Check schema version
        guard let schemaVersion = manifest["schemaVersion"] as? Int else {
            throw ImportError.invalidManifest(reason: "Missing schema version")
        }
        
        let currentSchemaVersion = 1
        guard schemaVersion <= currentSchemaVersion else {
            let appVersion = manifest["appVersion"] as? String ?? "unknown"
            throw ImportError.incompatibleVersion(
                packageVersion: schemaVersion,
                appVersion: currentSchemaVersion,
                createdBy: appVersion
            )
        }
        
        // Check deals array
        guard manifest["deals"] is [[String: Any]] else {
            throw ImportError.invalidManifest(reason: "Missing or invalid 'deals' array")
        }
    }
    
    private static func importDeal(
        _ dealManifest: [String: Any],
        from baseDir: URL,
        replaceExisting: Bool,
        context: ModelContext
    ) throws -> ImportAction {
        guard let uuidString = dealManifest["uuid"] as? String,
              let uuid = UUID(uuidString: uuidString) else {
            throw ImportError.invalidDealData(reason: "Missing or invalid UUID")
        }
        
        // Check for existing deal
        let descriptor = FetchDescriptor<PropertyDeal>(
            predicate: #Predicate { $0.id == uuid }
        )
        let existing = try? context.fetch(descriptor).first
        
        if let existingDeal = existing {
            if replaceExisting {
                // Delete existing deal (cascade deletes images)
                context.delete(existingDeal)
            } else {
                return .skipped
            }
        }
        
        // Read deal JSON
        let dealPath = baseDir.appendingPathComponent("deals/\(uuidString).json")
        guard FileManager.default.fileExists(atPath: dealPath.path) else {
            throw ImportError.dealFileMissing(uuid: uuidString)
        }
        
        let dealData = try Data(contentsOf: dealPath)
        
        // Size check (10MB per deal JSON)
        guard dealData.count <= 10_000_000 else {
            throw ImportError.dealFileTooLarge(uuid: uuidString, size: dealData.count)
        }
        
        // Verify checksum
        if let expectedChecksum = dealManifest["checksum"] as? String {
            let actualChecksum = sha256(dealData)
            guard actualChecksum == expectedChecksum else {
                throw ImportError.checksumMismatch(uuid: uuidString)
            }
        }
        
        // Parse deal JSON
        guard let dealDict = try JSONSerialization.jsonObject(with: dealData) as? [String: Any] else {
            throw ImportError.invalidDealData(reason: "Not a valid JSON object")
        }
        
        // Create deal
        let deal = try createDeal(from: dealDict, context: context)
        
        // Import images
        if let images = dealManifest["images"] as? [[String: Any]] {
            try importImages(images, for: deal, from: baseDir, context: context)
        }
        
        return existing != nil ? .replaced : .imported
    }
    
    private static func createDeal(from dict: [String: Any], context: ModelContext) throws -> PropertyDeal {
        let iso = ISO8601DateFormatter()
        
        guard let idString = dict["id"] as? String,
              let id = UUID(uuidString: idString) else {
            throw ImportError.invalidDealData(reason: "Missing or invalid id")
        }
        
        // Parse dates
        let createdAt: Date
        if let createdString = dict["createdAt"] as? String,
           let date = iso.date(from: createdString) {
            createdAt = date
        } else {
            createdAt = Date()
        }
        
        let updatedAt: Date
        if let updatedString = dict["updatedAt"] as? String,
           let date = iso.date(from: updatedString) {
            updatedAt = date
        } else {
            updatedAt = Date()
        }
        
        // Create deal with all fields
        let deal = PropertyDeal(
            id: id,
            createdAt: createdAt,
            updatedAt: updatedAt,
            propertyName: dict["propertyName"] as? String ?? "",
            address: dict["address"] as? String ?? "",
            propertyType: dict["propertyType"] as? String ?? "",
            totalArea: dict["totalArea"] as? Double ?? 0,
            landArea: dict["landArea"] as? Double ?? 0,
            locationCity: dict["locationCity"] as? String ?? "",
            locationCountry: dict["locationCountry"] as? String ?? "",
            latitude: dict["latitude"] as? Double,
            longitude: dict["longitude"] as? Double,
            geocodeStatusRaw: dict["geocodeStatus"] as? String ?? GeocodeStatus.none.rawValue,
            marketId: dict["marketId"] as? String ?? "",
            zoningClass: dict["zoningClass"] as? String ?? "",
            floorAreaRatio: dict["floorAreaRatio"] as? Double ?? 0,
            maxBuildingHeight: dict["maxBuildingHeight"] as? Double ?? 0,
            maxBedroomsOrUnits: dict["maxBedroomsOrUnits"] as? Int ?? 0,
            planningStatus: dict["planningStatus"] as? String ?? "unknown",
            heritageOrListed: dict["heritageOrListed"] as? Bool ?? false,
            strLicenceStatus: dict["strLicenceStatus"] as? String ?? "unknown",
            purchasePrice: dict["purchasePrice"] as? Double ?? 0,
            closingCosts: dict["closingCosts"] as? Double ?? 0,
            renovationBudget: dict["renovationBudget"] as? Double ?? 0,
            grossPotentialIncome: dict["grossPotentialIncome"] as? Double ?? 0,
            vacancyRate: dict["vacancyRate"] as? Double ?? 0,
            otherIncome: dict["otherIncome"] as? Double ?? 0,
            operatingExpenses: dict["operatingExpenses"] as? Double ?? 0,
            loanAmount: dict["loanAmount"] as? Double ?? 0,
            interestRate: dict["interestRate"] as? Double ?? 0,
            amortizationMonths: dict["amortizationMonths"] as? Int ?? 360,
            exitCapRate: dict["exitCapRate"] as? Double ?? 0,
            opexPropertyManagement: dict["opexPropertyManagement"] as? Double ?? 0,
            opexPropertyTax: dict["opexPropertyTax"] as? Double ?? 0,
            opexInsurance: dict["opexInsurance"] as? Double ?? 0,
            opexUtilities: dict["opexUtilities"] as? Double ?? 0,
            opexMaintenance: dict["opexMaintenance"] as? Double ?? 0,
            opexCapitalReserves: dict["opexCapitalReserves"] as? Double ?? 0,
            hospitalityRoomCount: dict["hospitalityRoomCount"] as? Int ?? 0,
            hospitalityADR: dict["hospitalityADR"] as? Double ?? 0,
            hospitalityOccupancyRate: dict["hospitalityOccupancyRate"] as? Double ?? 0,
            hospitalityFBRevenue: dict["hospitalityFBRevenue"] as? Double ?? 0,
            hospitalitySpaRevenue: dict["hospitalitySpaRevenue"] as? Double ?? 0,
            hospitalityMeetingRevenue: dict["hospitalityMeetingRevenue"] as? Double ?? 0,
            hospitalityOtherRevenue: dict["hospitalityOtherRevenue"] as? Double ?? 0,
            hospitalityOpExRatio: dict["hospitalityOpExRatio"] as? Double ?? 0,
            hospitalityDirectBookingPct: dict["hospitalityDirectBookingPct"] as? Double ?? 0,
            hospitalityOTABookingPct: dict["hospitalityOTABookingPct"] as? Double ?? 0,
            hospitalityDistributionCost: dict["hospitalityDistributionCost"] as? Double ?? 0,
            circularTotalConstructionCost: dict["circularTotalConstructionCost"] as? Double ?? 0,
            circularRepurposedMaterialCost: dict["circularRepurposedMaterialCost"] as? Double ?? 0,
            circularCO2Embodied: dict["circularCO2Embodied"] as? Double ?? 0,
            circularKgMaterialsUsed: dict["circularKgMaterialsUsed"] as? Double ?? 0,
            circularKgMaterialsReturned: dict["circularKgMaterialsReturned"] as? Double ?? 0,
            circularKgMaterialsDisposed: dict["circularKgMaterialsDisposed"] as? Double ?? 0,
            circularRecycledContentPct: dict["circularRecycledContentPct"] as? Double ?? 0,
            circularRenewableContentPct: dict["circularRenewableContentPct"] as? Double ?? 0,
            circularWasteGenerated: dict["circularWasteGenerated"] as? Double ?? 0,
            circularOperationalCarbon: dict["circularOperationalCarbon"] as? Double ?? 0,
            circularBuildingAreaM2: dict["circularBuildingAreaM2"] as? Double ?? 0,
            circularWaterRecyclingRate: dict["circularWaterRecyclingRate"] as? Double ?? 0,
            designGFA: dict["designGFA"] as? Double ?? 0,
            designNIA: dict["designNIA"] as? Double ?? 0,
            designCirculationPct: dict["designCirculationPct"] as? Double ?? 0,
            designSpaceUtilization: dict["designSpaceUtilization"] as? Double ?? 0,
            designDaylighting: dict["designDaylighting"] as? Double ?? 0,
            designCO2ppm: dict["designCO2ppm"] as? Double ?? 0,
            designACH: dict["designACH"] as? Double ?? 0,
            designThermalComfort: dict["designThermalComfort"] as? Double ?? 0,
            designAcousticComfort: dict["designAcousticComfort"] as? Double ?? 0,
            designBiophilicCount: dict["designBiophilicCount"] as? Int ?? 0,
            designGreenWallM2: dict["designGreenWallM2"] as? Double ?? 0,
            designViewsToNaturePct: dict["designViewsToNaturePct"] as? Double ?? 0,
            designNaturalMaterialsPct: dict["designNaturalMaterialsPct"] as? Double ?? 0,
            designMovablePartitionPct: dict["designMovablePartitionPct"] as? Double ?? 0,
            designMultiUseSpaces: dict["designMultiUseSpaces"] as? Int ?? 0,
            designAdaptabilityScore: dict["designAdaptabilityScore"] as? Double ?? 0,
            weightRealEstate: dict["weightRealEstate"] as? Double ?? 0.4,
            weightHospitality: dict["weightHospitality"] as? Double ?? 0.2,
            weightDesign: dict["weightDesign"] as? Double ?? 0.2,
            weightCircular: dict["weightCircular"] as? Double ?? 0.2,
            porteosScore: dict["porteosScore"] as? Double,
            notes: dict["notes"] as? String ?? "",
            tags: dict["tags"] as? [String] ?? [],
            isFavorite: dict["isFavorite"] as? Bool ?? false,
            status: DealStatus(rawValue: dict["status"] as? String ?? "pipeline") ?? .pipeline,
            aiAnalysisText: dict["aiAnalysisText"] as? String
        )
        
        // Comparables
        if let comparablesBase64 = dict["comparablesData"] as? String,
           let comparablesData = Data(base64Encoded: comparablesBase64) {
            deal.comparablesData = comparablesData
        }
        
        context.insert(deal)
        return deal
    }
    
    private static func importImages(
        _ images: [[String: Any]],
        for deal: PropertyDeal,
        from baseDir: URL,
        context: ModelContext
    ) throws {
        for imageManifest in images {
            guard let idString = imageManifest["id"] as? String,
                  let imageId = UUID(uuidString: idString),
                  let filename = imageManifest["filename"] as? String else {
                continue
            }
            
            let imagePath = baseDir.appendingPathComponent("media/\(deal.id.uuidString)/\(filename)")
            guard FileManager.default.fileExists(atPath: imagePath.path) else {
                continue
            }
            
            let imageData = try Data(contentsOf: imagePath)
            
            // Size check (20MB per image)
            guard imageData.count <= 20_000_000 else {
                throw ImportError.imageFileTooLarge(id: idString, size: imageData.count)
            }
            
            // Verify checksum
            if let expectedChecksum = imageManifest["checksum"] as? String {
                let actualChecksum = sha256(imageData)
                guard actualChecksum == expectedChecksum else {
                    throw ImportError.checksumMismatch(uuid: idString)
                }
            }
            
            let image = DealImage(
                id: imageId,
                imageData: imageData,
                thumbnailData: Data(), // Will be regenerated
                isHero: imageManifest["isHero"] as? Bool ?? false
            )
            
            deal.images.append(image)
        }
    }
    
    private static func sha256(_ data: Data) -> String {
        let hash = SHA256.hash(data: data)
        return hash.compactMap { String(format: "%02x", $0) }.joined()
    }
    
    // MARK: - Result Types
    
    struct ImportResult {
        let imported: Int
        let skipped: Int
        let replaced: Int
        let errors: [String]
        
        var summary: String {
            var parts: [String] = []
            if imported > 0 { parts.append("\(imported) imported") }
            if replaced > 0 { parts.append("\(replaced) replaced") }
            if skipped > 0 { parts.append("\(skipped) skipped") }
            if !errors.isEmpty { parts.append("\(errors.count) failed") }
            return parts.isEmpty ? "No changes" : parts.joined(separator: ", ")
        }
    }
    
    enum ImportAction {
        case imported
        case replaced
        case skipped
    }
    
    // MARK: - Errors
    
    enum ImportError: LocalizedError {
        case packageTooLarge(size: Int)
        case extractionFailed
        case manifestMissing
        case invalidManifest(reason: String)
        case incompatibleVersion(packageVersion: Int, appVersion: Int, createdBy: String)
        case dealFileMissing(uuid: String)
        case dealFileTooLarge(uuid: String, size: Int)
        case imageFileTooLarge(id: String, size: Int)
        case checksumMismatch(uuid: String)
        case invalidDealData(reason: String)
        
        var errorDescription: String? {
            switch self {
            case .packageTooLarge(let size):
                return "Package too large (\(size / 1_000_000) MB). Maximum is 100 MB."
            case .extractionFailed:
                return "Failed to extract package"
            case .manifestMissing:
                return "Package is corrupt (manifest.json missing)"
            case .invalidManifest(let reason):
                return "Invalid manifest: \(reason)"
            case .incompatibleVersion(let pkg, let app, let creator):
                return "Package was created by \(creator) (schema v\(pkg)) but this app only supports v\(app). Please update Porteos Intelligence."
            case .dealFileMissing(let uuid):
                return "Deal file missing: \(uuid)"
            case .dealFileTooLarge(let uuid, let size):
                return "Deal file too large (\(size / 1_000_000) MB): \(uuid)"
            case .imageFileTooLarge(let id, let size):
                return "Image file too large (\(size / 1_000_000) MB): \(id)"
            case .checksumMismatch(let uuid):
                return "Package tampered (checksum mismatch): \(uuid)"
            case .invalidDealData(let reason):
                return "Invalid deal data: \(reason)"
            }
        }
    }
}
