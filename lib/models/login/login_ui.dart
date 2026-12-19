import 'package:json_annotation/json_annotation.dart';

part 'login_ui.g.dart';

/// 登录UI配置模型
///
/// 用于解析书源的loginUi字段，定义自定义登录表单
/// 支持多种输入类型和验证规则
@JsonSerializable()
class LoginUi {
  /// 登录类型：form(表单), webview(网页)
  @JsonKey(name: 'type')
  final String type;

  /// 表单标题
  @JsonKey(name: 'title')
  final String? title;

  /// 表单描述
  @JsonKey(name: 'description')
  final String? description;

  /// 表单字段列表
  @JsonKey(name: 'fields')
  final List<LoginField>? fields;

  /// 提交按钮文字
  @JsonKey(name: 'submitText')
  final String? submitText;

  /// 提交URL（表单类型使用）
  @JsonKey(name: 'submitUrl')
  final String? submitUrl;

  /// 提交方法：POST, GET
  @JsonKey(name: 'submitMethod')
  final String? submitMethod;

  /// WebView URL（webview类型使用）
  @JsonKey(name: 'webviewUrl')
  final String? webviewUrl;

  /// 验证JavaScript（用于检查登录是否成功）
  @JsonKey(name: 'verifyJs')
  final String? verifyJs;

  const LoginUi({
    this.type = 'form',
    this.title,
    this.description,
    this.fields,
    this.submitText,
    this.submitUrl,
    this.submitMethod,
    this.webviewUrl,
    this.verifyJs,
  });

  factory LoginUi.fromJson(Map<String, dynamic> json) {
    try {
      return _$LoginUiFromJson(json);
    } catch (e) {
      // 如果是字符串格式，尝试解析
      return const LoginUi(type: 'form');
    }
  }

  Map<String, dynamic> toJson() => _$LoginUiToJson(this);

  /// 是否为表单类型
  bool get isForm => type == 'form';

  /// 是否为WebView类型
  bool get isWebView => type == 'webview';

  /// 验证配置是否有效
  bool get isValid {
    if (isForm) {
      return submitUrl != null && fields != null && fields!.isNotEmpty;
    } else if (isWebView) {
      return webviewUrl != null;
    }
    return false;
  }

  @override
  String toString() {
    return 'LoginUi(type: $type, title: $title, fields: ${fields?.length})';
  }
}

/// 登录表单字段
@JsonSerializable()
class LoginField {
  /// 字段名称（用于提交）
  @JsonKey(name: 'name')
  final String name;

  /// 字段标签（显示给用户）
  @JsonKey(name: 'label')
  final String label;

  /// 字段类型：text, password, email, number, checkbox, select
  @JsonKey(name: 'type')
  final String type;

  /// 占位符文本
  @JsonKey(name: 'placeholder')
  final String? placeholder;

  /// 默认值
  @JsonKey(name: 'defaultValue')
  final String? defaultValue;

  /// 是否必填
  @JsonKey(name: 'required')
  final bool required;

  /// 验证规则（正则表达式）
  @JsonKey(name: 'pattern')
  final String? pattern;

  /// 验证失败提示
  @JsonKey(name: 'errorMessage')
  final String? errorMessage;

  /// 最小长度
  @JsonKey(name: 'minLength')
  final int? minLength;

  /// 最大长度
  @JsonKey(name: 'maxLength')
  final int? maxLength;

  /// 选项列表（select类型使用）
  @JsonKey(name: 'options')
  final List<LoginFieldOption>? options;

  /// 帮助文本
  @JsonKey(name: 'helpText')
  final String? helpText;

  const LoginField({
    required this.name,
    required this.label,
    this.type = 'text',
    this.placeholder,
    this.defaultValue,
    this.required = false,
    this.pattern,
    this.errorMessage,
    this.minLength,
    this.maxLength,
    this.options,
    this.helpText,
  });

