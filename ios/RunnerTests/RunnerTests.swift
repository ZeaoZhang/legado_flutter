import BackgroundTasks
import Flutter
import UIKit
import XCTest
@testable import Runner

class RunnerTests: XCTestCase {
  func testReleaseBundleIncludesPrivacyManifestAndPlugin() throws {
    let bundle = Bundle.main
    XCTAssertNotNil(bundle.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
    XCTAssertNotNil(NSClassFromString("ReceiveSharingIntentPlugin") ?? NSClassFromString("receive_sharing_intent.ReceiveSharingIntentPlugin"))
    let transport = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any])
    XCTAssertNotEqual(transport["NSAllowsArbitraryLoads"] as? Bool, true)
  }

  func testKeychainRoundTripAndAccountIsolation() throws {
    let credentials = WebDAVKeychain(service: UUID().uuidString)
    defer { try? credentials.delete() }
    XCTAssertNil(try credentials.read())
    try credentials.write("测试凭据")
    XCTAssertEqual(try credentials.read(), "测试凭据")
    let candidate = credentials.alternate
    defer { try? candidate.delete() }
    try candidate.write("候选凭据")
    XCTAssertEqual(try candidate.read(), "候选凭据")
    XCTAssertEqual(try credentials.read(), "测试凭据")
    try candidate.delete()
    XCTAssertEqual(try credentials.read(), "测试凭据")
    try credentials.write("替换后的凭据")
    XCTAssertEqual(try credentials.read(), "替换后的凭据")
    try credentials.delete()
    XCTAssertNil(try credentials.read())
  }

  @available(iOS 15, *)
  @MainActor func testNoProductCannotGrantAnEntitlement() async throws {
    let store = ReaderStore(productID: "")
    for action in ["status", "purchase", "restore"] {
      let result = try await store.perform(action)
      XCTAssertEqual(result["state"], "unavailable")
      XCTAssertNil(result["price"])
    }
  }

}

final class RssBackgroundScheduleTests: XCTestCase {
  func testResubmissionReadsLatestPersistedIntervalAndStopsWhenDisabled() throws {
    let suite = "rss-tests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let now = Date(timeIntervalSince1970: 100_000)
    var submittedDates = [Date?]()
    let submit: (BGAppRefreshTaskRequest) throws -> Void = {
      submittedDates.append($0.earliestBeginDate)
    }
    let beforeRestart = RssBackgroundSchedule(defaults: defaults, now: { now }, submit: submit)
    defaults.set(true, forKey: "flutter.rss_auto_refresh_enabled")
    try beforeRestart.apply(enabled: true, minutes: 120)
    defaults.set(30, forKey: "flutter.rss_auto_refresh_interval")

    let reloaded = try XCTUnwrap(UserDefaults(suiteName: suite))
    let afterRestart = RssBackgroundSchedule(defaults: reloaded, now: { now }, submit: submit)
    XCTAssertTrue(try afterRestart.resubmitIfEnabled())
    reloaded.set(1, forKey: "flutter.rss_auto_refresh_interval")
    XCTAssertTrue(try afterRestart.resubmitIfEnabled())
    reloaded.set(false, forKey: "flutter.rss_auto_refresh_enabled")
    XCTAssertFalse(try afterRestart.resubmitIfEnabled())
    XCTAssertEqual(submittedDates, [
      now.addingTimeInterval(7200), now.addingTimeInterval(1800), now.addingTimeInterval(900),
    ])
  }

  func testSubmissionErrorIsReturnedToFlutterAndResubmissionClearsStaleScheduledMarker() throws {
    let suite = "rss-tests.\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(true, forKey: "flutter.rss_auto_refresh_enabled")
    defaults.set(true, forKey: "flutter.rss_auto_refresh_scheduled")
    let failure = NSError(domain: "fake-scheduler", code: 7)
    let schedule = RssBackgroundSchedule(defaults: defaults, submit: { _ in throw failure })
    let call = FlutterMethodCall(methodName: "apply", arguments: ["enabled": true, "minutes": 30])
    let error = try XCTUnwrap(schedule.handle(call) as? FlutterError)
    XCTAssertEqual(error.code, "rss_schedule_failed")
    XCTAssertThrowsError(try schedule.resubmitIfEnabled()) { error in
      XCTAssertEqual(error as NSError, failure)
    }
    XCTAssertFalse(defaults.bool(forKey: "flutter.rss_auto_refresh_scheduled"))
  }
}
