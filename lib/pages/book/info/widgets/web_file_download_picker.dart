import 'package:flutter/material.dart';
import 'package:legado_ios/services/file/web_file_download_service.dart';

class WebFileDownloadPicker extends StatelessWidget {
  const WebFileDownloadPicker({
    required this.downloadUrls,
    required this.bookName,
    super.key,
  });

  final List<String> downloadUrls;
  final String bookName;

  static Future<String?> show(
    BuildContext context, {
    required List<String> downloadUrls,
    required String bookName,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      elevation: 0,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) =>
          WebFileDownloadPicker(downloadUrls: downloadUrls, bookName: bookName),
    );
  }

  @override
  Widget build(BuildContext context) {
    final listHeight = (MediaQuery.of(context).size.height * 0.58)
        .clamp(220.0, 480.0)
        .toDouble();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                '选择下载文件',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            SizedBox(
              height: listHeight,
              child: ListView.separated(
                itemCount: downloadUrls.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final url = downloadUrls[index];
                  final fileName = WebFileDownloadService.suggestedFileName(
                    contentDisposition: null,
                    downloadUrl: url,
                    bookName: '$bookName ${index + 1}',
                  );
                  void selectUrl() => Navigator.of(context).pop(url);

                  return ListTile(
                    leading: const Icon(Icons.insert_drive_file_outlined),
                    title: Text(fileName),
                    trailing: IconButton(
                      tooltip: '下载文件',
                      onPressed: selectUrl,
                      icon: const Icon(Icons.download_outlined),
                    ),
                    onTap: selectUrl,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
