import Foundation

/// Geographic regions for game servers.
///
/// Regions follow cloud provider naming conventions (AWS-style).
/// Used for server filtering and latency estimation.
public enum GameRegion: String, Sendable, Codable, CaseIterable, Hashable {
    // North America
    case usWest1 = "us-west-1"
    case usWest2 = "us-west-2"
    case usEast1 = "us-east-1"
    case usEast2 = "us-east-2"
    case caCentral1 = "ca-central-1"

    // Europe
    case euWest1 = "eu-west-1"
    case euWest2 = "eu-west-2"
    case euCentral1 = "eu-central-1"
    case euNorth1 = "eu-north-1"

    // Asia Pacific
    case apNortheast1 = "ap-northeast-1"  // Tokyo
    case apNortheast2 = "ap-northeast-2"  // Seoul
    case apSoutheast1 = "ap-southeast-1"  // Singapore
    case apSoutheast2 = "ap-southeast-2"  // Sydney
    case apSouth1 = "ap-south-1"          // Mumbai

    // South America
    case saEast1 = "sa-east-1"  // Sao Paulo

    // Middle East
    case meWest1 = "me-west-1"  // UAE

    // Africa
    case afSouth1 = "af-south-1"  // Cape Town

    /// Human-readable display name for the region.
    public var displayName: String {
        switch self {
        case .usWest1: return "US West (N. California)"
        case .usWest2: return "US West (Oregon)"
        case .usEast1: return "US East (N. Virginia)"
        case .usEast2: return "US East (Ohio)"
        case .caCentral1: return "Canada (Montreal)"
        case .euWest1: return "EU West (Ireland)"
        case .euWest2: return "EU West (London)"
        case .euCentral1: return "EU Central (Frankfurt)"
        case .euNorth1: return "EU North (Stockholm)"
        case .apNortheast1: return "Asia Pacific (Tokyo)"
        case .apNortheast2: return "Asia Pacific (Seoul)"
        case .apSoutheast1: return "Asia Pacific (Singapore)"
        case .apSoutheast2: return "Asia Pacific (Sydney)"
        case .apSouth1: return "Asia Pacific (Mumbai)"
        case .saEast1: return "South America (Sao Paulo)"
        case .meWest1: return "Middle East (UAE)"
        case .afSouth1: return "Africa (Cape Town)"
        }
    }

    /// Short display name for compact UI.
    public var shortName: String {
        switch self {
        case .usWest1, .usWest2: return "US West"
        case .usEast1, .usEast2: return "US East"
        case .caCentral1: return "Canada"
        case .euWest1, .euWest2: return "EU West"
        case .euCentral1: return "EU Central"
        case .euNorth1: return "EU North"
        case .apNortheast1: return "Tokyo"
        case .apNortheast2: return "Seoul"
        case .apSoutheast1: return "Singapore"
        case .apSoutheast2: return "Sydney"
        case .apSouth1: return "Mumbai"
        case .saEast1: return "Sao Paulo"
        case .meWest1: return "UAE"
        case .afSouth1: return "Cape Town"
        }
    }

    /// Continent grouping for the region.
    public var continent: Continent {
        switch self {
        case .usWest1, .usWest2, .usEast1, .usEast2, .caCentral1:
            return .northAmerica
        case .euWest1, .euWest2, .euCentral1, .euNorth1:
            return .europe
        case .apNortheast1, .apNortheast2, .apSoutheast1, .apSoutheast2, .apSouth1:
            return .asiaPacific
        case .saEast1:
            return .southAmerica
        case .meWest1:
            return .middleEast
        case .afSouth1:
            return .africa
        }
    }

    /// Continent groupings.
    public enum Continent: String, Sendable, Codable, CaseIterable {
        case northAmerica = "North America"
        case southAmerica = "South America"
        case europe = "Europe"
        case asiaPacific = "Asia Pacific"
        case middleEast = "Middle East"
        case africa = "Africa"

        /// Regions in this continent.
        public var regions: [GameRegion] {
            GameRegion.allCases.filter { $0.continent == self }
        }
    }

    /// Create from raw region string.
    public init?(string: String) {
        self.init(rawValue: string)
    }

    /// All regions in a continent.
    public static func regions(in continent: Continent) -> [GameRegion] {
        allCases.filter { $0.continent == continent }
    }
}

// MARK: - Region Filtering

/// Filter for server regions.
public struct RegionFilter: Sendable, Equatable {
    /// Selected regions to include. Empty means all regions.
    public var regions: Set<GameRegion>

    /// Whether to include unspecified regions.
    public var includeUnknown: Bool

    /// Create a filter with specific regions.
    public init(regions: Set<GameRegion> = [], includeUnknown: Bool = true) {
        self.regions = regions
        self.includeUnknown = includeUnknown
    }

    /// Filter allowing all regions.
    public static let all = RegionFilter(regions: [], includeUnknown: true)

    /// Whether the filter matches a region string.
    public func matches(_ regionString: String?) -> Bool {
        guard let regionString = regionString else {
            return includeUnknown
        }

        guard let region = GameRegion(string: regionString) else {
            return includeUnknown
        }

        // Empty regions set means all regions match
        if regions.isEmpty {
            return true
        }

        return regions.contains(region)
    }

    /// Whether the filter matches a region.
    public func matches(_ region: GameRegion?) -> Bool {
        guard let region = region else {
            return includeUnknown
        }

        if regions.isEmpty {
            return true
        }

        return regions.contains(region)
    }

    /// Add a region to the filter.
    public mutating func add(_ region: GameRegion) {
        regions.insert(region)
    }

    /// Remove a region from the filter.
    public mutating func remove(_ region: GameRegion) {
        regions.remove(region)
    }

