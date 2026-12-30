import Foundation
import Testing
@testable import Almena

private func withFolder(_ check: (URL) async throws -> Void) async throws {
    let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("almena test \(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try await check(folder)
}

private func write(_ text: String, _ path: String, in folder: URL) throws {
    let file = folder.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try text.write(to: file, atomically: true, encoding: .utf8)
}

@Test func xcodeProjectsAreFound() async throws {
    try await withFolder { folder in
        #expect(XcodeTests.container(in: folder) == nil)
        try write("", "Package.swift/x", in: folder)
        try write("", "node_modules/Other.xcodeproj/project.pbxproj", in: folder)
        #expect(XcodeTests.container(in: folder) == nil)
        try write("", "ios/Pods.xcodeproj/project.pbxproj", in: folder)
        #expect(XcodeTests.container(in: folder) == nil)
        try write("", "ios/Shop.xcodeproj/project.pbxproj", in: folder)
        #expect(XcodeTests.container(in: folder) == "ios/Shop.xcodeproj")
        try write("", "ios/Shop.xcworkspace/contents.xcworkspacedata", in: folder)
        #expect(XcodeTests.container(in: folder) == "ios/Shop.xcworkspace")
        try write("", "My App.xcodeproj/project.pbxproj", in: folder)
        #expect(XcodeTests.container(in: folder) == "My App.xcodeproj")
    }
}

@Test func theMainSchemeGoesFirst() {
    let text = "Resolve Package Graph\n{\"workspace\": {\"schemes\": [\"Analytics\", \"Pods-Shop\", \"Shop\"]}}"
    #expect(XcodeTests.schemes(from: text, container: "ios/Shop.xcworkspace") == ["Shop", "Analytics"])
    #expect(XcodeTests.schemes(from: "xcodebuild: error", container: "Shop.xcodeproj").isEmpty)
}

@Test func testsRunWhereTheyCan() {
    let mac = "{ platform:macOS, arch:arm64, id:1, name:My Mac }"
    let pretend = "{ platform:macOS, arch:arm64, variant:Designed for [iPad,iPhone], id:1, name:My Mac }"
    let phones = """
        { platform:iOS, arch:arm64, id:2, name:My phone }
        { platform:iOS Simulator, id:dvtdevice-DVTiOSDeviceSimulatorPlaceholder-iphonesimulator:placeholder, name:Any iOS Simulator Device }
        { platform:iOS Simulator, arch:arm64, id:3, OS:18.6, name:iPhone 18 }
        { platform:iOS Simulator, arch:arm64, id:4, OS:26.0.1, name:iPad Pro 13-inch (M5) }
        { platform:iOS Simulator, arch:arm64, id:5, OS:26.0.1, name:iPhone 16e }
        { platform:iOS Simulator, arch:arm64, id:6, OS:26.0.1, name:iPhone 9 }
        { platform:iOS Simulator, arch:arm64, id:7, OS:26.0.1, name:iPhone 17 }
        { platform:iOS Simulator, arch:arm64, id:8, OS:26.0.1, name:iPhone 17 Pro }
        """
    #expect(XcodeTests.destination(from: pretend + "\n" + phones)?.argument == "platform=iOS Simulator,name=iPhone 17,OS=26.0.1")
    #expect(XcodeTests.destination(from: mac)?.argument == "platform=macOS")
    #expect(XcodeTests.destination(from: "Ineligible destinations for the scheme:\n" + phones) == nil)
    #expect(XcodeTests.destination(from: pretend) == nil)
}

@Test func onlyTheTestsOfXcodeAreRecorded() {
    let folder = URL(fileURLWithPath: "/tmp/a b")
    func recorded(_ command: String) -> String { XcodeTests.recording(command, in: folder).command }
    for same in ["swift test", "xcodebuild build -scheme A", "echo 'xcodebuild test'", "xcodebuild test -resultBundlePath x.xcresult",
                 "xcodebuild build && npm test", "echo a; b | c && d"] {
        #expect(recorded(same) == same, "\(same)")
    }
    #expect(recorded("xcodebuild test -scheme A | xcbeautify") == "xcodebuild -resultBundlePath '/tmp/a b/1.xcresult' test -scheme A | xcbeautify")
    let two = XcodeTests.recording("cd ios && xcodebuild test -scheme 'A && B'; xcodebuild test-without-building", in: folder)
    #expect(two.results.count == 2)
    #expect(two.command == "cd ios && xcodebuild -resultBundlePath '/tmp/a b/1.xcresult' test -scheme 'A && B'; xcodebuild -resultBundlePath '/tmp/a b/2.xcresult' test-without-building")
}

@Test func resultsSayHowManyTestsRan() throws {
    let text = #"{"passedTests": 3, "failedTests": 1, "skippedTests": 2, "expectedFailures": 1, "testFailures": [{"testIdentifierString": "Cart/total()", "failureText": "20 is not 30"}]}"#
    let summary = try #require(XcodeTests.summary(from: Data(text.utf8)))
    #expect(summary.count == TestCount(passed: 4, failed: 1, skipped: 2) && summary.failures == ["Cart/total(): 20 is not 30"])
    #expect(XcodeTests.summary(from: Data("{}".utf8)) == nil)
    #expect(XcodeTests.quoted("it's") == #"'it'\''s'"# && XcodeTests.quoted("ios/App.xcodeproj") == "ios/App.xcodeproj")
}

@Test func xcodeTricksAreSeen() {
    func change(_ path: String, added: [String] = [], removed: [String] = []) -> FileChange {
        let lines = removed.map { (FileChange.Line.Kind.removed, $0) } + added.map { (.added, $0) }
        return FileChange(path: path, kind: .modified, lines: lines.enumerated().map { .init(id: $0, kind: $1.0, old: nil, new: nil, text: $1.1) })
    }
    let project = "Shop.xcodeproj/project.pbxproj"
    let test = "A1 /* CartTests.swift in Sources */,", moved = "B2 /* CartTests.swift in Sources */,"
    #expect(Attention.reasons(change(project, removed: [test])) == [.tests])
    #expect(Attention.reasons(change(project, added: [moved], removed: [test])).isEmpty)
    #expect(Attention.reasons(change(project, removed: ["A1 /* Cart.swift in Sources */,"])).isEmpty)
    #expect(Attention.reasons(change("Shop.xcodeproj/xcshareddata/xcschemes/Shop.xcscheme")) == [.checks])
}

/// With the real tools and a simulator. It takes a few minutes, so it only runs when it is asked for.
@Test(.enabled(if: ProcessInfo.processInfo.environment["ALMENA_XCODE"] != nil)) func xcodeAnswersAreTrue() async throws {
    try await withFolder { folder in
        let environment = ProcessInfo.processInfo.environment
        try write(project, "Cart.xcodeproj/project.pbxproj", in: folder)
        try write("import SwiftUI\n@main struct CartApp: App { var body: some Scene { WindowGroup { Text(\"Cart\") } } }\n", "App/CartApp.swift", in: folder)
        func tests(_ body: String) throws { try write("import XCTest\nfinal class CartTests: XCTestCase {\n\(body)\n}\n", "Tests/CartTests.swift", in: folder) }
        let good = "func testGood() { XCTAssertEqual(1, 1) }", bad = "func testBad() { XCTAssertEqual(20, 30) }"
        let skipped = "func testSkipped() throws { throw XCTSkip(\"later\") }"
        try tests(good + "\n" + skipped)
        let git = Git()
        for command in [["init", "-q"], ["config", "user.email", "test@example.org"], ["config", "user.name", "Test"], ["add", "."], ["commit", "-qm", "start"]] {
            try await git.run(command, in: folder)
        }
        let before = await git.version(of: folder)
        let container = try #require(XcodeTests.container(in: folder))
        #expect(try await XcodeTests.schemes(container, in: folder, environment: environment) == ["Cart"])
        let command = try await XcodeTests.command(container, scheme: "Cart", in: folder, environment: environment) + " -derivedDataPath '\(folder.path)-build'"
        defer { try? FileManager.default.removeItem(atPath: folder.path + "-build") }
        #expect(command.contains("iOS Simulator"))
        func run(_ command: String) async -> CheckRunner.Result { await CheckRunner().run(command, in: folder, environment: environment) }

        var result = await run(command)
        #expect(result.passed && result.tests == TestCount(passed: 1, failed: 0, skipped: 1), "\(result.output.suffix(600))")
        // Checking must not change the code that it checks.
        #expect(await git.version(of: folder) == before)
        // A pipe hides how the command ended, but not its results.
        try tests(good + "\n" + bad)
        result = await run(command + " | cat")
        #expect(!result.passed && result.tests == TestCount(passed: 1, failed: 1, skipped: 0) && result.output.contains("20"), "\(result.output.suffix(600))")
        try tests(skipped)
        result = await run(command)
        #expect(!result.passed && result.tests == TestCount(passed: 0, failed: 0, skipped: 1), "\(result.output.suffix(600))")
        try tests("")
        result = await run(command)
        #expect(!result.passed && (result.tests?.ran ?? 0) == 0, "\(result.output.suffix(600))")
        print("no tests:", result.tests as Any, result.output.suffix(300))
        try tests("this does not build")
        result = await run(command)
        #expect(!result.passed && result.output.contains("error"), "\(result.output.suffix(600))")
    }
}

private let project = #"""
// !$*UTF8*$!
{ archiveVersion = 1; classes = {}; objectVersion = 77; objects = {
A00000000000000000000001 = {isa = PBXProject; buildConfigurationList = A00000000000000000000010; compatibilityVersion = "Xcode 16.0"; mainGroup = A00000000000000000000002; productRefGroup = A00000000000000000000003; projectDirPath = ""; projectRoot = ""; targets = (A00000000000000000000004, A00000000000000000000005); };
A00000000000000000000002 = {isa = PBXGroup; children = (A00000000000000000000006, A00000000000000000000007, A00000000000000000000003); sourceTree = "<group>"; };
A00000000000000000000003 = {isa = PBXGroup; children = (A00000000000000000000008, A00000000000000000000009); name = Products; sourceTree = "<group>"; };
A00000000000000000000006 = {isa = PBXFileSystemSynchronizedRootGroup; path = App; sourceTree = "<group>"; };
A00000000000000000000007 = {isa = PBXFileSystemSynchronizedRootGroup; path = Tests; sourceTree = "<group>"; };
A00000000000000000000008 = {isa = PBXFileReference; explicitFileType = wrapper.application; path = Cart.app; sourceTree = BUILT_PRODUCTS_DIR; };
A00000000000000000000009 = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = CartTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; };
A00000000000000000000004 = {isa = PBXNativeTarget; name = Cart; productName = Cart; productType = "com.apple.product-type.application"; productReference = A00000000000000000000008; buildConfigurationList = A00000000000000000000011; buildPhases = (A00000000000000000000020); buildRules = (); dependencies = (); fileSystemSynchronizedGroups = (A00000000000000000000006); };
A00000000000000000000005 = {isa = PBXNativeTarget; name = CartTests; productName = CartTests; productType = "com.apple.product-type.bundle.unit-test"; productReference = A00000000000000000000009; buildConfigurationList = A00000000000000000000012; buildPhases = (A00000000000000000000021); buildRules = (); dependencies = (A00000000000000000000030); fileSystemSynchronizedGroups = (A00000000000000000000007); };
A00000000000000000000020 = {isa = PBXSourcesBuildPhase; files = (); };
A00000000000000000000021 = {isa = PBXSourcesBuildPhase; files = (); };
A00000000000000000000030 = {isa = PBXTargetDependency; target = A00000000000000000000004; targetProxy = A00000000000000000000031; };
A00000000000000000000031 = {isa = PBXContainerItemProxy; containerPortal = A00000000000000000000001; proxyType = 1; remoteGlobalIDString = A00000000000000000000004; remoteInfo = Cart; };
A00000000000000000000010 = {isa = XCConfigurationList; buildConfigurations = (A00000000000000000000040); defaultConfigurationName = Debug; };
A00000000000000000000011 = {isa = XCConfigurationList; buildConfigurations = (A00000000000000000000041); defaultConfigurationName = Debug; };
A00000000000000000000012 = {isa = XCConfigurationList; buildConfigurations = (A00000000000000000000042); defaultConfigurationName = Debug; };
A00000000000000000000040 = {isa = XCBuildConfiguration; name = Debug; buildSettings = {SDKROOT = iphoneos; IPHONEOS_DEPLOYMENT_TARGET = 17.0; SWIFT_VERSION = 5.0; ENABLE_TESTABILITY = YES; SWIFT_OPTIMIZATION_LEVEL = "-Onone"; ONLY_ACTIVE_ARCH = YES; GENERATE_INFOPLIST_FILE = YES; CODE_SIGNING_ALLOWED = NO; }; };
A00000000000000000000041 = {isa = XCBuildConfiguration; name = Debug; buildSettings = {PRODUCT_NAME = Cart; PRODUCT_BUNDLE_IDENTIFIER = dev.example.cart; TARGETED_DEVICE_FAMILY = 1; }; };
A00000000000000000000042 = {isa = XCBuildConfiguration; name = Debug; buildSettings = {PRODUCT_NAME = CartTests; PRODUCT_BUNDLE_IDENTIFIER = dev.example.cart.tests; TEST_HOST = "$(BUILT_PRODUCTS_DIR)/Cart.app/Cart"; BUNDLE_LOADER = "$(TEST_HOST)"; }; };
}; rootObject = A00000000000000000000001; }
"""#
