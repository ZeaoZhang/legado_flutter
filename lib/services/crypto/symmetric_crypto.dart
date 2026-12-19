import 'dart:convert';
import 'dart:typed_data';
import 'package:encrypt/encrypt.dart' as encrypt_lib;
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/desede_engine.dart';
import 'package:pointycastle/block/modes/cbc.dart';
import 'package:pointycastle/block/modes/ecb.dart';

/// 对称加密服务
/// 对齐 legado Android 的 SymmetricCryptoAndroid
///
/// 支持的算法:
/// - AES/CBC/PKCS5Padding (默认)
/// - AES/ECB/PKCS5Padding
/// - AES/CTR/NoPadding
/// - DES/CBC/PKCS5Padding (通过 3DES 模拟)
/// - DESede/CBC/PKCS5Padding (3DES)
class SymmetricCrypto {
  final String transformation;
  final Uint8List key;
  final Uint8List? iv;

  /// 解析后的算法组件
  late final String _algorithm;
  late final String _mode;
  late final String _padding;

  SymmetricCrypto(this.transformation, this.key, [this.iv]) {
    _parseTransformation();
  }

  /// 解析 transformation 字符串
  /// 格式: Algorithm/Mode/Padding
  void _parseTransformation() {
    final parts = transformation.split('/');
    _algorithm = parts.isNotEmpty ? parts[0].toUpperCase() : 'AES';
    _mode = parts.length > 1 ? parts[1].toUpperCase() : 'CBC';
    _padding = parts.length > 2 ? parts[2].toUpperCase() : 'PKCS5PADDING';
  }

  /// 加密数据
  Uint8List encrypt(dynamic data) {
    final bytes = _toBytes(data);

    if (_algorithm == 'AES') {
      return _aesEncrypt(bytes);
    } else if (_algorithm == 'DES') {
      return _desEncrypt(bytes);
    } else if (_algorithm == 'DESEDE' ||
        _algorithm == '3DES' ||
        _algorithm == 'TRIPLEDES') {
      return _tripleDesEncrypt(bytes);
    }

    throw UnsupportedError('Unsupported algorithm: $_algorithm');
  }

  /// 解密数据
  Uint8List decrypt(dynamic data) {
    final bytes = _toDecryptBytes(data);

    if (_algorithm == 'AES') {
      return _aesDecrypt(bytes);
    } else if (_algorithm == 'DES') {
      return _desDecrypt(bytes);
    } else if (_algorithm == 'DESEDE' ||
        _algorithm == '3DES' ||
        _algorithm == 'TRIPLEDES') {
      return _tripleDesDecrypt(bytes);
    }

    throw UnsupportedError('Unsupported algorithm: $_algorithm');
  }

  /// 加密并返回 Base64 字符串
  String encryptBase64(dynamic data) {
    return base64Encode(encrypt(data));
  }

