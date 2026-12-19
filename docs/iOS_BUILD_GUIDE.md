# Legado iOS 应用构建文档

## 项目简介

Legado iOS 是基于 Flutter 框架开发的电子书阅读应用，支持多种书源和阅读格式。本文档详细说明了如何在本地环境中构建和部署 iOS 应用。

## 前置要求

### 系统要求
- **操作系统**: 使用所选 Xcode 支持的 macOS 版本；商店包还需满足 Apple 当前的提交要求
- **内存**: 至少 8GB RAM（推荐 16GB）
- **存储空间**: 至少 10GB 可用空间
- **网络**: 稳定的互联网连接用于下载依赖

### 必需软件

#### 1. Xcode
```bash
# 从 App Store 安装 Xcode (推荐最新版本)
# 或从 Apple Developer 网站下载
# 商店包请使用 App Store Connect 当前接受的 Xcode 和 iOS SDK。
# 选择已安装的完整 Xcode（如安装在其他位置，请替换路径）：
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -runFirstLaunch
```

#### 2. Flutter SDK
```bash
# 使用仓库 CI 固定的 Flutter 3.41.7 stable（Dart 3.11.5）。
# Apple Silicon：flutter_macos_arm64_3.41.7-stable.zip
# Intel：flutter_macos_3.41.7-stable.zip
case "$(uname -m)" in
  arm64) archive=flutter_macos_arm64_3.41.7-stable.zip ;;
  x86_64) archive=flutter_macos_3.41.7-stable.zip ;;
esac
sdk_dir="$HOME/development/flutter-3.41.7"
mkdir -p "$sdk_dir"
curl -fL "https://storage.googleapis.com/flutter_infra_release/releases/stable/macos/$archive" -o "$sdk_dir/$archive"
unzip "$sdk_dir/$archive" -d "$sdk_dir"
export PATH="$sdk_dir/flutter/bin:$PATH" # 将此行加入 shell 配置以便后续使用
flutter --version
flutter doctor -v
```

#### 3. CocoaPods
```bash
# 安装 CocoaPods
sudo gem install cocoapods

# 验证安装
pod --version
```

#### 4. Git
```bash
# 使用 Homebrew 安装
brew install git

# 或使用 Xcode Command Line Tools（已包含）
```

### 开发者账户要求

#### Apple Developer Account
- **免费账户**: 可用于设备调试，但应用只能运行 7 天
- **付费账户**: $99/年，支持 App Store 发布和企业分发
- **企业账户**: $299/年，支持企业内部分发

## 环境配置

### 1. Flutter 环境检查
```bash
# 检查 Flutter 环境
flutter doctor

# 期望输出示例：
# ✓ Flutter (Channel stable, 3.41.7, ...)
# ✓ Android toolchain - develop for Android devices
# ✓ Xcode - develop for iOS and macOS
# ✓ Chrome - develop for the web
# ✓ Android Studio (version 2023.1)
# ✓ VS Code (version 1.84.0)
# ✓ Connected device (2 available)
# ✓ Network resources

# 如有问题，按提示修复
flutter doctor --android-licenses  # 接受 Android 许可证（如果需要）
```

### 2. iOS 模拟器配置
```bash
# 启动 iOS 模拟器
open -a Simulator

# 或通过 Xcode 启动
# Xcode > Window > Devices and Simulators > Simulators
```

### 3. 物理设备配置
```bash
# 连接 iPhone/iPad 后检查设备
flutter devices

# 如果设备未显示，请：
# 1. 确保设备已信任此电脑
# 2. 在设备上启用"开发者模式"
# 3. 在 Xcode 中添加 Apple ID 并信任开发者证书
```

## 项目设置

### 1. 克隆项目
```bash
# 克隆主项目仓库
git clone https://github.com/your-org/legado.git
cd legado/legado_ios

# 或者如果项目在其他位置
cd /path/to/your/legado_ios
```

### 2. 安装依赖
```bash
# 使用 pubspec.lock 中的依赖；若校验失败，先核对 Flutter 版本。
flutter pub get --enforce-lockfile

# 安装 iOS 原生依赖
cd ios
pod install
cd ..

# 如果 pod install 失败，尝试：
cd ios
pod repo update
pod install
cd ..
```

### 3. 配置签名和包标识符

#### 在 Xcode 中配置：
```bash
# 使用 Xcode 打开项目
open ios/Runner.xcworkspace
```

在 Xcode 中：
1. 选择 `Runner` 项目
2. 在 `Signing & Capabilities` 选项卡中：
   - **Team**: 选择你的 Apple Developer Team
   - **Bundle Identifier**: 修改为你的应用标识符（如：`com.yourcompany.legado`）
   - **Signing Certificate**: 确保选择了正确的开发者证书

