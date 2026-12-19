import Cocoa
import FlutterMacOS
import PDFKit

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    registerPdfRendererChannel(flutterViewController)

    super.awakeFromNib()
  }

  private func registerPdfRendererChannel(_ controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "legado/pdf_renderer",
      binaryMessenger: controller.engine.binaryMessenger
    )

    channel.setMethodCallHandler { call, result in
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
        try Self.renderPdfPage(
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
  }

  private static func renderPdfPage(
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
    let targetSize = NSSize(width: targetWidth, height: max(pageBounds.height * scale, 1))
    let image = NSImage(size: targetSize)

    image.lockFocus()
    NSColor.white.setFill()
    NSRect(origin: .zero, size: targetSize).fill()
    guard let context = NSGraphicsContext.current?.cgContext else {
      image.unlockFocus()
      throw NSError(domain: "LegadoPdfRenderer", code: 3, userInfo: [NSLocalizedDescriptionKey: "无法创建绘图上下文"])
    }
    context.saveGState()
    context.translateBy(x: 0, y: targetSize.height)
    context.scaleBy(x: scale, y: -scale)
    page.draw(with: .mediaBox, to: context)
    context.restoreGState()
    image.unlockFocus()

    guard
      let tiffData = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiffData),
      let pngData = bitmap.representation(using: .png, properties: [:])
    else {
      throw NSError(domain: "LegadoPdfRenderer", code: 4, userInfo: [NSLocalizedDescriptionKey: "无法生成PNG数据"])
    }

    let outputUrl = URL(fileURLWithPath: outputPath)
    try FileManager.default.createDirectory(
      at: outputUrl.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try pngData.write(to: outputUrl)
  }
}
