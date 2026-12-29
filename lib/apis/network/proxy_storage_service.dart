import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/apis/network/proxy_config.dart';
import 'package:legado_ios/utils/logger.dart';

/// 代理配置持久化服务
///
/// 职责:
/// - 保存和加载代理配置列表
/// - 加密存储敏感信息(密码)
/// - 处理数据迁移和向后兼容性
///
/// 存储格式:
/// - key: 'proxy_configs'
/// - value: JSON数组字符串,每个元素是加密后的ProxyConfig
///
/// 密码加密方案:
/// - 使用简单的XOR加密(混淆级别,非真正安全加密)
/// - 密钥从设备ID派生,每个设备使用不同密钥
/// - 未来可升级到flutter_secure_storage
class ProxyStorageService {
  static const String _storageKey = 'proxy_configs_v1';
  static const String _deviceKeyStorageKey = 'proxy_device_key';

  /// 保存代理配置列表
  ///
  /// [proxies] 要保存的代理配置列表
  /// 返回是否保存成功
  static Future<bool> saveProxies(List<ProxyConfig> proxies) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final deviceKey = await _getOrCreateDeviceKey(prefs);

      // 加密密码并序列化
      final encryptedProxies = proxies.map((proxy) {
        return _encryptProxy(proxy, deviceKey);
      }).toList();

      // 转换为JSON字符串
      final jsonList = encryptedProxies.map((p) => p.toJson()).toList();
      final jsonString = jsonEncode(jsonList);

      // 保存到SharedPreferences
      final success = await prefs.setString(_storageKey, jsonString);

      if (success) {
        AppLogger.instance.debug(
          '[ProxyStorageService] 保存了 ${proxies.length} 个代理配置',
        );
      } else {
        AppLogger.instance.error('[ProxyStorageService] 保存失败');
      }

