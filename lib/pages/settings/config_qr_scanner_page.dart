import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// 配置二维码扫描页面
/// 返回扫描到的二维码内容
class ConfigQRScannerPage extends StatefulWidget {
  const ConfigQRScannerPage({super.key});

  @override
  State<ConfigQRScannerPage> createState() => _ConfigQRScannerPageState();
}

@visibleForTesting
Widget buildConfigQrScannerErrorView(
  BuildContext context,
  MobileScannerException error,
) {
  final message = error.errorCode == MobileScannerErrorCode.permissionDenied
      ? '请授予相机权限后重试'
      : error.errorDetails?.message ?? '无法访问相机，请检查权限或设备状态';

  return Container(
    color: Colors.black,
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white70, size: 64),
            const SizedBox(height: 16),
            const Text(
              '相机不可用',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: const TextStyle(color: Colors.white70),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );
}

class _ConfigQRScannerPageState extends State<ConfigQRScannerPage> {
  MobileScannerController cameraController = MobileScannerController();
  bool _hasScanned = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('扫描配置二维码'),
        actions: [
          IconButton(
            tooltip: '切换手电筒',
            icon: const Icon(Icons.flash_on),
            onPressed: () => cameraController.toggleTorch(),
          ),
          IconButton(
            tooltip: '切换摄像头',
            icon: const Icon(Icons.cameraswitch),
            onPressed: () => cameraController.switchCamera(),
          ),
        ],
      ),
      body: MobileScanner(
        controller: cameraController,
        errorBuilder: buildConfigQrScannerErrorView,
        onDetect: (capture) {
          if (_hasScanned) return;
          final List<Barcode> barcodes = capture.barcodes;
          for (final barcode in barcodes) {
            if (barcode.rawValue != null) {
              setState(() => _hasScanned = true);
              Navigator.pop(context, barcode.rawValue!);
              break;
            }
          }
        },
      ),
    );
  }

  @override
  void dispose() {
    cameraController.dispose();
    super.dispose();
  }
}
