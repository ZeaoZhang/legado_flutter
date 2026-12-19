import 'dart:convert';
import 'dart:typed_data';
import 'package:pointycastle/export.dart';

/// 摘要和 HMAC 工具类
/// 对齐 legado Android 的 JsEncodeUtils
class DigestUtils {
  /// 生成摘要的十六进制字符串
  /// 对齐 legado Android: DigestUtil.digester(algorithm).digestHex(data)
  static String digestHex(String data, String algorithm) {
    final bytes = utf8.encode(data);
    final digest = _createDigest(algorithm);
    final result = digest.process(Uint8List.fromList(bytes));
    return _bytesToHex(result);
  }

  /// 生成摘要的 Base64 字符串
  /// 对齐 legado Android: Base64.encodeToString(DigestUtil.digester(algorithm).digest(data))
  static String digestBase64(String data, String algorithm) {
    final bytes = utf8.encode(data);
    final digest = _createDigest(algorithm);
    final result = digest.process(Uint8List.fromList(bytes));
    return base64Encode(result);
  }

  /// HMAC 十六进制
  /// 对齐 legado Android: HMac(algorithm, key.toByteArray()).digestHex(data)
  static String hmacHex(String data, String algorithm, String key) {
    final result = _hmac(data, algorithm, key);
    return _bytesToHex(result);
  }

  /// HMAC Base64
  /// 对齐 legado Android: Base64.encodeToString(HMac(algorithm, key.toByteArray()).digest(data))
  static String hmacBase64(String data, String algorithm, String key) {
    final result = _hmac(data, algorithm, key);
    return base64Encode(result);
  }

  /// 执行 HMAC 运算
  static Uint8List _hmac(String data, String algorithm, String key) {
    final dataBytes = Uint8List.fromList(utf8.encode(data));
    final keyBytes = Uint8List.fromList(utf8.encode(key));

    final hmac = _createHmac(algorithm);
    hmac.init(KeyParameter(keyBytes));

    return hmac.process(dataBytes);
  }

  /// 创建摘要算法实例
  static Digest _createDigest(String algorithm) {
    final upper = algorithm.toUpperCase().replaceAll('-', '');

    switch (upper) {
      case 'MD5':
        return MD5Digest();
      case 'SHA1':
      case 'SHA':
        return SHA1Digest();
      case 'SHA224':
        return SHA224Digest();
      case 'SHA256':
        return SHA256Digest();
      case 'SHA384':
        return SHA384Digest();
      case 'SHA512':
        return SHA512Digest();
      case 'SHA512224':
        return SHA512tDigest(224);
      case 'SHA512256':
        return SHA512tDigest(256);
      case 'SHA3224':
        return SHA3Digest(224);
      case 'SHA3256':
        return SHA3Digest(256);
      case 'SHA3384':
        return SHA3Digest(384);
      case 'SHA3512':
        return SHA3Digest(512);
      case 'RIPEMD128':
        return RIPEMD128Digest();
      case 'RIPEMD160':
        return RIPEMD160Digest();
      case 'RIPEMD256':
        return RIPEMD256Digest();
      case 'RIPEMD320':
        return RIPEMD320Digest();
      case 'WHIRLPOOL':
        return WhirlpoolDigest();
      case 'TIGER':
        return TigerDigest();
      case 'BLAKE2B':
        return Blake2bDigest();
      default:
        throw UnsupportedError('Unsupported digest algorithm: $algorithm');
    }
  }

  /// 创建 HMAC 实例
  static HMac _createHmac(String algorithm) {
    // 从算法名称中提取摘要类型
    // 支持格式: HmacSHA256, HMAC-SHA-256, HmacMD5 等
    final upper = algorithm
        .toUpperCase()
        .replaceAll('-', '')
        .replaceAll('HMAC', '');

    Digest digest;
    int blockLength;

    if (upper.contains('MD5')) {
      digest = MD5Digest();
      blockLength = 64;
    } else if (upper.contains('SHA512') || upper == 'SHA512') {
      digest = SHA512Digest();
      blockLength = 128;
    } else if (upper.contains('SHA384') || upper == 'SHA384') {
      digest = SHA384Digest();
      blockLength = 128;
    } else if (upper.contains('SHA256') || upper == 'SHA256') {
      digest = SHA256Digest();
      blockLength = 64;
    } else if (upper.contains('SHA224') || upper == 'SHA224') {
      digest = SHA224Digest();
      blockLength = 64;
    } else if (upper.contains('SHA1') || upper == 'SHA1' || upper == 'SHA') {
      digest = SHA1Digest();
      blockLength = 64;
    } else if (upper.contains('SHA3512')) {
      digest = SHA3Digest(512);
      blockLength = 72;
    } else if (upper.contains('SHA3384')) {
      digest = SHA3Digest(384);
      blockLength = 104;
    } else if (upper.contains('SHA3256')) {
      digest = SHA3Digest(256);
      blockLength = 136;
    } else if (upper.contains('SHA3224')) {
      digest = SHA3Digest(224);
      blockLength = 144;
    } else {
      throw UnsupportedError('Unsupported HMAC algorithm: $algorithm');
    }

    return HMac(digest, blockLength);
  }

  /// 字节数组转十六进制字符串
  static String _bytesToHex(Uint8List bytes) {
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
