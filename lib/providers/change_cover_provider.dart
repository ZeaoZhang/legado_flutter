import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/repositories/book_repository.dart';

/// 封面来源类型
enum CoverSource {
  gallery, // 从相册选择
  customUrl, // 自定义URL
  useDefault, // 使用默认封面
}

/// 更换封面状态管理
class ChangeCoverProvider extends ChangeNotifier {
  final Book book;
  final BookRepository _bookRepository = BookRepository();
  final ImagePicker _imagePicker = ImagePicker();
  final Dio _dio = Dio();

  // 当前选择的封面来源
  CoverSource _currentSource = CoverSource.customUrl;

  // 新封面URL
  String? _newCoverUrl;

  // 加载状态
  bool _isLoading = false;

  // 错误信息
  String? _errorMessage;

  // 是否可以保存
  bool _canSave = false;

  ChangeCoverProvider(this.book);

  // Getters
  CoverSource get currentSource => _currentSource;
  String? get newCoverUrl => _newCoverUrl;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get canSave => _canSave;

  /// 切换封面来源
  void switchSource(CoverSource source) {
    _currentSource = source;
    _errorMessage = null;

    // 切换来源时清空新封面（除了自定义URL）
    if (source != CoverSource.customUrl) {
      _newCoverUrl = null;
      _canSave = false;
    }

    // 如果切换到使用默认封面，直接设置为可保存
    if (source == CoverSource.useDefault) {
      _newCoverUrl = null;
      _canSave = true;
    }

    notifyListeners();
  }

  /// 从相册选择图片
  Future<void> pickFromGallery() async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      // 选择图片
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1600,
        imageQuality: 85,
      );

      if (image == null) {
        _isLoading = false;
        notifyListeners();
        return;
      }

      // 检查文件大小（限制5MB）
      final File imageFile = File(image.path);
      final fileSize = await imageFile.length();
      if (fileSize > 5 * 1024 * 1024) {
        _errorMessage = '图片大小超过5MB，请选择更小的图片';
        _isLoading = false;
        notifyListeners();
        return;
      }

      // 保存图片到应用目录
      final String savedPath = await _saveImageToLocal(imageFile);
      _newCoverUrl = savedPath;
      _canSave = true;
      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _errorMessage = '选择图片失败: ${e.toString()}';
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 保存图片到本地存储
  Future<String> _saveImageToLocal(File imageFile) async {
    try {
      final Directory appDir = await getApplicationDocumentsDirectory();
      final String coversDir = '${appDir.path}/covers';

      // 创建封面目录
      final Directory coverDir = Directory(coversDir);
      if (!await coverDir.exists()) {
        await coverDir.create(recursive: true);
      }

      // 生成唯一文件名（使用书籍URL的哈希）
      final String fileName =
          '${book.bookUrl.hashCode}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final String targetPath = '$coversDir/$fileName';

      // 复制文件
      await imageFile.copy(targetPath);

      return targetPath;
    } catch (e) {
      throw Exception('保存图片失败: ${e.toString()}');
    }
  }

  /// 设置自定义URL
  void setCustomUrl(String url) {
    _newCoverUrl = url.trim();
    _errorMessage = null;

    // 简单的URL格式验证
    if (_newCoverUrl!.isEmpty) {
      _canSave = false;
    } else if (_newCoverUrl!.startsWith('http://') ||
        _newCoverUrl!.startsWith('https://')) {
      _canSave = true;
    } else {
      _canSave = false;
      _errorMessage = '请输入有效的图片URL（以http://或https://开头）';
    }

    notifyListeners();
  }

  /// 验证图片URL是否有效
  Future<bool> validateImageUrl(String url) async {
    try {
      _isLoading = true;
      notifyListeners();

      final response = await _dio.head(
        url,
        options: Options(
          followRedirects: true,
          maxRedirects: 5,
          validateStatus: (status) => status != null && status < 400,
        ),
      );

      final contentType = response.headers.value('content-type');
      final isValid = contentType?.startsWith('image/') ?? false;

      if (!isValid) {
        _errorMessage = 'URL不是有效的图片地址';
        _canSave = false;
      } else {
        _errorMessage = null;
        _canSave = true;
      }

      _isLoading = false;
      notifyListeners();
      return isValid;
    } catch (e) {
      _errorMessage = '验证URL失败: ${e.toString()}';
      _canSave = false;
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// 保存封面
  Future<bool> saveCover() async {
    if (!_canSave) return false;

    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      String? coverUrlToSave;

      if (_currentSource == CoverSource.useDefault) {
        // 使用默认封面，清空自定义封面URL
        coverUrlToSave = null;
      } else {
        // 使用新封面URL
        coverUrlToSave = _newCoverUrl;
      }

      // 更新数据库
      final success = await _bookRepository.updateCustomCover(
        book.bookUrl,
        coverUrlToSave,
      );

      _isLoading = false;

      if (success > 0) {
        notifyListeners();
        return true;
      } else {
        _errorMessage = '更新封面失败';
        notifyListeners();
        return false;
      }
    } catch (e) {
      _errorMessage = '保存失败: ${e.toString()}';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// 恢复默认封面
  Future<bool> restoreDefaultCover() async {
    try {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();

      final success = await _bookRepository.clearCustomCover(book.bookUrl);

      _isLoading = false;

      if (success > 0) {
        _newCoverUrl = null;
        _canSave = false;
        notifyListeners();
        return true;
      } else {
        _errorMessage = '恢复默认封面失败';
        notifyListeners();
        return false;
      }
    } catch (e) {
      _errorMessage = '操作失败: ${e.toString()}';
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  @override
  void dispose() {
    _dio.close();
    super.dispose();
  }
}
