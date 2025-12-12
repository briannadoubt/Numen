import Foundation
import Testing
@testable import NumenNetwork

@Suite("GameRegion")
struct GameRegionTests {

    // MARK: - Basic Tests

    @Test("All cases have raw values")
    func allCasesHaveRawValues() {
        for region in GameRegion.allCases {
            #expect(!region.rawValue.isEmpty)
        }
    }

    @Test("Raw values follow convention")
    func rawValuesFollowConvention() {
        // All raw values should be lowercase with hyphens
        for region in GameRegion.allCases {
            #expect(region.rawValue == region.rawValue.lowercased())
            #expect(region.rawValue.contains("-"))
        }
    }

    @Test("Create from string")
    func createFromString() {
        #expect(GameRegion(string: "us-west-1") == .usWest1)
        #expect(GameRegion(string: "eu-central-1") == .euCentral1)
        #expect(GameRegion(string: "ap-northeast-1") == .apNortheast1)
        #expect(GameRegion(string: "invalid") == nil)
        #expect(GameRegion(string: "") == nil)
    }

    // MARK: - Display Names

    @Test("All regions have display names")
    func allRegionsHaveDisplayNames() {
        for region in GameRegion.allCases {
            #expect(!region.displayName.isEmpty)
        }
    }

    @Test("All regions have short names")
    func allRegionsHaveShortNames() {
        for region in GameRegion.allCases {
            #expect(!region.shortName.isEmpty)
            #expect(region.shortName.count <= region.displayName.count)
        }
    }

    // MARK: - Continent Tests

    @Test("All regions have continent")
    func allRegionsHaveContinent() {
        for region in GameRegion.allCases {
            // Just checking it doesn't crash and returns a valid continent
            _ = region.continent
        }
    }

    @Test("US regions are North America")
    func usRegionsAreNorthAmerica() {
        #expect(GameRegion.usWest1.continent == .northAmerica)
        #expect(GameRegion.usWest2.continent == .northAmerica)
        #expect(GameRegion.usEast1.continent == .northAmerica)
        #expect(GameRegion.usEast2.continent == .northAmerica)
    }

    @Test("EU regions are Europe")
    func euRegionsAreEurope() {
        #expect(GameRegion.euWest1.continent == .europe)
        #expect(GameRegion.euWest2.continent == .europe)
        #expect(GameRegion.euCentral1.continent == .europe)
        #expect(GameRegion.euNorth1.continent == .europe)
    }

    @Test("AP regions are Asia Pacific")
    func apRegionsAreAsiaPacific() {
        #expect(GameRegion.apNortheast1.continent == .asiaPacific)
        #expect(GameRegion.apNortheast2.continent == .asiaPacific)
        #expect(GameRegion.apSoutheast1.continent == .asiaPacific)
        #expect(GameRegion.apSoutheast2.continent == .asiaPacific)
    }

    @Test("SA regions are South America")
    func saRegionsAreSouthAmerica() {
        #expect(GameRegion.saEast1.continent == .southAmerica)
    }

    @Test("Regions in continent")
    func regionsInContinent() {
        let naRegions = GameRegion.regions(in: .northAmerica)
        #expect(naRegions.contains(.usWest1))
        #expect(naRegions.contains(.usEast1))
        #expect(naRegions.contains(.caCentral1))
        #expect(!naRegions.contains(.euWest1))
    }

    @Test("Continent has regions")
    func continentHasRegions() {
        let euRegions = GameRegion.Continent.europe.regions
        #expect(euRegions.contains(.euWest1))
        #expect(euRegions.contains(.euCentral1))
        #expect(!euRegions.contains(.usEast1))
    }
}

@Suite("RegionFilter")
struct RegionFilterTests {

    // MARK: - Basic Tests

    @Test("Empty filter matches all")
    func emptyFilterMatchesAll() {
        let filter = RegionFilter()

        #expect(filter.matches("us-west-1"))
        #expect(filter.matches("eu-central-1"))
        #expect(filter.matches("ap-northeast-1"))
        #expect(filter.matches(nil as String?))  // Unknown
    }

    @Test("All filter matches everything")
    func allFilterMatchesEverything() {
        let filter = RegionFilter.all

        for region in GameRegion.allCases {
            #expect(filter.matches(region.rawValue))
        }
        #expect(filter.matches(nil as String?))
    }

