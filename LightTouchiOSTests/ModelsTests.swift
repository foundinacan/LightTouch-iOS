import XCTest
@testable import LightTouchiOS

final class ModelsTests: XCTestCase {

    // MARK: - DeviceType

    func testDeviceTypeAllCasesAndIdentifiable() {
        XCTAssertEqual(DeviceType.allCases.count, 8)
        for device in DeviceType.allCases {
            XCTAssertEqual(device.id, device.rawValue)
            XCTAssertFalse(device.rawValue.isEmpty)
        }
    }

    func testDeviceTypeResolutionAndRetina() {
        let retinaDevices: [DeviceType] = [.iphone4, .ipod4g]
        let nonRetinaDevices: [DeviceType] = [.iphone2g, .iphone3g, .iphone3gs, .ipod1g, .ipod2g, .ipod3g]

        for device in retinaDevices {
            XCTAssertTrue(device.isRetina, "\(device.rawValue) should be Retina")
            XCTAssertEqual(device.resolution, CGSize(width: 640, height: 960))
            XCTAssertEqual(device.aspectRatio, 640.0 / 960.0, accuracy: 0.0001)
        }

        for device in nonRetinaDevices {
            XCTAssertFalse(device.isRetina, "\(device.rawValue) should not be Retina")
            XCTAssertEqual(device.resolution, CGSize(width: 320, height: 480))
            XCTAssertEqual(device.aspectRatio, 320.0 / 480.0, accuracy: 0.0001)
        }
    }

    func testDeviceTypeHardwareDefaults() {
        XCTAssertEqual(DeviceType.iphone2g.defaultRAMMB, 128)
        XCTAssertEqual(DeviceType.iphone3g.defaultRAMMB, 128)
        XCTAssertEqual(DeviceType.ipod1g.defaultRAMMB, 128)
        XCTAssertEqual(DeviceType.ipod2g.defaultRAMMB, 128)
        XCTAssertEqual(DeviceType.iphone3gs.defaultRAMMB, 256)
        XCTAssertEqual(DeviceType.ipod3g.defaultRAMMB, 256)
        XCTAssertEqual(DeviceType.ipod4g.defaultRAMMB, 256)
        XCTAssertEqual(DeviceType.iphone4.defaultRAMMB, 512)

        for device in DeviceType.allCases {
            XCTAssertEqual(device.defaultCPUCores, 1)
            XCTAssertTrue(DeviceType.availableRAMOptionsMB.contains(device.defaultRAMMB))
            XCTAssertTrue(DeviceType.availableCPUCoreOptions.contains(device.defaultCPUCores))
            XCTAssertFalse(device.socName.isEmpty)
            XCTAssertFalse(device.supportedIOSVersions.isEmpty)
        }
    }

    func testDeviceTypeSystemIcons() {
        XCTAssertEqual(DeviceType.iphone2g.systemIcon, "iphone.gen1")
        XCTAssertEqual(DeviceType.iphone3g.systemIcon, "iphone.gen1")
        XCTAssertEqual(DeviceType.iphone3gs.systemIcon, "iphone.gen1")
        XCTAssertEqual(DeviceType.iphone4.systemIcon, "iphone.gen1")

        XCTAssertEqual(DeviceType.ipod1g.systemIcon, "ipodtouch")
        XCTAssertEqual(DeviceType.ipod2g.systemIcon, "ipodtouch")
        XCTAssertEqual(DeviceType.ipod3g.systemIcon, "ipodtouch")
        XCTAssertEqual(DeviceType.ipod4g.systemIcon, "ipodtouch")
    }

    // MARK: - VMInstance Codable Backward Compatibility

    func testVMInstanceDecodesLegacyJSONWithoutRAMAndCPUCores() throws {
        let id = UUID()
        let legacyJSON = """
        {
            "id": "\(id.uuidString)",
            "name": "Legacy iPhone 4",
            "deviceType": "iPhone 4",
            "iosVersion": "6.1.3"
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(VMInstance.self, from: legacyJSON)
        XCTAssertEqual(decoded.id, id)
        XCTAssertEqual(decoded.name, "Legacy iPhone 4")
        XCTAssertEqual(decoded.deviceType, .iphone4)
        XCTAssertEqual(decoded.iosVersion, "6.1.3")
        XCTAssertNil(decoded.ipswID)
        XCTAssertNil(decoded.lastRunAt)
        XCTAssertEqual(decoded.ramMB, DeviceType.iphone4.defaultRAMMB)
        XCTAssertEqual(decoded.cpuCores, DeviceType.iphone4.defaultCPUCores)
    }

    func testVMInstanceCodableRoundTripWithExplicitValues() throws {
        let ipswID = UUID()
        let lastRun = Date(timeIntervalSince1970: 1_700_000_000)
        let original = VMInstance(
            id: UUID(),
            name: "Custom 3GS",
            deviceType: .iphone3gs,
            iosVersion: "5.1.1",
            ipswID: ipswID,
            lastRunAt: lastRun,
            ramMB: 512,
            cpuCores: 2
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(VMInstance.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    // MARK: - defaultPresets

    func testDefaultPresets() {
        let presets = VMInstance.defaultPresets
        XCTAssertEqual(presets.count, 4)

        let uniqueIDs = Set(presets.map(\.id))
        XCTAssertEqual(uniqueIDs.count, presets.count)

        for preset in presets {
            XCTAssertFalse(preset.name.isEmpty)
            XCTAssertTrue(
                preset.deviceType.supportedIOSVersions.contains(preset.iosVersion),
                "\(preset.name) has unsupported iOS version \(preset.iosVersion)"
            )
            XCTAssertEqual(preset.ramMB, preset.deviceType.defaultRAMMB)
            XCTAssertEqual(preset.cpuCores, preset.deviceType.defaultCPUCores)
            XCTAssertNil(preset.ipswID)
            XCTAssertNil(preset.lastRunAt)
        }
    }
}
