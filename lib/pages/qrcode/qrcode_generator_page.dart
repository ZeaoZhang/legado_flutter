import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/services/qrcode/qrcode_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// QR code generator page
/// Generates QR codes for book sources, RSS sources, and other content
class QRCodeGeneratorPage extends StatefulWidget {
  final String content;
  final String title;
  final QRCodeType? type;

  const QRCodeGeneratorPage({
    super.key,
    required this.content,
    this.title = '二维码',
    this.type,
  });

  @override
  State<QRCodeGeneratorPage> createState() => _QRCodeGeneratorPageState();
}

class _QRCodeGeneratorPageState extends State<QRCodeGeneratorPage> {
  final QRCodeService _qrCodeService = QRCodeService();
  final GlobalKey _qrKey = GlobalKey();

  double _qrSize = 300.0;
  int _errorCorrectionLevel = QrErrorCorrectLevel.H;
  bool _isGenerating = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: _isGenerating ? null : _shareQRCode,
            tooltip: '分享',
          ),
          IconButton(
            icon: const Icon(Icons.save_alt),
            onPressed: _isGenerating ? null : _saveQRCode,
            tooltip: '保存',
          ),
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: 24),

            // QR code display
            Center(
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 10,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: RepaintBoundary(
                  key: _qrKey,
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(16),
                    child: _qrCodeService.generateQRCode(
                      widget.content,
                      size: _qrSize,
                      errorCorrectionLevel: _errorCorrectionLevel,
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 24),

            // Type indicator
            if (widget.type != null)
              Builder(
                builder: (context) {
                  final primaryColor = Theme.of(context).colorScheme.primary;
                  return Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: primaryColor.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _getTypeIcon(widget.type!),
                          size: 20,
                          color: primaryColor,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _getTypeName(widget.type!),
                          style: TextStyle(
                            color: primaryColor,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),

            const SizedBox(height: 24),

            // Content preview
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.description,
                        size: 18,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '内容预览',
                        style: TextStyle(
                          fontSize: 14,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    widget.content,
                    style: const TextStyle(
                      fontSize: 12,
                      fontFamily: 'monospace',
                    ),
                    maxLines: 5,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Settings
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '设置',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Size slider
                  _buildSettingRow(
                    '尺寸',
                    Slider(
                      value: _qrSize,
                      min: 200.0,
                      max: 400.0,
                      divisions: 20,
                      label: '${_qrSize.round()}',
                      onChanged: (value) {
                        setState(() {
                          _qrSize = value;
                        });
                      },
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Error correction level
                  _buildSettingRow(
                    '容错级别',
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(
                          value: QrErrorCorrectLevel.L,
                          label: Text('L', style: TextStyle(fontSize: 12)),
                        ),
                        ButtonSegment(
                          value: QrErrorCorrectLevel.M,
                          label: Text('M', style: TextStyle(fontSize: 12)),
                        ),
                        ButtonSegment(
                          value: QrErrorCorrectLevel.Q,
                          label: Text('Q', style: TextStyle(fontSize: 12)),
                        ),
                        ButtonSegment(
                          value: QrErrorCorrectLevel.H,
                          label: Text('H', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                      selected: {_errorCorrectionLevel},
                      onSelectionChanged: (Set<int> selected) {
                        setState(() {
                          _errorCorrectionLevel = selected.first;
                        });
                      },
                    ),
                  ),

                  const SizedBox(height: 8),

                  // Error correction info
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isCompact = constraints.maxWidth < 420;

                      return Padding(
                        padding: EdgeInsets.only(left: isCompact ? 0 : 120),
                        child: Text(
                          _getErrorCorrectionInfo(),
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),

            const SizedBox(height: 32),

            // Action buttons
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final saveButton = OutlinedButton.icon(
                    onPressed: _isGenerating ? null : _saveQRCode,
                    icon: const Icon(Icons.save_alt),
                    label: const Text('保存图片'),
                  );
                  final shareButton = FilledButton.icon(
                    onPressed: _isGenerating ? null : _shareQRCode,
                    icon: const Icon(Icons.share),
                    label: const Text('分享'),
                  );

                  if (constraints.maxWidth < 360) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        saveButton,
                        const SizedBox(height: 12),
                        shareButton,
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Expanded(child: saveButton),
                      const SizedBox(width: 16),
                      Expanded(child: shareButton),
                    ],
                  );
                },
              ),
            ),

            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  /// Build setting row
  Widget _buildSettingRow(String label, Widget control) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final labelWidget = Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        );

        if (constraints.maxWidth < 360) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [labelWidget, const SizedBox(height: 8), control],
          );
        }

        return Row(
          children: [
            SizedBox(width: 100, child: labelWidget),
            Expanded(child: control),
          ],
        );
      },
    );
  }

  /// Get type icon
  IconData _getTypeIcon(QRCodeType type) {
    switch (type) {
      case QRCodeType.bookSource:
        return Icons.library_books;
      case QRCodeType.rssSource:
        return Icons.rss_feed;
      case QRCodeType.replaceRule:
        return Icons.find_replace;
      case QRCodeType.httpTts:
        return Icons.record_voice_over;
      case QRCodeType.theme:
        return Icons.palette;
      default:
        return Icons.qr_code;
    }
  }

  /// Get type name
  String _getTypeName(QRCodeType type) {
    switch (type) {
      case QRCodeType.bookSource:
        return '书源';
      case QRCodeType.rssSource:
        return '订阅源';
      case QRCodeType.replaceRule:
        return '替换规则';
      case QRCodeType.httpTts:
        return 'HTTP朗读';
      case QRCodeType.theme:
        return '主题';
      default:
        return '二维码';
    }
  }

  /// Get error correction info
  String _getErrorCorrectionInfo() {
    switch (_errorCorrectionLevel) {
      case QrErrorCorrectLevel.L:
        return '低容错 (7% 损坏可恢复)';
      case QrErrorCorrectLevel.M:
        return '中容错 (15% 损坏可恢复)';
      case QrErrorCorrectLevel.Q:
        return '较高容错 (25% 损坏可恢复)';
      case QrErrorCorrectLevel.H:
        return '高容错 (30% 损坏可恢复)';
      default:
        return '';
    }
  }

  /// Capture QR code as image
  Future<Uint8List?> _captureQRCode() async {
    try {
      final RenderRepaintBoundary boundary =
          _qrKey.currentContext!.findRenderObject() as RenderRepaintBoundary;

      final ui.Image image = await boundary.toImage(pixelRatio: 3.0);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        return bytes?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } catch (e) {
      logError('捕获二维码图片失败', e);
      return null;
    }
  }

  Future<void> _saveQRCode() => _presentQRCode(includeContent: false);

  Future<void> _shareQRCode() => _presentQRCode(includeContent: true);

  Future<void> _presentQRCode({required bool includeContent}) async {
    if (_isGenerating) return;
    setState(() => _isGenerating = true);
    try {
      final imageData = await _captureQRCode();
      if (!mounted) return;
      if (imageData == null) throw Exception('生成图片失败');
      final tempDir = await getTemporaryDirectory();
      final file = File(
        '${tempDir.path}/qrcode_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(imageData);
      if (!mounted) return;
      await ShareHelper.shareFile(
        file.path,
        context: context,
        subject: widget.title,
        text: includeContent ? widget.content : null,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('二维码导出失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }
}