#### 修改应用配置：
```bash
# 编辑 ios/Runner/Info.plist
vim ios/Runner/Info.plist
```

重要配置项：
```xml
<!-- 应用名称 -->
<key>CFBundleDisplayName</key>
<string>Legado</string>

<!-- 包标识符 -->
<key>CFBundleIdentifier</key>
<string>com.yourcompany.legado</string>

<!-- 版本号 -->
<key>CFBundleShortVersionString</key>
<string>1.0.0</string>

<!-- 构建号 -->
<key>CFBundleVersion</key>
<string>1</string>

<!-- 文件访问权限 -->
<key>LSSupportsOpeningDocumentsInPlace</key>
<true/>
<key>UIFileSharingEnabled</key>
<true/>

<!-- 网络权限 -->
<key>NSAppTransportSecurity</key>
<dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
</dict>
```

## 构建流程

### 1. 开发构建

#### 调试模式构建
```bash
# 检查连接的设备
flutter devices

# 在模拟器上运行（调试模式）
flutter run

# 在特定设备上运行
flutter run -d "iPhone 15 Pro"

# 热重载开发
# 应用运行后，修改代码按 'r' 进行热重载
# 按 'R' 进行热重启
# 按 'q' 退出
```

#### 构建调试 IPA
```bash
# 构建调试版本的 iOS 应用
flutter build ios --debug

# 生成的文件位置：
# build/ios/iphoneos/Runner.app
```

### 2. 发布构建

#### Profile 模式构建
```bash
# Profile 模式（性能分析）
flutter run --profile

# 构建 Profile 版本
flutter build ios --profile
```

#### Release 模式构建
```bash
# 构建发布版本
flutter build ios --release

# 指定构建配置
flutter build ios --release --no-tree-shake-icons

# 构建特定架构
flutter build ios --release --target-platform ios-arm64
```

### 3. 生成 IPA 文件

以下示例用于开发、Ad Hoc 或企业分发。TestFlight 和 App Store 请使用下方的专用发行入口。

#### 方法 1: 使用 Xcode Archive
```bash
# 1. 用 Xcode 打开项目
open ios/Runner.xcworkspace

# 2. 在 Xcode 中：
# - 选择 Product > Archive
# - 等待构建完成
# - 在 Organizer 中选择 "Distribute App"
# - 选择分发方式（Ad Hoc、Enterprise、Development）
```

#### 方法 2: 使用命令行
```bash
# 清理之前的构建
flutter clean
flutter pub get

# 构建发布版本
flutter build ios --release

# 使用 xcodebuild 创建归档
cd ios
xcodebuild -workspace Runner.xcworkspace \
           -scheme Runner \
           -configuration Release \
           -archivePath build/Runner.xcarchive \
           archive

# 导出 IPA
xcodebuild -exportArchive \
           -archivePath build/Runner.xcarchive \
           -exportPath build \
           -exportOptionsPlist ExportOptions.plist
```

#### ExportOptions.plist 示例：
```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>development</string> <!-- development, ad-hoc, enterprise -->
    <key>teamID</key>
    <string>YOUR_TEAM_ID</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>stripSwiftSymbols</key>
    <true/>
    <key>thinning</key>
    <string>&lt;none&gt;</string>
</dict>
</plist>
```

## 测试

### 1. 单元测试
```bash
# 运行所有测试
flutter test

# 运行特定测试文件
flutter test test/unit/theme_config_test.dart

# 运行测试并生成覆盖率报告
flutter test --coverage

# 查看覆盖率报告
genhtml coverage/lcov.info -o coverage/html
open coverage/html/index.html
```

### 2. 集成测试
```bash
# 运行集成测试（需要连接设备或模拟器）
flutter test integration_test/

# 运行特定集成测试
flutter test integration_test/app_test.dart
```

### 3. 性能测试
```bash
# 运行性能测试
flutter test test/integration/javascript_engine_comprehensive_test.dart

# WebDAV 功能测试（使用 Mock）
flutter test test/integration/webdav_mock_simple_test.dart
```

## 代码签名和证书

### 1. 开发证书
```bash
# 在 Xcode 中自动管理签名
# Preferences > Accounts > Add Apple ID
# 选择你的 Team 和证书
```

### 2. 发布证书
- **App Store**: 需要 "iOS Distribution" 证书
- **Ad Hoc**: 需要 "iOS Distribution" 证书和设备 UDID
- **Enterprise**: 需要企业分发证书

### 3. Provisioning Profiles
```bash
# 自动管理（推荐）
# 在 Xcode 项目设置中启用 "Automatically manage signing"

# 手动管理
# 从 Apple Developer 网站下载 .mobileprovision 文件
# 双击安装或通过 Xcode 导入
```