    /// Toggle a region in the filter.
    public mutating func toggle(_ region: GameRegion) {
        if regions.contains(region) {
            regions.remove(region)
        } else {
            regions.insert(region)
        }
    }

    /// Clear all region selections.
    public mutating func clear() {
        regions.removeAll()
    }

    /// Add all regions in a continent.
    public mutating func addContinent(_ continent: GameRegion.Continent) {
        regions.formUnion(continent.regions)
    }

    /// Remove all regions in a continent.
    public mutating func removeContinent(_ continent: GameRegion.Continent) {
        regions.subtract(continent.regions)
    }
}

// MARK: - Latency Estimation

/// Estimates latency between regions.
public enum RegionLatencyEstimator {
    /// Estimated latency in milliseconds from one region to another.
    public static func estimatedLatency(
        from playerRegion: GameRegion,
        to serverRegion: GameRegion
    ) -> Int {
        // Same region
        if playerRegion == serverRegion {
            return 20
        }

        // Same continent
        if playerRegion.continent == serverRegion.continent {
            return sameContinent(from: playerRegion, to: serverRegion)
        }

        // Cross-continental
        return crossContinent(from: playerRegion.continent, to: serverRegion.continent)
    }

    private static func sameContinent(from: GameRegion, to: GameRegion) -> Int {
        // Regional latency within same continent
        switch (from, to) {
        // US coast to coast
        case (.usWest1, .usEast1), (.usWest1, .usEast2),
             (.usWest2, .usEast1), (.usWest2, .usEast2),
             (.usEast1, .usWest1), (.usEast1, .usWest2),
             (.usEast2, .usWest1), (.usEast2, .usWest2):
            return 70

        // US adjacent regions
        case (.usWest1, .usWest2), (.usWest2, .usWest1),
             (.usEast1, .usEast2), (.usEast2, .usEast1):
            return 30

        // EU regions
        case (.euWest1, .euWest2), (.euWest2, .euWest1):
            return 25
        case (.euWest1, .euCentral1), (.euWest2, .euCentral1),
             (.euCentral1, .euWest1), (.euCentral1, .euWest2):
            return 35
        case (.euNorth1, _) where from.continent == .europe:
            return 50
        case (_, .euNorth1) where to.continent == .europe:
            return 50

        // Asia Pacific - within reasonable distance
        case (.apNortheast1, .apNortheast2), (.apNortheast2, .apNortheast1):
            return 40  // Tokyo-Seoul
        case (.apSoutheast1, .apSoutheast2), (.apSoutheast2, .apSoutheast1):
            return 120  // Singapore-Sydney

        default:
            return 50  // Default same-continent
        }
    }

    private static func crossContinent(
        from: GameRegion.Continent,
        to: GameRegion.Continent
    ) -> Int {
        switch (from, to) {
        // North America <-> Europe
        case (.northAmerica, .europe), (.europe, .northAmerica):
            return 120

        // North America <-> Asia
        case (.northAmerica, .asiaPacific), (.asiaPacific, .northAmerica):
            return 150

        // Europe <-> Asia
        case (.europe, .asiaPacific), (.asiaPacific, .europe):
            return 180

        // Americas
        case (.northAmerica, .southAmerica), (.southAmerica, .northAmerica):
            return 130

        // Africa connections
        case (.africa, .europe), (.europe, .africa):
            return 150
        case (.africa, _), (_, .africa):
            return 200

        // Middle East
        case (.middleEast, .europe), (.europe, .middleEast):
            return 80
        case (.middleEast, .asiaPacific), (.asiaPacific, .middleEast):
            return 100

        default:
            return 180  // Default cross-continental
        }
    }

    /// Sort servers by estimated latency from a player's region.
    public static func sortByLatency(
        servers: [ServerInfo],
        from playerRegion: GameRegion
    ) -> [ServerInfo] {
        servers.sorted { a, b in
            let aLatency = a.pingMs ?? estimatedLatency(
                from: playerRegion,
                to: GameRegion(string: a.region) ?? playerRegion
            )
            let bLatency = b.pingMs ?? estimatedLatency(
                from: playerRegion,
                to: GameRegion(string: b.region) ?? playerRegion
            )
            return aLatency < bLatency
        }
    }
}

// MARK: - Region Detection

/// Detects player's region based on network measurements.
public actor RegionDetector {
    private var cachedRegion: GameRegion?
    private var lastDetection: Date?
    private let cacheValiditySeconds: TimeInterval

    public init(cacheValiditySeconds: TimeInterval = 300) {
        self.cacheValiditySeconds = cacheValiditySeconds
    }

    /// Detect the best region for the player.
    ///
    /// Returns cached result if recent, otherwise performs detection.
    public func detectRegion() async -> GameRegion? {
        // Check cache
        if let cached = cachedRegion,
           let lastDetection = lastDetection,
           Date().timeIntervalSince(lastDetection) < cacheValiditySeconds {
            return cached
        }

        // Perform detection (simplified version)
        // In production, this would ping region endpoints
        let detected = await performDetection()
        cachedRegion = detected
        lastDetection = Date()
        return detected
    }

    /// Force a fresh detection.
    public func forceDetect() async -> GameRegion? {
        cachedRegion = nil
        lastDetection = nil
        return await detectRegion()
    }

    /// Clear cached detection.
    public func clearCache() {
        cachedRegion = nil
        lastDetection = nil
    }

    private func performDetection() async -> GameRegion? {
        // Simplified detection - returns a default
        // In production, would ping endpoints and measure latency
        //
        // Example implementation:
        // 1. Ping coordination endpoints in each region
        // 2. Measure round-trip time
        // 3. Return region with lowest latency
        //
        // For now, return nil to indicate no automatic detection
        return nil
    }
}