  factory LoginField.fromJson(Map<String, dynamic> json) =>
      _$LoginFieldFromJson(json);

  Map<String, dynamic> toJson() => _$LoginFieldToJson(this);

  /// 是否为密码字段
  bool get isPassword => type == 'password';

  /// 是否为选择框
  bool get isSelect => type == 'select';

  /// 是否为复选框
  bool get isCheckbox => type == 'checkbox';

  /// 验证输入值
  String? validate(String? value) {
    // 必填验证
    if (required && (value == null || value.isEmpty)) {
      return errorMessage ?? '$label不能为空';
    }

    if (value == null || value.isEmpty) {
      return null;
    }

    // 长度验证
    if (minLength != null && value.length < minLength!) {
      return errorMessage ?? '$label长度不能少于$minLength个字符';
    }
    if (maxLength != null && value.length > maxLength!) {
      return errorMessage ?? '$label长度不能超过$maxLength个字符';
    }

    // 正则验证
    if (pattern != null) {
      final regex = RegExp(pattern!);
      if (!regex.hasMatch(value)) {
        return errorMessage ?? '$label格式不正确';
      }
    }

    // 类型验证
    if (type == 'email') {
      final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
      if (!emailRegex.hasMatch(value)) {
        return errorMessage ?? '请输入有效的邮箱地址';
      }
    } else if (type == 'number') {
      if (int.tryParse(value) == null) {
        return errorMessage ?? '请输入有效的数字';
      }
    }

    return null;
  }

  @override
  String toString() {
    return 'LoginField(name: $name, label: $label, type: $type)';
  }
}

/// 登录字段选项（用于select类型）
@JsonSerializable()
class LoginFieldOption {
  /// 选项标签（显示给用户）
  @JsonKey(name: 'label')
  final String label;

  /// 选项值（提交时使用）
  @JsonKey(name: 'value')
  final String value;

  const LoginFieldOption({required this.label, required this.value});

  factory LoginFieldOption.fromJson(Map<String, dynamic> json) =>
      _$LoginFieldOptionFromJson(json);

  Map<String, dynamic> toJson() => _$LoginFieldOptionToJson(this);

  @override
  String toString() {
    return 'LoginFieldOption(label: $label, value: $value)';
  }
}

/// 登录状态
enum LoginStatus {
  /// 未登录
  notLoggedIn,

  /// 登录中
  loggingIn,

  /// 已登录
  loggedIn,

  /// 登录失败
  failed,

  /// 需要验证码
  needCaptcha,
}

/// 登录结果
class LoginResult {
  /// 是否成功
  final bool success;

  /// 状态
  final LoginStatus status;

  /// 消息
  final String? message;

  /// Cookie（成功时返回）
  final String? cookie;

  /// 错误信息
  final String? error;

  /// 额外数据
  final Map<String, dynamic>? data;

  const LoginResult({
    required this.success,
    required this.status,
    this.message,
    this.cookie,
    this.error,
    this.data,
  });

  /// 成功结果
  factory LoginResult.success({
    String? cookie,
    String? message,
    Map<String, dynamic>? data,
  }) {
    return LoginResult(
      success: true,
      status: LoginStatus.loggedIn,
      cookie: cookie,
      message: message ?? '登录成功',
      data: data,
    );
  }

  /// 失败结果
  factory LoginResult.failure({
    String? error,
    String? message,
    LoginStatus? status,
  }) {
    return LoginResult(
      success: false,
      status: status ?? LoginStatus.failed,
      error: error,
      message: message ?? '登录失败',
    );
  }

  /// 需要验证码
  factory LoginResult.needCaptcha({String? message}) {
    return LoginResult(
      success: false,
      status: LoginStatus.needCaptcha,
      message: message ?? '需要验证码',
    );
  }

  @override
  String toString() {
    return 'LoginResult(success: $success, status: $status, message: $message)';
  }
}