    @Test("Single region filter")
    func singleRegionFilter() {
        var filter = RegionFilter()
        filter.add(.usWest1)

        #expect(filter.matches("us-west-1"))
        #expect(!filter.matches("us-east-1"))
        #expect(!filter.matches("eu-west-1"))
    }

    @Test("Multiple region filter")
    func multipleRegionFilter() {
        var filter = RegionFilter()
        filter.add(.usWest1)
        filter.add(.usWest2)

        #expect(filter.matches("us-west-1"))
        #expect(filter.matches("us-west-2"))
        #expect(!filter.matches("us-east-1"))
    }

    @Test("Include unknown setting")
    func includeUnknownSetting() {
        var filter = RegionFilter(regions: [.usWest1], includeUnknown: false)
        #expect(!filter.matches(nil as String?))
        #expect(!filter.matches("invalid-region"))

        filter.includeUnknown = true
        #expect(filter.matches(nil as String?))
    }

    // MARK: - Modification Tests

    @Test("Add region")
    func addRegion() {
        var filter = RegionFilter()
        #expect(filter.regions.isEmpty)

        filter.add(.usWest1)
        #expect(filter.regions.contains(.usWest1))
    }

    @Test("Remove region")
    func removeRegion() {
        var filter = RegionFilter(regions: [.usWest1, .usWest2])
        filter.remove(.usWest1)

        #expect(!filter.regions.contains(.usWest1))
        #expect(filter.regions.contains(.usWest2))
    }

    @Test("Toggle region")
    func toggleRegion() {
        var filter = RegionFilter()

        filter.toggle(.usWest1)
        #expect(filter.regions.contains(.usWest1))

        filter.toggle(.usWest1)
        #expect(!filter.regions.contains(.usWest1))
    }

    @Test("Clear regions")
    func clearRegions() {
        var filter = RegionFilter(regions: [.usWest1, .usWest2, .euWest1])
        filter.clear()

        #expect(filter.regions.isEmpty)
    }

    @Test("Add continent")
    func addContinent() {
        var filter = RegionFilter()
        filter.addContinent(.europe)

        #expect(filter.regions.contains(.euWest1))
        #expect(filter.regions.contains(.euCentral1))
        #expect(!filter.regions.contains(.usWest1))
    }

    @Test("Remove continent")
    func removeContinent() {
        var filter = RegionFilter(regions: Set(GameRegion.allCases))
        filter.removeContinent(.europe)

        #expect(!filter.regions.contains(.euWest1))
        #expect(!filter.regions.contains(.euCentral1))
        #expect(filter.regions.contains(.usWest1))
    }

    // MARK: - GameRegion Matching

    @Test("Matches GameRegion type")
    func matchesGameRegionType() {
        var filter = RegionFilter()
        filter.add(.usWest1)

        #expect(filter.matches(GameRegion.usWest1))
        #expect(!filter.matches(GameRegion.euWest1))
        #expect(filter.matches(nil as GameRegion?))  // Unknown with default includeUnknown
    }
}

@Suite("RegionLatencyEstimator")
struct RegionLatencyEstimatorTests {

    // MARK: - Same Region Tests

    @Test("Same region has low latency")
    func sameRegionHasLowLatency() {
        let latency = RegionLatencyEstimator.estimatedLatency(
            from: .usWest1,
            to: .usWest1
        )
        #expect(latency == 20)
    }

    @Test("All same region latencies are equal")
    func allSameRegionLatenciesAreEqual() {
        for region in GameRegion.allCases {
            let latency = RegionLatencyEstimator.estimatedLatency(
                from: region,
                to: region
            )
            #expect(latency == 20)
        }
    }

    // MARK: - Same Continent Tests

    @Test("Same continent has moderate latency")
    func sameContinentHasModerateLatency() {
        let latency = RegionLatencyEstimator.estimatedLatency(
            from: .usWest1,
            to: .usEast1
        )
        // US coast to coast
        #expect(latency > 20)
        #expect(latency < 100)
    }

    @Test("Adjacent US regions have lower latency")
    func adjacentUSRegionsLowerLatency() {
        let adjacent = RegionLatencyEstimator.estimatedLatency(
            from: .usWest1,
            to: .usWest2
        )
        let distant = RegionLatencyEstimator.estimatedLatency(
            from: .usWest1,
            to: .usEast1
        )
        #expect(adjacent < distant)
    }

