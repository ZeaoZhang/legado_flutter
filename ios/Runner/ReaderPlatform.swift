import AVFoundation
import Flutter
import Security
import StoreKit

struct WebDAVKeychain {
  let service: String
  var alternate: WebDAVKeychain { WebDAVKeychain(service: service + ".alternate") }

  private var query: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: service,
     kSecAttrAccount as String: "webdav"]
  }

  private func check(_ status: OSStatus) throws {
    if status != errSecSuccess {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
  }

  func read() throws -> String? {
    var request = query
    request[kSecReturnData as String] = true
    request[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(request as CFDictionary, &item)
    if status == errSecItemNotFound { return nil }
    try check(status)
    guard let data = item as? Data, let value = String(data: data, encoding: .utf8) else {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecDecode))
    }
    return value
  }

  func write(_ value: String) throws {
    let attributes = [kSecValueData as String: Data(value.utf8),
                      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as [String: Any]
    let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      try check(SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil))
    } else {
      try check(status)
    }
  }

  func delete() throws {
    let status = SecItemDelete(query as CFDictionary)
    if status != errSecItemNotFound { try check(status) }
  }

  func register(on messenger: FlutterBinaryMessenger) {
    let queue = DispatchQueue(label: "reader.keychain")
    let channel = FlutterMethodChannel(name: "legado/webdav_keychain", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, reply in
      queue.async {
        do {
          var value: String?
          switch call.method {
          case "read": value = try read()
          case "readAlternate": value = try alternate.read()
          case "write", "writeAlternate":
            guard let text = call.arguments as? String else { throw CocoaError(.coderInvalidValue) }
            try (call.method == "write" ? self : alternate).write(text)
          case "delete": try delete()
          case "deleteAlternate": try alternate.delete()
          default: DispatchQueue.main.async { reply(FlutterMethodNotImplemented) }; return
          }
          DispatchQueue.main.async { [value] in reply(value) }
        } catch {
          DispatchQueue.main.async {
            reply(FlutterError(code: "keychain", message: "无法访问钥匙串", details: nil))
          }
        }
      }
    }
  }
}

@available(iOS 15, *)
@MainActor final class ReaderStore {
  private let productID: String
  private var observing: Task<Void, Never>?
  private var busy = false

  init(productID: String) { self.productID = productID }
  deinit { observing?.cancel() }

  func register(on messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "legado/store", binaryMessenger: messenger)
    channel.setMethodCallHandler { [self] call, reply in
      guard ["purchase", "status", "restore"].contains(call.method) else {
        reply(FlutterMethodNotImplemented)
        return
      }
      Task { @MainActor in
        do { reply(try await self.perform(call.method)) }
        catch { reply(FlutterError(code: "store", message: "无法验证购买，请稍后重试", details: nil)) }
      }
    }
    guard !productID.isEmpty else { return }
    observing = Task { [productID] in
      for await update in StoreKit.Transaction.updates {
        guard case .verified(let transaction) = update,
              transaction.productID == productID, transaction.productType == .nonConsumable else { continue }
        await transaction.finish()
        channel.invokeMethod("entitlementsChanged", arguments: nil)
      }
    }
  }

  func perform(_ action: String) async throws -> [String: String] {
    guard !productID.isEmpty, !productID.hasPrefix("$(") else { return ["state": "unavailable"] }
    if busy { return ["state": "busy"] }
    busy = true
    defer { busy = false }
    if action == "restore" { try await AppStore.sync() }
    // Check StoreKit's signed local entitlement before any network lookup.
    if let result = await StoreKit.Transaction.currentEntitlement(for: productID) {
      guard case .verified(let transaction) = result,
            transaction.productType == .nonConsumable, transaction.productID == productID else {
        return ["state": "unavailable"]
      }
      if transaction.revocationDate == nil { return ["state": "owned"] }
    }
    var revoked = false
    if case .verified(let previous)? = await StoreKit.Transaction.latest(for: productID) {
      revoked = previous.revocationDate != nil
    }
    guard let product = try await Product.products(for: [productID]).first,
          product.id == productID, product.type == .nonConsumable else {
      return ["state": revoked ? "revoked" : "unavailable"]
    }
    var response = ["state": revoked ? "revoked" : "available", "price": product.displayPrice]
    guard action == "purchase" else { return response }
    switch try await product.purchase() {
    case .success(.verified(let transaction)):
      guard transaction.productID == productID, transaction.productType == .nonConsumable else {
        return ["state": "unavailable"]
      }
      response["state"] = transaction.revocationDate == nil ? "owned" : "revoked"
      await transaction.finish()
    case .userCancelled: response["state"] = "cancelled"
    case .pending: response["state"] = "pending"
    default: response["state"] = "unavailable"
    }
    return response
  }
}

/// Observe real changes without writing the user's volume or taking the audio
/// session away from speech playback. The reader unsubscribes while covered.
final class ReaderVolumeObserver: NSObject, FlutterStreamHandler {
  private let audio = AVAudioSession.sharedInstance()
  private var observation: NSKeyValueObservation?
  private var routeObserver: NSObjectProtocol?
  private var activatedAmbient = false
  private var outputs: [String] = []
  private var generation = 0

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    generation += 1
    let current = generation
    if audio.category == .soloAmbient {
      do {
        try audio.setCategory(.ambient)
        try audio.setActive(true)
        activatedAmbient = true
      } catch {
        try? audio.setCategory(.soloAmbient)
      }
    }
    outputs = audio.currentRoute.outputs.map { $0.uid }
    routeObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification, object: audio, queue: .main
    ) { [weak self] _ in
      guard let self, self.generation == current else { return }
      self.resetRouteIfNeeded(self.audio.currentRoute.outputs.map { $0.uid }, events)
    }
    observation = audio.observe(\.outputVolume, options: [.initial, .new]) { [weak self] session, change in
      guard let level = change.newValue else { return }
      let observedOutputs = session.currentRoute.outputs.map { $0.uid }
      DispatchQueue.main.async {
        guard let self, self.generation == current else { return }
        let activeOutputs = session.currentRoute.outputs.map { $0.uid }
        let routeChanged = self.resetRouteIfNeeded(activeOutputs, events)
        guard !routeChanged, observedOutputs == activeOutputs else { return }
        events(Double(level))
      }
    }
    return nil
  }

  @discardableResult
  private func resetRouteIfNeeded(_ route: [String], _ events: FlutterEventSink) -> Bool {
    guard route != outputs else { return false }
    outputs = route
    // A new output has a separate volume level; it is not a paging action.
    events(nil)
    events(Double(audio.outputVolume))
    return true
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    generation += 1
    observation?.invalidate()
    observation = nil
    if let routeObserver {
      NotificationCenter.default.removeObserver(routeObserver)
      self.routeObserver = nil
    }
    if activatedAmbient && audio.category == .ambient {
      try? audio.setActive(false)
      try? audio.setCategory(.soloAmbient)
    }
    activatedAmbient = false
    return nil
  }
}