## 发布流程

### 1. App Store 发布

普通 `flutter build ios --release` 不是 App Store 发行包。商店包使用专用入口：

1. 在 App Store Connect 创建应用和非消耗型 Pro 商品。用 Xcode 打开 `ios/Runner.xcworkspace`，
   为 Runner 的 Release 配置选择实际发行团队，并安装该团队的 Apple Distribution 证书和对应私钥。
2. 在 Apple Developer 为实际 Bundle ID 的显式 App ID 启用 iCloud / CloudKit，并关联团队有权使用的容器。
   修改能力或容器后，重新生成并安装该 App ID 的 App Store 分发描述文件（若使用自动签名，刷新 Xcode 中的配置）。
   在 CloudKit Console 将所需架构部署到 Production；不要把开发环境的容器授权当作生产授权。
3. 在构建环境设置 `LEGADO_BUNDLE_ID`、`LEGADO_PRO_PRODUCT_ID`、`LEGADO_STORE_PUBLISHER`、
   `LEGADO_STORE_URL`、`LEGADO_SUPPORT_URL`、`LEGADO_PRIVACY_POLICY_URL` 和 `LEGADO_ICLOUD_CONTAINER_ID`。
   容器 ID 使用 Apple Developer 中实际关联的值，不能根据 Bundle ID 猜测；它会同时用于代码签名与运行时。
   使用自己的 HTTPS 地址；商店地址须为实际的 App Store 商品页。证书私钥及上传凭据不要写入仓库。
4. 安装 Python 3 并按上文锁定依赖。在仓库根目录使用默认 `build` 输出目录运行 `bash tool/build_store_ipa.sh`。
   脚本先校验发行资料，再验证 IPA 的代码签名、发行渠道、Bundle ID、商品 ID、嵌入的 App Store 描述文件，
   以及已签名的 iCloud 容器与描述文件授权和 CloudKit 运行时配置的一致性。版本号取自 `pubspec.yaml`。
5. 只上传脚本成功时输出的绝对 IPA 路径（位于 `build/ios/store-validated/`）；不要上传 `build/ios/ipa/` 中的原始导出。
   可使用 Transporter 或下文 Fastlane 示例。通过 TestFlight 在真机验证 Production iCloud 同步、购买、恢复和退款。

若容器校验失败，请核对环境变量、Apple Developer 中 App ID 的容器关联和 Xcode 选用的描述文件，修正后重新构建。
不要改用开发描述文件、跳过校验或使用之前导出的 IPA。若提示没有生成唯一的 IPA，检查 Xcode 的导出错误，
并移走 `build/ios/ipa/` 中的旧包后重试。普通开发、模拟器、Ad Hoc 和企业流程不需要提供商店变量。

签名策略的本地回归测试不需要证书：`python3 -B -m unittest discover -s test/tool`。
这组测试使用合成配置，不替代真实签名导出或真机验证。