    // MARK: - Cross Continent Tests

    @Test("Cross continent has high latency")
    func crossContinentHasHighLatency() {
        let latency = RegionLatencyEstimator.estimatedLatency(
            from: .usWest1,
            to: .apNortheast1
        )
        #expect(latency >= 100)
    }

    @Test("NA to EU latency")
    func naToEuLatency() {
        let latency = RegionLatencyEstimator.estimatedLatency(
            from: .usEast1,
            to: .euWest1
        )
        #expect(latency >= 100)
        #expect(latency < 200)
    }

    // MARK: - Sorting Tests

    @Test("Sort by latency orders correctly")
    func sortByLatencyOrdersCorrectly() {
        let servers = [
            ServerInfo(
                serverID: UUID(),
                serverName: "Far",
                address: "1.1.1.1",
                port: 7777,
                region: "ap-northeast-1",
                gameMode: "test",
                mapName: "test",
                playerCount: 0,
                maxPlayers: 8,
                pingMs: nil
            ),
            ServerInfo(
                serverID: UUID(),
                serverName: "Near",
                address: "2.2.2.2",
                port: 7777,
                region: "us-west-1",
                gameMode: "test",
                mapName: "test",
                playerCount: 0,
                maxPlayers: 8,
                pingMs: nil
            ),
            ServerInfo(
                serverID: UUID(),
                serverName: "Medium",
                address: "3.3.3.3",
                port: 7777,
                region: "us-east-1",
                gameMode: "test",
                mapName: "test",
                playerCount: 0,
                maxPlayers: 8,
                pingMs: nil
            )
        ]

        let sorted = RegionLatencyEstimator.sortByLatency(
            servers: servers,
            from: .usWest1
        )

        #expect(sorted[0].serverName == "Near")   // Same region
        #expect(sorted[2].serverName == "Far")    // Different continent
    }

    @Test("Sort prefers actual ping over estimate")
    func sortPrefersActualPing() {
        let servers = [
            ServerInfo(
                serverID: UUID(),
                serverName: "High Estimate Low Ping",
                address: "1.1.1.1",
                port: 7777,
                region: "ap-northeast-1",
                gameMode: "test",
                mapName: "test",
                playerCount: 0,
                maxPlayers: 8,
                pingMs: 10  // Low actual ping
            ),
            ServerInfo(
                serverID: UUID(),
                serverName: "Low Estimate",
                address: "2.2.2.2",
                port: 7777,
                region: "us-west-1",
                gameMode: "test",
                mapName: "test",
                playerCount: 0,
                maxPlayers: 8,
                pingMs: nil  // Use estimate (low)
            )
        ]

        let sorted = RegionLatencyEstimator.sortByLatency(
            servers: servers,
            from: .usWest1
        )

        // Server with actual low ping should come first despite far region
        #expect(sorted[0].serverName == "High Estimate Low Ping")
    }
}

@Suite("RegionDetector")
struct RegionDetectorTests {

    @Test("Detector initializes")
    func detectorInitializes() async {
        let detector = RegionDetector()

        // Just verify it doesn't crash
        _ = await detector.detectRegion()
    }

    @Test("Cache can be cleared")
    func cacheCanBeCleared() async {
        let detector = RegionDetector()

        await detector.clearCache()
        // Verify no crash
    }

    @Test("Force detect works")
    func forceDetectWorks() async {
        let detector = RegionDetector()

        _ = await detector.forceDetect()
        // Verify no crash
    }
}

@Suite("GameRegion.Continent")
struct ContinentTests {

    @Test("All continents exist")
    func allContinentsExist() {
        let continents = GameRegion.Continent.allCases
        #expect(continents.contains(.northAmerica))
        #expect(continents.contains(.europe))
        #expect(continents.contains(.asiaPacific))
        #expect(continents.contains(.southAmerica))
        #expect(continents.contains(.middleEast))
        #expect(continents.contains(.africa))
    }

    @Test("Continent raw values are display friendly")
    func continentRawValuesAreDisplayFriendly() {
        for continent in GameRegion.Continent.allCases {
            #expect(!continent.rawValue.isEmpty)
            // Raw value is the display name
            #expect(continent.rawValue.first?.isUppercase == true)
        }
    }
}
