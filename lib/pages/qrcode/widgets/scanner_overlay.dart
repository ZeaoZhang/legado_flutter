import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Scanner overlay with guide frame
/// Provides visual guidance for QR code scanning
class ScannerOverlay extends StatelessWidget {
  const ScannerOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final shortestSide = constraints.biggest.shortestSide;
        final textScaleFactor = MediaQuery.textScalerOf(context).scale(16) / 16;
        final scanSize = (shortestSide * 0.62).clamp(180.0, 280.0);
        final instructionBottom = (constraints.maxHeight - scanSize) / 2 - 72;

        return Stack(
          children: [
            // Dark overlay with cutout
            ColorFiltered(
              colorFilter: ColorFilter.mode(
                Colors.black.withValues(alpha: 0.5),
                BlendMode.srcOut,
              ),
              child: Stack(
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.black,
                      backgroundBlendMode: BlendMode.dstOut,
                    ),
                  ),
                  Center(
                    child: Container(
                      width: scanSize,
                      height: scanSize,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Scan frame border
            Center(
              child: Builder(
                builder: (context) {
                  final colorTokens = AppColorTokens.of(context);
                  return Container(
                    width: scanSize,
                    height: scanSize,
                    decoration: BoxDecoration(
                      border: Border.all(color: colorTokens.success, width: 3),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Stack(
                      children: [
                        _buildCorner(
                          context,
                          Alignment.topLeft,
                          top: true,
                          left: true,
                        ),
                        _buildCorner(
                          context,
                          Alignment.topRight,
                          top: true,
                          right: true,
                        ),
                        _buildCorner(
                          context,
                          Alignment.bottomLeft,
                          bottom: true,
                          left: true,
                        ),
                        _buildCorner(
                          context,
                          Alignment.bottomRight,
                          bottom: true,
                          right: true,
                        ),
                        const _ScanningLine(),
                      ],
                    ),
                  );
                },
              ),
            ),

            Positioned(
              left: 0,
              right: 0,
              bottom: instructionBottom.clamp(24.0, 180.0),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 32,
                  vertical: 12,
                ),
                child: Text(
                  '将二维码放入框内即可自动扫描',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: textScaleFactor > 1.1 ? 15 : 16,
                    shadows: const [Shadow(color: Colors.black, blurRadius: 8)],
                  ),
                  textAlign: TextAlign.center,
                  maxLines: textScaleFactor > 1.1 ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Build corner decoration
  Widget _buildCorner(
    BuildContext context,
    Alignment alignment, {
    bool top = false,
    bool bottom = false,
    bool left = false,
    bool right = false,
  }) {
    final colorTokens = AppColorTokens.of(context);
    return Align(
      alignment: alignment,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          border: Border(
            top: top
                ? BorderSide(color: colorTokens.success, width: 4)
                : BorderSide.none,
            bottom: bottom
                ? BorderSide(color: colorTokens.success, width: 4)
                : BorderSide.none,
            left: left
                ? BorderSide(color: colorTokens.success, width: 4)
                : BorderSide.none,
            right: right
                ? BorderSide(color: colorTokens.success, width: 4)
                : BorderSide.none,
          ),
        ),
      ),
    );
  }
}

/// Scanning line animation
class _ScanningLine extends StatefulWidget {
  const _ScanningLine();

  @override
  State<_ScanningLine> createState() => _ScanningLineState();
}

class _ScanningLineState extends State<_ScanningLine>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);

    _animation = Tween<double>(begin: 0.0, end: 1.0).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorTokens = AppColorTokens.of(context);
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        return Align(
          alignment: Alignment(0, _animation.value * 2 - 1),
          child: Container(
            height: 2,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.transparent,
                  colorTokens.success.withValues(alpha: 0.8),
                  Colors.transparent,
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: colorTokens.success.withValues(alpha: 0.5),
                  blurRadius: 8,
                  spreadRadius: 2,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
