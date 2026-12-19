# QR Code Functionality

This module implements comprehensive QR code scanning and generation functionality for the Legado iOS app, supporting the import and sharing of book sources, RSS sources, replace rules, and other content.

## Features

### 1. QR Code Scanner (`qrcode_scanner_page.dart`)
- Real-time camera-based QR code scanning
- Gallery image selection for QR code reading
- Torch/flash toggle support
- Front/back camera switching
- Automatic QR code detection with visual feedback
- Permission handling for camera access

### 2. QR Code Generator (`qrcode_generator_page.dart`)
- Generate QR codes for various content types
- Customizable size (200-400px)
- Error correction levels (L, M, Q, H)
- Save to gallery
- Share via system share sheet
- Live preview

### 3. QR Code Service (`../../services/qrcode/qrcode_service.dart`)
- Parse QR code content
- Validate legado:// URL scheme
- Generate QR codes with customization
- Support for multiple data types:
  - Book sources (bookSource)
  - RSS sources (rssSource)
  - Replace rules (replaceRule)
  - HTTP TTS (httpTTS)
  - Themes (theme)
  - Plain URLs
  - Text
  - JSON data

### 4. Import Handler (`../../services/qrcode/qrcode_import_handler.dart`)
- Handle imports from scanned QR codes
- Fetch data from URLs
- Batch import support
- Import confirmation dialogs
- Error handling and validation

### 5. Share Helper (`qrcode_share_helper.dart`)
- Utility methods for sharing via QR code
- Support for single and batch sharing
- URL scheme generation
- Easy integration with other modules

## Legado URL Scheme

The app supports the `legado://` URL scheme for importing content:

```
legado://import/{type}?src={url}
```

### Supported Types

- `/bookSource` - Book sources
- `/rssSource` - RSS sources
- `/replaceRule` - Replace rules
- `/textTocRule` - Text TOC rules
- `/httpTTS` - HTTP TTS configurations
- `/theme` - Themes
- `/readConfig` - Reading configurations
- `/dictRule` - Dictionary rules

### Examples

```dart
// Import book source from URL
legado://import/bookSource?src=https://example.com/source.json

// Import RSS source
legado://import/rssSource?src=https://example.com/rss.json

// Import replace rule
legado://import/replaceRule?src=https://example.com/rules.json
```

## Usage

### Scanning QR Codes

```dart
import 'package:legado_ios/pages/qrcode/qrcode_exports.dart';

// Navigate to scanner
final result = await Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => const QRCodeScannerPage(),
  ),
);

if (result != null && result is QRCodeResult) {
  print('Scanned: ${result.content}');
  print('Type: ${result.type}');
}
```

### Generating QR Codes

```dart
import 'package:legado_ios/pages/qrcode/qrcode_exports.dart';

// For book source
final helper = QRCodeShareHelper();
helper.shareBookSource(
  context,
  bookSource: {
    'bookSourceName': 'Example Source',
    'bookSourceUrl': 'https://example.com',
    // ... other fields
  },
);

// For URL
helper.shareUrl(
  context,
  url: 'https://example.com/source.json',
  title: 'Book Source',
);
```

### Direct QR Code Generation

```dart
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => QRCodeGeneratorPage(
      content: 'Your content here',
      title: 'My QR Code',
      type: QRCodeType.bookSource,
    ),
  ),
);
```

## Widgets

### Scanner Overlay (`widgets/scanner_overlay.dart`)
Provides visual guidance for QR code scanning:
- Transparent overlay with scan frame
- Animated scanning line
- Corner decorations
- Instruction text

### Result Dialog (`widgets/qrcode_result_dialog.dart`)
Displays scanned QR code results:
- Type indicator with icon
- Content preview
- Copy to clipboard
- Import button (for importable types)
- Error display

## Permissions

### iOS (Info.plist)
```xml
<key>NSCameraUsageDescription</key>
<string>需要使用相机扫描二维码导入书源和拍摄书籍封面</string>
```

### Android (AndroidManifest.xml)
```xml
<uses-permission android:name="android.permission.CAMERA" />
<uses-feature android:name="android.hardware.camera" android:required="false" />
<uses-feature android:name="android.hardware.camera.autofocus" android:required="false" />
```

## Dependencies

```yaml
dependencies:
  mobile_scanner: ^5.2.3  # QR code scanning
  qr_flutter: ^4.1.0      # QR code generation
  permission_handler: ^11.3.1  # Camera permission
  image_picker: ^1.0.0    # Gallery image selection
  share_plus: ^10.0.3     # Share functionality
```

## Architecture

```
lib/
├── pages/qrcode/
│   ├── qrcode_scanner_page.dart      # Scanner UI
│   ├── qrcode_generator_page.dart    # Generator UI
│   ├── qrcode_share_helper.dart      # Share utilities
│   ├── qrcode_exports.dart           # Module exports
│   └── widgets/
│       ├── scanner_overlay.dart      # Scanner UI overlay
│       └── qrcode_result_dialog.dart # Result display
└── services/qrcode/
    ├── qrcode_service.dart           # Core QR code logic
    └── qrcode_import_handler.dart    # Import handling
```

## Error Handling

The module includes comprehensive error handling:

1. **Permission Errors**: Graceful degradation with user prompts
2. **Scan Errors**: Error display with retry options
3. **Import Errors**: Detailed error messages with context
4. **Network Errors**: Timeout and connectivity handling
5. **Parse Errors**: Invalid data format detection

## Testing

To test the QR code functionality:

1. **Scanner Test**:
   - Generate a test QR code with a legado:// URL
   - Scan it using the scanner page
   - Verify correct parsing and import

2. **Generator Test**:
   - Create a book source object
   - Generate QR code
   - Scan with external QR reader
   - Verify content matches

3. **Import Test**:
   - Scan various QR code types
   - Verify import confirmation dialogs
   - Check database for imported items

## Future Enhancements

- [ ] Scan history tracking
- [ ] Batch QR code generation
- [ ] Custom QR code styling (colors, logos)
- [ ] QR code size optimization
- [ ] Offline QR code caching
- [ ] Share via NFC (Android)
- [ ] Quick share menu integration

## Reference

Based on Android Legado implementation:
- `/app/src/main/java/io/legado/app/ui/qrcode/QrCodeActivity.kt`
- `/app/src/main/java/io/legado/app/utils/QRCodeUtils.kt`

## License

Part of the Legado iOS project.