  /// 加密并返回 Hex 字符串
  String encryptHex(dynamic data) {
    return encrypt(data).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// 解密并返回字符串
  String decryptStr(dynamic data) {
    return utf8.decode(decrypt(data), allowMalformed: true);
  }

  // ============================================================================
  // AES 加解密
  // ============================================================================

  Uint8List _aesEncrypt(Uint8List data) {
    final keyObj = encrypt_lib.Key(key);
    final ivObj = iv != null
        ? encrypt_lib.IV(iv!)
        : encrypt_lib.IV.allZerosOfLength(16);

    final encrypter = encrypt_lib.Encrypter(
      encrypt_lib.AES(keyObj, mode: _getAesMode(), padding: _getAesPadding()),
    );

    return encrypter.encryptBytes(data.toList(), iv: ivObj).bytes;
  }

  Uint8List _aesDecrypt(Uint8List data) {
    final keyObj = encrypt_lib.Key(key);
    final ivObj = iv != null
        ? encrypt_lib.IV(iv!)
        : encrypt_lib.IV.allZerosOfLength(16);

    final encrypter = encrypt_lib.Encrypter(
      encrypt_lib.AES(keyObj, mode: _getAesMode(), padding: _getAesPadding()),
    );

    return Uint8List.fromList(
      encrypter.decryptBytes(encrypt_lib.Encrypted(data), iv: ivObj),
    );
  }

  encrypt_lib.AESMode _getAesMode() {
    switch (_mode) {
      case 'CBC':
        return encrypt_lib.AESMode.cbc;
      case 'ECB':
        return encrypt_lib.AESMode.ecb;
      case 'CTR':
        return encrypt_lib.AESMode.ctr;
      case 'CFB':
      case 'CFB64':
        return encrypt_lib.AESMode.cfb64;
      case 'OFB':
      case 'OFB64':
        return encrypt_lib.AESMode.ofb64;
      case 'GCM':
        return encrypt_lib.AESMode.gcm;
      case 'SIC':
        return encrypt_lib.AESMode.sic;
      default:
        return encrypt_lib.AESMode.cbc;
    }
  }

  String? _getAesPadding() {
    if (_padding.contains('NOPADDING')) {
      return null;
    }
    // PKCS5 和 PKCS7 在 AES 中等效
    return 'PKCS7';
  }

  // ============================================================================
  // DES 加解密 (通过 3DES 模拟，将 8 字节密钥扩展为 24 字节)
  // ============================================================================

  Uint8List _desEncrypt(Uint8List data) {
    final paddedData = _applyPadding(data, 8);
    final cipher = _createDesCipher(true);
    return _processBlocks(cipher, paddedData);
  }

  Uint8List _desDecrypt(Uint8List data) {
    final cipher = _createDesCipher(false);
    final decrypted = _processBlocks(cipher, data);
    return _removePadding(decrypted);
  }

  BlockCipher _createDesCipher(bool forEncryption) {
    // DES 使用 8 字节密钥，通过复制为 24 字节使用 3DES 实现
    final desKey = _expandDesKeyTo3Des(key);
    final keyParam = KeyParameter(desKey);

    if (_mode == 'ECB') {
      final cipher = ECBBlockCipher(DESedeEngine());
      cipher.init(forEncryption, keyParam);
      return cipher;
    } else {
      // CBC 模式
      final cbcCipher = CBCBlockCipher(DESedeEngine());
      final ivParam = iv != null ? Uint8List.fromList(iv!) : Uint8List(8);
      cbcCipher.init(forEncryption, ParametersWithIV(keyParam, ivParam));
      return cbcCipher;
    }
  }

  /// 将 DES 8 字节密钥扩展为 3DES 24 字节密钥
  /// DES(K) == 3DES(K,K,K)
  Uint8List _expandDesKeyTo3Des(Uint8List desKey) {
    if (desKey.length >= 24) return desKey;
    final expanded = Uint8List(24);
    for (var i = 0; i < 24; i++) {
      expanded[i] = desKey[i % desKey.length];
    }
    return expanded;
  }

  // ============================================================================
  // 3DES 加解密 (使用 PointyCastle DESedeEngine)
  // ============================================================================

  Uint8List _tripleDesEncrypt(Uint8List data) {
    final paddedData = _applyPadding(data, 8);
    final cipher = _createTripleDesCipher(true);
    return _processBlocks(cipher, paddedData);
  }

  Uint8List _tripleDesDecrypt(Uint8List data) {
    final cipher = _createTripleDesCipher(false);
    final decrypted = _processBlocks(cipher, data);
    return _removePadding(decrypted);
  }

  BlockCipher _createTripleDesCipher(bool forEncryption) {
    final keyParam = KeyParameter(key);

    if (_mode == 'ECB') {
      final cipher = ECBBlockCipher(DESedeEngine());
      cipher.init(forEncryption, keyParam);
      return cipher;
    } else {
      // CBC 模式
      final cbcCipher = CBCBlockCipher(DESedeEngine());
      final ivParam = iv != null ? Uint8List.fromList(iv!) : Uint8List(8);
      cbcCipher.init(forEncryption, ParametersWithIV(keyParam, ivParam));
      return cbcCipher;
    }
  }

  // ============================================================================
  // 辅助方法
  // ============================================================================

  /// 处理块加密
  Uint8List _processBlocks(BlockCipher cipher, Uint8List data) {
    final blockSize = cipher.blockSize;
    final output = Uint8List(data.length);

    for (var i = 0; i < data.length; i += blockSize) {
      cipher.processBlock(data, i, output, i);
    }

    return output;
  }

  /// PKCS5/PKCS7 填充
  Uint8List _applyPadding(Uint8List data, int blockSize) {
    if (_padding.contains('NOPADDING')) {
      return data;
    }

    final padLength = blockSize - (data.length % blockSize);
    final paddedData = Uint8List(data.length + padLength);
    paddedData.setRange(0, data.length, data);
    for (var i = data.length; i < paddedData.length; i++) {
      paddedData[i] = padLength;
    }
    return paddedData;
  }

  /// 移除 PKCS5/PKCS7 填充
  Uint8List _removePadding(Uint8List data) {
    if (_padding.contains('NOPADDING') || data.isEmpty) {
      return data;
    }

    final padLength = data.last;
    if (padLength > 0 && padLength <= data.length) {
      return data.sublist(0, data.length - padLength);
    }
    return data;
  }

  /// 转换输入数据为字节数组
  Uint8List _toBytes(dynamic data) {
    if (data is Uint8List) return data;
    if (data is List<int>) return Uint8List.fromList(data);
    if (data is String) {
      return Uint8List.fromList(utf8.encode(data));
    }
    throw ArgumentError('Unsupported data type: ${data.runtimeType}');
  }

  /// 转换加密数据为字节数组 (支持 Base64 和 Hex 自动检测)
  Uint8List _toDecryptBytes(dynamic data) {
    if (data is Uint8List) return data;
    if (data is List<int>) return Uint8List.fromList(data);
    if (data is String) {
      // 自动检测 Hex 或 Base64
      if (_isHex(data)) {
        return _hexToBytes(data);
      }
      try {
        return base64Decode(data);
      } catch (_) {
        // 如果不是 Base64，作为普通字符串处理
        return Uint8List.fromList(utf8.encode(data));
      }
    }
    throw ArgumentError('Unsupported data type: ${data.runtimeType}');
  }

  /// 检测是否为 Hex 字符串
  bool _isHex(String str) {
    return RegExp(r'^[0-9a-fA-F]+$').hasMatch(str) && str.length % 2 == 0;
  }

  /// Hex 字符串转字节数组
  Uint8List _hexToBytes(String hex) {
    final bytes = <int>[];
    for (var i = 0; i < hex.length; i += 2) {
      bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    return Uint8List.fromList(bytes);
  }
}