      return success;
    } catch (e) {
      AppLogger.instance.debug('[ProxyStorageService] 保存代理配置时出错: $e');
      return false;
    }
  }

  /// 加载代理配置列表
  ///
  /// 返回代理配置列表,如果加载失败或无数据则返回空列表
  static Future<List<ProxyConfig>> loadProxies() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString(_storageKey);

      if (jsonString == null || jsonString.isEmpty) {
        AppLogger.instance.debug('[ProxyStorageService] 未找到保存的代理配置');
        return [];
      }

      final deviceKey = await _getOrCreateDeviceKey(prefs);

      // 解析JSON数组
      final jsonList = jsonDecode(jsonString) as List<dynamic>;

      // 反序列化并解密密码
      final proxies = jsonList.map((json) {
        final proxy = ProxyConfig.fromJson(json as Map<String, dynamic>);
        return _decryptProxy(proxy, deviceKey);
      }).toList();

      AppLogger.instance.debug(
        '[ProxyStorageService] 加载了 ${proxies.length} 个代理配置',
      );
      return proxies;
    } catch (e) {
      AppLogger.instance.debug('[ProxyStorageService] 加载代理配置时出错: $e');
      return [];
    }
  }

  /// 清除所有保存的代理配置
  ///
  /// 返回是否清除成功
  static Future<bool> clearProxies() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final success = await prefs.remove(_storageKey);

      if (success) {
        AppLogger.instance.debug('[ProxyStorageService] 已清除所有保存的代理配置');
      }

      return success;
    } catch (e) {
      AppLogger.instance.debug('[ProxyStorageService] 清除代理配置时出错: $e');
      return false;
    }
  }

  /// 获取或创建设备密钥
  ///
  /// 设备密钥用于加密代理密码,每个设备使用不同的密钥。
  /// 首次运行时生成并保存,后续从SharedPreferences读取。
  static Future<String> _getOrCreateDeviceKey(SharedPreferences prefs) async {
    var deviceKey = prefs.getString(_deviceKeyStorageKey);

    if (deviceKey == null || deviceKey.isEmpty) {
      // 生成新的设备密钥(使用当前时间戳和随机数)
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final randomValue = timestamp.hashCode;
      deviceKey = md5
          .convert(utf8.encode('$timestamp-$randomValue-proxy-key'))
          .toString();

      if (!await prefs.setString(_deviceKeyStorageKey, deviceKey)) {
        throw StateError('代理配置未保存');
      }
      AppLogger.instance.debug('[ProxyStorageService] 生成新的设备密钥');
    }

    return deviceKey;
  }

  /// 加密代理配置的密码字段
  ///
  /// 使用简单的XOR加密(基于设备密钥)进行混淆。
  /// 注意:这不是真正的安全加密,仅用于防止明文存储。
  static ProxyConfig _encryptProxy(ProxyConfig proxy, String deviceKey) {
    if (proxy.password == null || proxy.password!.isEmpty) {
      return proxy;
    }

    final encryptedPassword = _xorEncrypt(proxy.password!, deviceKey);

    return proxy.copyWith(password: encryptedPassword);
  }

  /// 解密代理配置的密码字段
  static ProxyConfig _decryptProxy(ProxyConfig proxy, String deviceKey) {
    if (proxy.password == null || proxy.password!.isEmpty) {
      return proxy;
    }

    final decryptedPassword = _xorDecrypt(proxy.password!, deviceKey);

    return proxy.copyWith(password: decryptedPassword);
  }

  /// XOR加密(简单混淆)
  ///
  /// 将明文与密钥进行XOR运算,然后Base64编码。
  /// XOR是对称加密,同一个函数既用于加密也用于解密。
  static String _xorEncrypt(String plaintext, String key) {
    final plaintextBytes = utf8.encode(plaintext);
    final keyBytes = utf8.encode(key);
    final encryptedBytes = <int>[];

    for (var i = 0; i < plaintextBytes.length; i++) {
      encryptedBytes.add(plaintextBytes[i] ^ keyBytes[i % keyBytes.length]);
    }

    return base64Encode(encryptedBytes);
  }

  /// XOR解密
  ///
  /// 将Base64编码的密文解码,然后与密钥进行XOR运算。
  static String _xorDecrypt(String ciphertext, String key) {
    try {
      final encryptedBytes = base64Decode(ciphertext);
      final keyBytes = utf8.encode(key);
      final decryptedBytes = <int>[];

      for (var i = 0; i < encryptedBytes.length; i++) {
        decryptedBytes.add(encryptedBytes[i] ^ keyBytes[i % keyBytes.length]);
      }

      return utf8.decode(decryptedBytes);
    } catch (e) {
      AppLogger.instance.error('[ProxyStorageService] 解密失败: $e');
      // 解密失败时返回空字符串(可能是旧版本数据)
      return '';
    }
  }

  /// 检查是否有保存的代理配置
  ///
  /// 返回true表示存在保存的数据
  static Future<bool> hasStoredProxies() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.containsKey(_storageKey);
    } catch (e) {
      AppLogger.instance.debug('[ProxyStorageService] 检查存储时出错: $e');
      return false;
    }
  }

  /// 获取保存的代理数量(不完整加载)
  ///
  /// 仅解析JSON获取数量,不进行完整的反序列化。
  /// 用于快速检查是否有数据。
  static Future<int> getStoredProxyCount() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString(_storageKey);

      if (jsonString == null || jsonString.isEmpty) {
        return 0;
      }

      final jsonList = jsonDecode(jsonString) as List<dynamic>;
      return jsonList.length;
    } catch (e) {
      AppLogger.instance.debug('[ProxyStorageService] 获取代理数量时出错: $e');
      return 0;
    }
  }

  /// 数据迁移(如果需要从旧版本升级)
  ///
  /// 预留接口,用于未来版本的数据格式升级。
  static Future<bool> migrateIfNeeded() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // 检查是否有旧版本的数据(假设旧版本使用'proxy_configs'作为key)
      final oldData = prefs.getString('proxy_configs');
      if (oldData != null && !prefs.containsKey(_storageKey)) {
        AppLogger.instance.debug('[ProxyStorageService] 发现旧版本数据,开始迁移...');

        // 简单迁移:直接复制到新key
        if (!await prefs.setString(_storageKey, oldData)) return false;
        await prefs.remove('proxy_configs');

        AppLogger.instance.debug('[ProxyStorageService] 数据迁移完成');
        return true;
      }

      return false;
    } catch (e) {
      AppLogger.instance.error('[ProxyStorageService] 数据迁移失败: $e');
      return false;
    }
  }
}