#### App Store Connect 配置
1. 登录 [App Store Connect](https://appstoreconnect.apple.com)
2. 创建新应用
3. 填写应用信息：
   - 应用名称
   - 副标题
   - 描述
   - 关键词
   - 支持 URL
   - 隐私政策 URL
4. 上传截图和预览视频
5. 设置价格和可用性
6. 提交审核

### 2. Ad Hoc 分发
```bash
# 1. 在 Apple Developer 网站注册测试设备 UDID
# 2. 创建 Ad Hoc Provisioning Profile
# 3. 构建并导出 IPA
# 4. 通过 TestFlight、邮件或网站分发
```

### 3. 企业分发
```bash
# 使用企业证书构建
# 可以通过企业网站或 MDM 系统分发
# 不需要通过 App Store 审核
```

## 故障排除

### 常见问题

#### 1. 构建失败
```bash
# 清理构建缓存
flutter clean
cd ios && pod clean && cd ..
flutter pub get
cd ios && pod install && cd ..

# 删除 Derived Data
rm -rf ~/Library/Developer/Xcode/DerivedData
```

#### 2. 签名问题
```bash
# 检查证书状态
security find-identity -v -p codesigning

# 重置 Keychain
# Keychain Access > Certificate Assistant > Reset Keychain
```

#### 3. 依赖冲突
```bash
# 更新 CocoaPods
sudo gem update cocoapods

# 清理 Pod 缓存
cd ios
pod deintegrate
pod install
cd ..
```

#### 4. 模拟器问题
```bash
# 重置模拟器
xcrun simctl erase all

# 重启模拟器服务
sudo xcrun simctl shutdown all
sudo killall Simulator
```

### 日志和调试

#### 查看构建日志
```bash
# Flutter 详细日志
flutter run -v

# Xcode 构建日志
# Window > Devices and Simulators > View Device Logs
```

#### 性能分析
```bash
# 启动性能分析
flutter run --profile

# 使用 Xcode Instruments
# Product > Profile > 选择性能模板
```

## 持续集成/持续部署 (CI/CD)

### GitHub Actions 示例
```yaml
name: iOS Build and Test

on:
  push:
    branches: [ main, develop ]
  pull_request:
    branches: [ main ]

jobs:
  build:
    runs-on: macos-latest

    steps:
    - uses: actions/checkout@v4

    - name: Setup Flutter and locked dependencies
      uses: ./.github/actions/setup-flutter
      with:
        flutter-version: '3.41.7'
        platform: ios

    - name: Run tests
      run: flutter test --no-pub

    - name: Check store IPA validation policy
      run: python3 -B -m unittest discover -s test/tool

    - name: Build iOS without signing (not for App Store)
      run: flutter build ios --release --no-codesign
```

### Fastlane 集成

将示例放在仓库根目录的 `fastlane/Fastfile`，预先用实际 App Store Connect 账户配置 Fastlane 认证。
从仓库根目录执行；构建或校验失败时 `&&` 不会启动上传。两个 lane 都使用脚本返回的唯一路径，
并核对旁边的 SHA-256 校验值；不要改名、替换或重新签名该 IPA。`release` 使用相同命令，将 `beta` 替换为 `release`。

```bash
ipa="$(bash tool/build_store_ipa.sh)" && LEGADO_VALIDATED_IPA="$ipa" bundle exec fastlane ios beta
```

```ruby
require 'digest'
require 'pathname'

def validated_store_ipa
  ipa = ENV.fetch('LEGADO_VALIDATED_IPA', '')
  root = File.expand_path('../build/ios/store-validated', __dir__)
  if Pathname.new(ipa).absolute? && File.file?(ipa) && File.directory?(root)
    resolved = File.realpath(ipa)
    if File.dirname(File.dirname(resolved)) == File.realpath(root) &&
        File.basename(File.dirname(resolved)).start_with?('release.') &&
        File.basename(resolved) == 'Legado.ipa'
      checksum = File.join(File.dirname(resolved), 'Legado.sha256')
      if File.file?(checksum) && Digest::SHA256.file(resolved).hexdigest == File.read(checksum).split.first
        return resolved
      end
    end
  end
  UI.user_error!('请通过 tool/build_store_ipa.sh 生成并传入校验通过的 IPA 路径。')
end

default_platform(:ios)

platform :ios do
  desc 'Upload the validated IPA to TestFlight'
  lane :beta do
    upload_to_testflight(ipa: validated_store_ipa)
  end

  desc 'Upload the validated IPA to App Store Connect'
  lane :release do
    upload_to_app_store(ipa: validated_store_ipa)
  end
end
```

## 性能优化

### 构建优化
```bash
# 启用 tree-shaking
flutter build ios --release --tree-shake-icons

# 启用混淆
flutter build ios --release --obfuscate --split-debug-info=build/debug-info

# 减小包大小
flutter build ios --release --target-platform ios-arm64
```

### 代码优化
- 使用 `flutter analyze` 检查代码质量
- 定期运行 `flutter pub deps` 检查依赖
- 移除未使用的导入和代码
- 优化图片资源大小

## 安全考虑

### 代码保护
```bash
# 代码混淆
flutter build ios --release --obfuscate --split-debug-info=build/debug-info

# 敏感信息保护
# 使用环境变量或加密配置文件
# 避免在代码中硬编码密钥
```

### 证书安全
- 定期更新开发者证书
- 妥善保管 P12 文件和密码
- 使用 Keychain 安全存储敏感信息

## 版本管理

### 语义化版本控制
```yaml
# pubspec.yaml
version: 1.0.0+1
# 格式: MAJOR.MINOR.PATCH+BUILD_NUMBER
```

### Git 标签
```bash
# 创建发布标签
git tag -a v1.0.0 -m "Release version 1.0.0"
git push origin v1.0.0
```

## 总结

本文档涵盖了 Legado iOS 应用的完整构建流程，从环境配置到最终发布。关键要点：

1. **环境准备**: 确保所有必需软件正确安装和配置
2. **项目配置**: 正确设置签名、权限和应用信息
3. **构建测试**: 充分测试各种构建模式和场景
4. **发布流程**: 遵循 Apple 的发布指南和最佳实践
5. **故障排除**: 熟悉常见问题的解决方案
6. **持续优化**: 定期更新依赖和优化性能

遵循本文档的指导，你应该能够成功构建和发布 Legado iOS 应用。如遇到问题，请参考故障排除部分或查阅 Flutter 和 Xcode 官方文档。