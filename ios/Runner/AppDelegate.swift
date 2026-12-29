import BackgroundTasks
import Flutter
import PDFKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    let rssSchedule = RssBackgroundSchedule()
    rssSchedule.register()

    // 设置字体通道 - 使用 FlutterPluginRegistry API（推荐方式）
    let registrar = self.registrar(forPlugin: "LegadoFontPlugin")!
    let messenger = registrar.messenger()
    FlutterMethodChannel(name: RssBackgroundSchedule.channel, binaryMessenger: messenger)
      .setMethodCallHandler { call, reply in reply(rssSchedule.handle(call)) }
    FlutterEventChannel(name: "legado/reader_volume", binaryMessenger: messenger)
      .setStreamHandler(ReaderVolumeObserver())
    let session = FlutterMethodChannel(name: "legado/reading_session", binaryMessenger: messenger)
    session.setMethodCallHandler { call, reply in
      guard call.method == "setKeepAwake", let enabled = call.arguments as? Bool else {
        reply(FlutterMethodNotImplemented)
        return
      }
      UIApplication.shared.isIdleTimerDisabled = enabled
      reply(nil)
    }
    if let bundleID = Bundle.main.bundleIdentifier {
      WebDAVKeychain(service: bundleID + ".credentials").register(on: messenger)
    }
    if #available(iOS 15, *) {
      let productID = Bundle.main.object(forInfoDictionaryKey: "ReaderProProductID") as? String ?? ""
      ReaderStore(productID: productID).register(on: messenger)
    } else {
      let channel = FlutterMethodChannel(name: "legado/store", binaryMessenger: messenger)
      channel.setMethodCallHandler { _, reply in reply(["state": "unsupported"]) }
    }
    let fontChannel = FlutterMethodChannel(
      name: "legado/fonts",
      binaryMessenger: registrar.messenger()
    )

    fontChannel.setMethodCallHandler { (call, result) in
      self.handleFontChannel(call, result: result)
    }

    let pdfRendererChannel = FlutterMethodChannel(
      name: "legado/pdf_renderer",
      binaryMessenger: registrar.messenger()
    )
    pdfRendererChannel.setMethodCallHandler { (call, result) in
      self.handlePdfRendererChannel(call, result: result)
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// 处理字体通道方法调用
  private func handleFontChannel(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getSystemFonts":
      getSystemFonts(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// 获取系统字体列表
  private func getSystemFonts(result: @escaping FlutterResult) {
    // 获取所有系统字体族名
    var fontFamilies = UIFont.familyNames.sorted()

    // 添加常用的中文字体到列表前面
    let commonChineseFonts = [
      "PingFang SC",      // 苹方简体
      "PingFang TC",      // 苹方繁体
      "Heiti SC",         // 黑体简体
      "Heiti TC",         // 黑体繁体
      "STHeiti",          // 华文黑体
      "STSong",           // 华文宋体
      "STKaiti",          // 华文楷体
      "STFangsong",       // 华文仿宋
    ]

    // 筛选出存在的常用中文字体
    let availableChineseFonts = commonChineseFonts.filter { fontFamilies.contains($0) }

    // 移除已添加到前面的字体
    fontFamilies.removeAll { availableChineseFonts.contains($0) }

    // 合并：常用中文字体在前，其他字体在后
    let orderedFonts = availableChineseFonts + fontFamilies

    result(orderedFonts)
  }

  private func handlePdfRendererChannel(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "renderPage" else {
      result(FlutterMethodNotImplemented)
      return
    }

    guard
      let args = call.arguments as? [String: Any],
      let filePath = args["filePath"] as? String,
      let pageIndex = args["pageIndex"] as? Int,
      let outputPath = args["outputPath"] as? String
    else {
      result(FlutterError(code: "bad_args", message: "缺少PDF渲染参数", details: nil))
      return
    }

    let maxWidth = args["maxWidth"] as? Int ?? 1600
    do {
      try renderPdfPage(
        filePath: filePath,
        pageIndex: pageIndex,
        outputPath: outputPath,
        maxWidth: maxWidth
      )
      result(outputPath)
    } catch {
      result(FlutterError(code: "render_failed", message: error.localizedDescription, details: nil))
    }
  }

  private func renderPdfPage(
    filePath: String,
    pageIndex: Int,
    outputPath: String,
    maxWidth: Int
  ) throws {
    guard let document = PDFDocument(url: URL(fileURLWithPath: filePath)) else {
      throw NSError(domain: "LegadoPdfRenderer", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法打开PDF文件"])
    }
    guard pageIndex >= 0 && pageIndex < document.pageCount, let page = document.page(at: pageIndex) else {
      throw NSError(domain: "LegadoPdfRenderer", code: 2, userInfo: [NSLocalizedDescriptionKey: "PDF页码超出范围"])
    }

    let pageBounds = page.bounds(for: .mediaBox)
    let targetWidth = CGFloat(max(320, maxWidth))
    let scale = targetWidth / max(pageBounds.width, 1)
    let targetSize = CGSize(width: targetWidth, height: max(pageBounds.height * scale, 1))

    let renderer = UIGraphicsImageRenderer(size: targetSize)
    let image = renderer.image { context in
      UIColor.white.setFill()
      context.fill(CGRect(origin: .zero, size: targetSize))
      context.cgContext.saveGState()
      context.cgContext.translateBy(x: 0, y: targetSize.height)
      context.cgContext.scaleBy(x: scale, y: -scale)
      page.draw(with: .mediaBox, to: context.cgContext)
      context.cgContext.restoreGState()
    }

    guard let data = image.pngData() else {
      throw NSError(domain: "LegadoPdfRenderer", code: 3, userInfo: [NSLocalizedDescriptionKey: "无法生成PNG数据"])
    }
    let outputUrl = URL(fileURLWithPath: outputPath)
    try FileManager.default.createDirectory(
      at: outputUrl.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try data.write(to: outputUrl)
  }
}

// workmanager_apple 0.9.6 captures the launch-time delay and swallows submit
// errors. Own both initial submission and recurrence without its scheduler.
final class RssBackgroundSchedule {
  static let channel = "legado/rss_background"
  private static let identifier = "com.legado.app.rss.auto-refresh"
  private static let enabledKey = "flutter.rss_auto_refresh_enabled"
  private static let intervalKey = "flutter.rss_auto_refresh_interval"
  private static let scheduledKey = "flutter.rss_auto_refresh_scheduled"
  private static let migratedKey = "rss_app_owned_schedule_migrated"

  private let defaults: UserDefaults
  private let now: () -> Date
  private let submit: (BGAppRefreshTaskRequest) throws -> Void

  init(
    defaults: UserDefaults = .standard,
    now: @escaping () -> Date = Date.init,
    submit: @escaping (BGAppRefreshTaskRequest) throws -> Void = { try BGTaskScheduler.shared.submit($0) }
  ) {
    self.defaults = defaults
    self.now = now
    self.submit = submit
  }

  func register() {
    let registered = BGTaskScheduler.shared.register(
      forTaskWithIdentifier: Self.identifier,
      using: .main
    ) { task in
      guard let refreshTask = task as? BGAppRefreshTask else {
        task.setTaskCompleted(success: false)
        return
      }
      self.run(refreshTask)
    }
    guard registered else {
      defaults.set(false, forKey: Self.scheduledKey)
      NSLog("[RSS] Could not register the background refresh handler")
      return
    }

    // Do not restart the clock on ordinary launches. Seed the app-owned
    // request once on upgrade, or recover a previously failed recurrence.
    let migrated = defaults.bool(forKey: Self.migratedKey)
    if !migrated {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: "com.legado.app.rss.periodic")
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: "com.legado.app.rss.refresh")
    }
    if !migrated || !defaults.bool(forKey: Self.scheduledKey) {
      do {
        _ = try resubmitIfEnabled()
        defaults.set(true, forKey: Self.migratedKey)
      } catch {
        NSLog("[RSS] Could not submit background refresh: %@", error.localizedDescription)
      }
    }
  }

  func handle(_ call: FlutterMethodCall) -> Any? {
    guard call.method == "apply" else { return FlutterMethodNotImplemented }
    guard let args = call.arguments as? [String: Any],
          let enabled = args["enabled"] as? Bool,
          let minutes = args["minutes"] as? Int else {
      return FlutterError(code: "bad_args", message: "Missing RSS schedule settings", details: nil)
    }
    do {
      try apply(enabled: enabled, minutes: minutes)
      return nil
    } catch {
      return FlutterError(code: "rss_schedule_failed", message: error.localizedDescription, details: nil)
    }
  }

  func apply(enabled: Bool, minutes: Int) throws {
    if enabled {
      let request = BGAppRefreshTaskRequest(identifier: Self.identifier)
      request.earliestBeginDate = now().addingTimeInterval(Double(max(15, minutes)) * 60)
      // Submitting the same identifier replaces the pending request.
      try submit(request)
    } else {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
    }
  }

  func resubmitIfEnabled() throws -> Bool {
    guard defaults.bool(forKey: Self.enabledKey) else {
      defaults.set(false, forKey: Self.scheduledKey)
      return false
    }
    // Legacy SharedPreferences stores flutter-prefixed keys in UserDefaults.standard.
    let minutes = defaults.object(forKey: Self.intervalKey) as? Int ?? 120
    do {
      try apply(enabled: true, minutes: minutes)
      defaults.set(true, forKey: Self.scheduledKey)
      return true
    } catch {
      defaults.set(false, forKey: Self.scheduledKey)
      throw error
    }
  }

  private func run(_ task: BGAppRefreshTask) {
    let resubmitted: Bool
    do {
      guard try resubmitIfEnabled() else {
        task.setTaskCompleted(success: true)
        return
      }
      resubmitted = true
    } catch {
      NSLog("[RSS] Could not resubmit background refresh: %@", error.localizedDescription)
      // Still use this delivery to refresh; report the failed recurrence to iOS.
      resubmitted = false
    }

    let engine = FlutterEngine(name: "rss-background", project: nil, allowHeadlessExecution: true)
    guard engine.run(
      withEntrypoint: "rssBackgroundRefresh",
      libraryURI: "package:legado_ios/services/rss/rss_auto_refresh_scheduler.dart"
    ) else {
      task.setTaskCompleted(success: false)
      return
    }
    GeneratedPluginRegistrant.register(with: engine)
    let channel = FlutterMethodChannel(name: Self.channel, binaryMessenger: engine.binaryMessenger)
    var completed = false
    func finish(_ refreshed: Bool) {
      guard !completed else { return }
      completed = true
      task.expirationHandler = nil
      channel.setMethodCallHandler(nil)
      engine.destroyContext()
      task.setTaskCompleted(success: refreshed && resubmitted)
    }
    task.expirationHandler = { DispatchQueue.main.async { finish(false) } }
    channel.setMethodCallHandler { call, reply in
      guard call.method == "complete", let refreshed = call.arguments as? Bool else {
        reply(FlutterMethodNotImplemented)
        return
      }
      reply(nil)
      DispatchQueue.main.async { finish(refreshed) }
    }
  }
}
