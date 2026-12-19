// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'login_ui.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

LoginUi _$LoginUiFromJson(Map<String, dynamic> json) => LoginUi(
  type: json['type'] as String? ?? 'form',
  title: json['title'] as String?,
  description: json['description'] as String?,
  fields: (json['fields'] as List<dynamic>?)
      ?.map((e) => LoginField.fromJson(e as Map<String, dynamic>))
      .toList(),
  submitText: json['submitText'] as String?,
  submitUrl: json['submitUrl'] as String?,
  submitMethod: json['submitMethod'] as String?,
  webviewUrl: json['webviewUrl'] as String?,
  verifyJs: json['verifyJs'] as String?,
);

Map<String, dynamic> _$LoginUiToJson(LoginUi instance) => <String, dynamic>{
  'type': instance.type,
  'title': instance.title,
  'description': instance.description,
  'fields': instance.fields?.map((e) => e.toJson()).toList(),
  'submitText': instance.submitText,
  'submitUrl': instance.submitUrl,
  'submitMethod': instance.submitMethod,
  'webviewUrl': instance.webviewUrl,
  'verifyJs': instance.verifyJs,
};

LoginField _$LoginFieldFromJson(Map<String, dynamic> json) => LoginField(
  name: json['name'] as String,
  label: json['label'] as String,
  type: json['type'] as String? ?? 'text',
  placeholder: json['placeholder'] as String?,
  defaultValue: json['defaultValue'] as String?,
  required: json['required'] as bool? ?? false,
  pattern: json['pattern'] as String?,
  errorMessage: json['errorMessage'] as String?,
  minLength: (json['minLength'] as num?)?.toInt(),
  maxLength: (json['maxLength'] as num?)?.toInt(),
  options: (json['options'] as List<dynamic>?)
      ?.map((e) => LoginFieldOption.fromJson(e as Map<String, dynamic>))
      .toList(),
  helpText: json['helpText'] as String?,
);

Map<String, dynamic> _$LoginFieldToJson(LoginField instance) =>
    <String, dynamic>{
      'name': instance.name,
      'label': instance.label,
      'type': instance.type,
      'placeholder': instance.placeholder,
      'defaultValue': instance.defaultValue,
      'required': instance.required,
      'pattern': instance.pattern,
      'errorMessage': instance.errorMessage,
      'minLength': instance.minLength,
      'maxLength': instance.maxLength,
      'options': instance.options?.map((e) => e.toJson()).toList(),
      'helpText': instance.helpText,
    };

LoginFieldOption _$LoginFieldOptionFromJson(Map<String, dynamic> json) =>
    LoginFieldOption(
      label: json['label'] as String,
      value: json['value'] as String,
    );

Map<String, dynamic> _$LoginFieldOptionToJson(LoginFieldOption instance) =>
    <String, dynamic>{'label': instance.label, 'value': instance.value};
