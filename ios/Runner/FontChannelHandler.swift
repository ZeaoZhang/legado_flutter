import UIKit
import Flutter

/// 字体通道处理器 - 用于获取系统字体列表
class FontChannelHandler: NSObject {

    /// 处理方法调用
    static func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "getSystemFonts":
            getSystemFonts(result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    /// 获取系统字体列表
    private static func getSystemFonts(result: @escaping FlutterResult) {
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

    /// 获取字体族的所有字体名称
    private static func getFontNames(forFamily family: String) -> [String] {
        return UIFont.fontNames(forFamilyName: family)
    }

    /// 检查字体是否可用
    private static func isFontAvailable(_ fontName: String) -> Bool {
        return UIFont(name: fontName, size: 12) != nil
    }
}
