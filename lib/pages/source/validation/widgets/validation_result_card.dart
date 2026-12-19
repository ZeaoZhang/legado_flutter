import 'package:flutter/material.dart';
import 'package:legado_ios/apis/source/book_source_validation_service.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

class ValidationResultCard extends StatelessWidget {
  final ValidationResult result;
  final VoidCallback? onTap;
  final VoidCallback? onRetry;

  const ValidationResultCard({
    super.key,
    required this.result,
    this.onTap,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final colorTokens = AppColorTokens.of(context);
    final isValid = result.isValid;
    final statusColor = isValid
        ? colorTokens.success
        : result.isFailure ? colorTokens.error : colorTokens.warning;
    final statusIcon = isValid
        ? Icons.check_circle
        : result.isFailure ? Icons.error : Icons.info_outline;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: statusColor.withValues(alpha: 0.3), width: 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(statusIcon, color: statusColor, size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          result.sourceUrl,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          result.status,
                          style: TextStyle(
                            fontSize: 12,
                            color: statusColor,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Builder(
                        builder: (context) {
                          final primaryColor = Theme.of(
                            context,
                          ).colorScheme.primary;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: primaryColor.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${result.responseTime}ms',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: primaryColor,
                              ),
                            ),
                          );
                        },
                      ),
                      if (!isValid && onRetry != null) ...[
                        const SizedBox(height: 4),
                        InkWell(
                          onTap: onRetry,
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.refresh,
                                  size: 12,
                                  color: colorTokens.warning,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  '重试',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colorTokens.warning,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              if (result.errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: colorTokens.error.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colorTokens.error.withValues(alpha: 0.2),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 16,
                        color: colorTokens.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          result.errorMessage!,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorTokens.error,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (result.testResults != null &&
                  result.testResults!.isNotEmpty) ...[
                const SizedBox(height: 12),
                _buildTestResultsSummary(context, result.testResults!),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTestResultsSummary(
    BuildContext context,
    Map<String, dynamic> testResults,
  ) {
    final testKeys = testResults.keys.toList();
    const maxDisplay = 2;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (int i = 0; i < testKeys.length && i < maxDisplay; i++)
          _buildTestChip(context, testKeys[i], testResults[testKeys[i]]),
        if (testKeys.length > maxDisplay)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.grey.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '+${testKeys.length - maxDisplay}',
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ),
      ],
    );
  }

  Widget _buildTestChip(BuildContext context, String key, dynamic value) {
    final colorTokens = AppColorTokens.of(context);
    final isSuccess = value is Map && value['success'] == true;
    final color = isSuccess ? colorTokens.success : colorTokens.warning;

    String displayText = key;
    if (value is Map) {
      if (value.containsKey('count')) {
        displayText = '$key (${value['count']})';
      } else if (value.containsKey('resultCount')) {
        displayText = '$key (${value['resultCount']})';
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isSuccess ? Icons.check : Icons.info_outline,
            size: 12,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            displayText,
            style: TextStyle(
              fontSize: 11,
              color: color,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
