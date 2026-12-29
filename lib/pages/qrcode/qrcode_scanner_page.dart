import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:legado_ios/services/qrcode/qrcode_service.dart';
import 'package:legado_ios/services/qrcode/qrcode_import_handler.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/pages/qrcode/widgets/qrcode_result_dialog.dart';
import 'package:legado_ios/pages/qrcode/widgets/scanner_overlay.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// QR code scanner page with camera integration
/// Supports real-time QR code scanning and gallery image selection
class QRCodeScannerPage extends StatefulWidget {
  const QRCodeScannerPage({super.key, this.returnContent = false});

  final bool returnContent;

  static bool get supportsCamera =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  @override
  State<QRCodeScannerPage> createState() => _QRCodeScannerPageState();
}

class _QRCodeScannerPageState extends State<QRCodeScannerPage>
    with WidgetsBindingObserver {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
    torchEnabled: false,
  );

  final QRCodeService _qrCodeService = QRCodeService();
  final QRCodeImportHandler _importHandler = QRCodeImportHandler();
  final ImagePicker _imagePicker = ImagePicker();

  bool _isProcessing = false;
  bool _hasPermission = false;
  bool _torchEnabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkCameraPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    switch (state) {
      case AppLifecycleState.resumed:
        // Resume scanning when app comes to foreground
        if (_hasPermission) {
          _controller.start();
        }
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        // Stop scanning when app goes to background
        _controller.stop();
        break;
    }
  }

  /// Check camera permission
  Future<void> _checkCameraPermission() async {
    try {
      final status = await Permission.camera.status;
      if (!mounted) return;

      if (status.isGranted) {
        setState(() {
          _hasPermission = true;
        });
        return;
      }

      if (status.isDenied) {
        final result = await Permission.camera.request();
        if (!mounted) return;
        setState(() {
          _hasPermission = result.isGranted;
        });

        if (!result.isGranted) {
          _showPermissionDeniedDialog();
        }
      } else if (status.isPermanentlyDenied) {
        _showPermissionDeniedDialog(isPermanent: true);
      }
    } catch (e) {
      logError('检查相机权限失败', e);
      if (!mounted) return;
      setState(() {
        _hasPermission = false;
      });
    }
  }

  /// Show permission denied dialog
  void _showPermissionDeniedDialog({bool isPermanent = false}) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('需要相机权限'),
        content: Text(isPermanent ? '请在系统设置中开启相机权限以使用扫码功能' : '扫描二维码需要使用相机权限'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          if (isPermanent)
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                openAppSettings();
              },
              child: const Text('打开设置'),
            )
          else
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _checkCameraPermission();
              },
              child: const Text('授权'),
            ),
        ],
      ),
    );
  }

  /// Handle QR code detection
  void _onDetect(BarcodeCapture capture) {
    if (_isProcessing) return;

    final List<Barcode> barcodes = capture.barcodes;
    if (barcodes.isEmpty) return;

    final String? code = barcodes.first.rawValue;
    if (code == null || code.isEmpty) return;

    setState(() {
      _isProcessing = true;
    });

    if (widget.returnContent) {
      Navigator.of(context).pop(code);
      return;
    }

    logInfo('检测到二维码: $code');

    // Parse QR code result
    final result = _qrCodeService.parseQRCodeResult(code);

    // Show result dialog
    _showResultDialog(result);
  }

  /// Show QR code result dialog
  void _showResultDialog(QRCodeResult result) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => QRCodeResultDialog(
        result: result,
        onImport: () async {
          Navigator.pop(context);

          // Handle import
          final importResult = await _importHandler.handleImport(
            context,
            result,
          );

          if (!context.mounted) return;

          if (mounted) {
            // Show result message
            final colorTokens = AppColorTokens.of(context);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(importResult.message),
                backgroundColor: importResult.success
                    ? colorTokens.success
                    : colorTokens.error,
              ),
            );

            // Close scanner if import was successful
            if (importResult.success && !importResult.cancelled) {
              Navigator.pop(context, result);
            } else {
              // Allow scanning again
              setState(() {
                _isProcessing = false;
              });
            }
          }
        },
        onCancel: () {
          Navigator.pop(context);
          setState(() {
            _isProcessing = false;
          });
        },
      ),
    );
  }

  /// Pick image from gallery
  Future<void> _pickImageFromGallery() async {
    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
      );

      if (image == null || !mounted) return;

      setState(() {
        _isProcessing = true;
      });

      // Read image and scan for QR code
      final result = await _controller.analyzeImage(image.path);

      if (result != null && result.barcodes.isNotEmpty) {
        final code = result.barcodes.first.rawValue;
        if (code != null && code.isNotEmpty) {
          if (!mounted) return;
          if (widget.returnContent) {
            Navigator.of(context).pop(code);
            return;
          }
          final qrResult = _qrCodeService.parseQRCodeResult(code);
          _showResultDialog(qrResult);
          return;
        }
      }

      // No QR code found
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('未检测到二维码')));
      }
    } catch (e) {
      logError('从相册选择图片失败', e);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('读取图片失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  /// Toggle torch/flash
  void _toggleTorch() {
    setState(() {
      _torchEnabled = !_torchEnabled;
    });
    _controller.toggleTorch();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('扫描二维码'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        titleTextStyle: Theme.of(
          context,
        ).textTheme.titleLarge?.copyWith(color: Colors.white),
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        systemOverlayStyle: SystemUiOverlayStyle.light,
        actions: [
          IconButton(
            icon: const Icon(Icons.photo_library),
            onPressed: _isProcessing ? null : _pickImageFromGallery,
            tooltip: '从相册选择',
          ),
        ],
      ),
      body: !_hasPermission
          ? _buildPermissionView()
          : Stack(
              children: [
                // Camera view
                MobileScanner(
                  controller: _controller,
                  onDetect: _onDetect,
                  errorBuilder: (context, error) {
                    return _buildErrorView(error);
                  },
                ),

                // Scanner overlay
                const ScannerOverlay(),

                // Bottom controls
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _buildBottomControls(),
                ),
              ],
            ),
    );
  }

  /// Build permission view
  Widget _buildPermissionView() {
    return _buildStateView(
      icon: Icons.camera_alt_outlined,
      iconColor: Colors.white54,
      title: '需要相机权限',
      message: widget.returnContent
          ? '可授权相机扫码，也可返回后粘贴链接或规则。'
          : '请授予相机权限以使用扫码功能',
      action: ElevatedButton(
        onPressed: _checkCameraPermission,
        child: const Text('授予权限'),
      ),
    );
  }

  /// Build error view
  Widget _buildErrorView(MobileScannerException error) {
    return _buildStateView(
      icon: Icons.error_outline,
      iconColor: Colors.red,
      title: '相机错误',
      message: error.errorDetails?.message ?? '无法访问相机',
    );
  }

  /// Build bottom controls
  Widget _buildBottomControls() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              Colors.black.withValues(alpha: 0.8),
              Colors.black.withValues(alpha: 0.6),
            ],
          ),
        ),
        child: Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 24,
            runSpacing: 12,
            children: [
              _buildControlButton(
                icon: _torchEnabled ? Icons.flash_on : Icons.flash_off,
                label: '闪光灯',
                toggled: _torchEnabled,
                onPressed: _toggleTorch,
              ),
              _buildControlButton(
                icon: Icons.flip_camera_ios,
                label: '切换',
                onPressed: () => _controller.switchCamera(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStateView({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String message,
    Widget? action,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(constraints.maxHeight - 48, 0),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 80, color: iconColor),
                  const SizedBox(height: 24),
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    message,
                    style: const TextStyle(color: Colors.white70, fontSize: 14),
                    textAlign: TextAlign.center,
                  ),
                  if (action != null) ...[const SizedBox(height: 24), action],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Build control button
  Widget _buildControlButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    bool? toggled,
  }) {
    return Semantics(
      button: true,
      toggled: toggled,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 88, minHeight: 48),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 32, color: Colors.white),
              const SizedBox(height: 4),
              Text(
                label,
                style: const TextStyle(color: Colors.white, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
