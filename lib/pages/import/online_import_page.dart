import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/services/file/file_import_service.dart';

class OnlineImportPage extends StatefulWidget {
  const OnlineImportPage({super.key});

  @override
  State<OnlineImportPage> createState() => _OnlineImportPageState();
}

class _OnlineImportPageState extends State<OnlineImportPage> {
  final _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('在线导入')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              TextFormField(
                controller: _controller,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: '输入URL',
                  hintText: '支持书源、订阅等URL',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return '请输入URL';
                  }
                  if (Uri.tryParse(value.trim())?.isAbsolute != true) {
                    return '请输入有效的URL';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              const Text('仅导入可信来源的链接。书源和订阅规则可能包含脚本。'),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                icon: const Icon(Icons.download_outlined),
                label: const Text('导入'),
                onPressed: _handleImport,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _handleImport() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final url = _controller.text.trim();
    final importService = context.read<ImportService>();
    importService.importFromUrl(url);

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已开始导入')));

    Navigator.pop(context);
  }
}
