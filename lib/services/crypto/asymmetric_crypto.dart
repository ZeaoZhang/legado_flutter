import 'dart:convert';
import 'dart:typed_data';
import 'package:pointycastle/export.dart';
import 'package:pointycastle/asn1/asn1_parser.dart';
import 'package:pointycastle/asn1/primitives/asn1_sequence.dart';
import 'package:pointycastle/asn1/primitives/asn1_integer.dart';
import 'package:pointycastle/asn1/primitives/asn1_bit_string.dart';
import 'package:pointycastle/asn1/primitives/asn1_octet_string.dart';

/// 非对称加密服务 (RSA)
/// 对齐 legado Android 的 AsymmetricCrypto
///
/// 支持的算法:
/// - RSA/ECB/PKCS1Padding (默认)
/// - RSA/ECB/OAEPWithSHA-1AndMGF1Padding
/// - RSA/ECB/OAEPWithSHA-256AndMGF1Padding
class AsymmetricCrypto {
  final String transformation;
  final RSAPublicKey? publicKey;
  final RSAPrivateKey? privateKey;

  /// 解析后的算法组件
  late final String _padding;

  AsymmetricCrypto(this.transformation, this.publicKey, this.privateKey) {
    _parseTransformation();
  }

  /// 从 PEM 格式创建
  factory AsymmetricCrypto.fromPem(
    String transformation,
    String? publicKeyPem,
    String? privateKeyPem,
  ) {
    RSAPublicKey? pubKey;
    RSAPrivateKey? privKey;

    if (publicKeyPem != null && publicKeyPem.isNotEmpty) {
      pubKey = _parsePublicKeyPem(publicKeyPem);
    }

    if (privateKeyPem != null && privateKeyPem.isNotEmpty) {
      privKey = _parsePrivateKeyPem(privateKeyPem);
    }

    return AsymmetricCrypto(transformation, pubKey, privKey);
  }

  /// 从 Base64 编码的 DER 格式创建
  factory AsymmetricCrypto.fromBase64(
    String transformation,
    String? publicKeyBase64,
    String? privateKeyBase64,
  ) {
    RSAPublicKey? pubKey;
    RSAPrivateKey? privKey;

    if (publicKeyBase64 != null && publicKeyBase64.isNotEmpty) {
      final bytes = base64Decode(publicKeyBase64);
      pubKey = _parsePublicKeyDer(bytes);
    }

    if (privateKeyBase64 != null && privateKeyBase64.isNotEmpty) {
      final bytes = base64Decode(privateKeyBase64);
      privKey = _parsePrivateKeyDer(bytes);
    }

    return AsymmetricCrypto(transformation, pubKey, privKey);
  }

  /// 解析 transformation 字符串
  void _parseTransformation() {
    final parts = transformation.split('/');
    _padding = parts.length > 2 ? parts[2].toUpperCase() : 'PKCS1PADDING';
  }

  /// 使用公钥加密
  Uint8List encrypt(dynamic data) {
    if (publicKey == null) {
      throw StateError('Public key not set');
    }

    final bytes = _toBytes(data);
    final cipher = _createCipher(true);
    cipher.init(true, PublicKeyParameter<RSAPublicKey>(publicKey!));

    return cipher.process(bytes);
  }

  /// 使用私钥解密
  Uint8List decrypt(dynamic data) {
    if (privateKey == null) {
      throw StateError('Private key not set');
    }

    final bytes = _toDecryptBytes(data);
    final cipher = _createCipher(false);
    cipher.init(false, PrivateKeyParameter<RSAPrivateKey>(privateKey!));

    return cipher.process(bytes);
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

  /// 创建加密/解密器
  AsymmetricBlockCipher _createCipher(bool forEncryption) {
    final rsaEngine = RSAEngine();

    if (_padding.contains('OAEP')) {
      // OAEP 填充
      Digest digest;
      if (_padding.contains('SHA-256') || _padding.contains('SHA256')) {
        digest = SHA256Digest();
      } else {
        digest = SHA1Digest();
      }
      return OAEPEncoding.withCustomDigest(() => digest, rsaEngine);
    } else {
      // PKCS1 填充 (默认)
      return PKCS1Encoding(rsaEngine);
    }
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
        return Uint8List.fromList(utf8.encode(data));
      }
    }
    throw ArgumentError('Unsupported data type: ${data.runtimeType}');
  }

  bool _isHex(String str) {
    return RegExp(r'^[0-9a-fA-F]+$').hasMatch(str) && str.length % 2 == 0;
  }

  Uint8List _hexToBytes(String hex) {
    final bytes = <int>[];
    for (var i = 0; i < hex.length; i += 2) {
      bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }
    return Uint8List.fromList(bytes);
  }

  // ============================================================================
  // 密钥解析
  // ============================================================================

  /// 解析 PEM 格式公钥
  static RSAPublicKey _parsePublicKeyPem(String pem) {
    // 移除 PEM 头尾和换行
    final base64 = pem
        .replaceAll('-----BEGIN PUBLIC KEY-----', '')
        .replaceAll('-----END PUBLIC KEY-----', '')
        .replaceAll('-----BEGIN RSA PUBLIC KEY-----', '')
        .replaceAll('-----END RSA PUBLIC KEY-----', '')
        .replaceAll(RegExp(r'\s'), '');

    final bytes = base64Decode(base64);
    return _parsePublicKeyDer(bytes);
  }

  /// 解析 DER 格式公钥
  static RSAPublicKey _parsePublicKeyDer(Uint8List bytes) {
    final asn1Parser = ASN1Parser(bytes);
    final topLevelSeq = asn1Parser.nextObject() as ASN1Sequence;

    // 尝试解析 X.509 SubjectPublicKeyInfo 格式
    if (topLevelSeq.elements != null && topLevelSeq.elements!.length >= 2) {
      final first = topLevelSeq.elements![0];
      if (first is ASN1Sequence) {
        // X.509 格式
        final bitString = topLevelSeq.elements![1] as ASN1BitString;
        final publicKeyParser = ASN1Parser(
          Uint8List.fromList(bitString.stringValues!),
        );
        final publicKeySeq = publicKeyParser.nextObject() as ASN1Sequence;
        return _parsePublicKeyFromSequence(publicKeySeq);
      }
    }

    // PKCS#1 格式 (直接是 n 和 e)
    return _parsePublicKeyFromSequence(topLevelSeq);
  }

  static RSAPublicKey _parsePublicKeyFromSequence(ASN1Sequence seq) {
    final modulus = (seq.elements![0] as ASN1Integer).integer!;
    final exponent = (seq.elements![1] as ASN1Integer).integer!;
    return RSAPublicKey(modulus, exponent);
  }

  /// 解析 PEM 格式私钥
  static RSAPrivateKey _parsePrivateKeyPem(String pem) {
    final base64 = pem
        .replaceAll('-----BEGIN PRIVATE KEY-----', '')
        .replaceAll('-----END PRIVATE KEY-----', '')
        .replaceAll('-----BEGIN RSA PRIVATE KEY-----', '')
        .replaceAll('-----END RSA PRIVATE KEY-----', '')
        .replaceAll(RegExp(r'\s'), '');

    final bytes = base64Decode(base64);
    return _parsePrivateKeyDer(bytes);
  }

  /// 解析 DER 格式私钥
  static RSAPrivateKey _parsePrivateKeyDer(Uint8List bytes) {
    final asn1Parser = ASN1Parser(bytes);
    final topLevelSeq = asn1Parser.nextObject() as ASN1Sequence;

    // 检查是否是 PKCS#8 格式
    if (topLevelSeq.elements != null && topLevelSeq.elements!.length >= 3) {
      final first = topLevelSeq.elements![0];
      if (first is ASN1Integer && first.integer == BigInt.zero) {
        final second = topLevelSeq.elements![1];
        if (second is ASN1Sequence) {
          // PKCS#8 格式
          final octetString = topLevelSeq.elements![2] as ASN1OctetString;
          final privateKeyParser = ASN1Parser(
            Uint8List.fromList(octetString.octets!),
          );
          final privateKeySeq = privateKeyParser.nextObject() as ASN1Sequence;
          return _parsePrivateKeyFromSequence(privateKeySeq);
        }
      }
    }

    // PKCS#1 格式
    return _parsePrivateKeyFromSequence(topLevelSeq);
  }

  static RSAPrivateKey _parsePrivateKeyFromSequence(ASN1Sequence seq) {
    // PKCS#1 私钥格式:
    // RSAPrivateKey ::= SEQUENCE {
    //   version           INTEGER,
    //   modulus           INTEGER,  -- n
    //   publicExponent    INTEGER,  -- e
    //   privateExponent   INTEGER,  -- d
    //   prime1            INTEGER,  -- p
    //   prime2            INTEGER,  -- q
    //   exponent1         INTEGER,  -- d mod (p-1)
    //   exponent2         INTEGER,  -- d mod (q-1)
    //   coefficient       INTEGER,  -- (inverse of q) mod p
    // }
    final elements = seq.elements!;

    final modulus = (elements[1] as ASN1Integer).integer!;
    final privateExponent = (elements[3] as ASN1Integer).integer!;
    final p = (elements[4] as ASN1Integer).integer!;
    final q = (elements[5] as ASN1Integer).integer!;

    return RSAPrivateKey(modulus, privateExponent, p, q);
  }
}

/// RSA 签名服务
/// 对齐 legado Android 的 Sign 类
class Sign {
  final RSAPrivateKey? privateKey;
  final RSAPublicKey? publicKey;
  final String algorithm;

  Sign._(this.algorithm, this.privateKey, this.publicKey);

  /// 创建签名实例
  /// [algorithm] 支持: MD5withRSA, SHA1withRSA, SHA256withRSA, SHA384withRSA, SHA512withRSA
  factory Sign(
    String algorithm, {
    RSAPrivateKey? privateKey,
    RSAPublicKey? publicKey,
  }) {
    return Sign._(algorithm.toUpperCase(), privateKey, publicKey);
  }

  /// 从 Base64 密钥创建
  factory Sign.fromBase64(
    String algorithm,
    String? privateKeyBase64,
    String? publicKeyBase64,
  ) {
    RSAPrivateKey? privKey;
    RSAPublicKey? pubKey;

    if (privateKeyBase64 != null && privateKeyBase64.isNotEmpty) {
      final bytes = base64Decode(privateKeyBase64);
      privKey = AsymmetricCrypto._parsePrivateKeyDer(bytes);
    }

    if (publicKeyBase64 != null && publicKeyBase64.isNotEmpty) {
      final bytes = base64Decode(publicKeyBase64);
      pubKey = AsymmetricCrypto._parsePublicKeyDer(bytes);
    }

    return Sign._(algorithm.toUpperCase(), privKey, pubKey);
  }

  /// 签名数据
  Uint8List sign(dynamic data) {
    if (privateKey == null) {
      throw StateError('Private key not set for signing');
    }

    final bytes = _toBytes(data);
    final signer = _createSigner();

    signer.init(true, PrivateKeyParameter<RSAPrivateKey>(privateKey!));
    final signature = signer.generateSignature(bytes) as RSASignature;

    return signature.bytes;
  }

  /// 签名并返回 Base64
  String signBase64(dynamic data) {
    return base64Encode(sign(data));
  }

  /// 签名并返回 Hex
  String signHex(dynamic data) {
    return sign(data).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// 验证签名
  bool verify(dynamic data, dynamic signature) {
    if (publicKey == null) {
      throw StateError('Public key not set for verification');
    }

    final dataBytes = _toBytes(data);
    final sigBytes = _toSignatureBytes(signature);

    final signer = _createSigner();
    signer.init(false, PublicKeyParameter<RSAPublicKey>(publicKey!));

    return signer.verifySignature(dataBytes, RSASignature(sigBytes));
  }

  /// 创建签名器
  Signer _createSigner() {
    Digest digest;

    if (algorithm.contains('MD5')) {
      digest = MD5Digest();
    } else if (algorithm.contains('SHA512')) {
      digest = SHA512Digest();
    } else if (algorithm.contains('SHA384')) {
      digest = SHA384Digest();
    } else if (algorithm.contains('SHA256')) {
      digest = SHA256Digest();
    } else if (algorithm.contains('SHA1') || algorithm.contains('SHA-1')) {
      digest = SHA1Digest();
    } else {
      // 默认 SHA256
      digest = SHA256Digest();
    }

    return RSASigner(digest, '');
  }

  Uint8List _toBytes(dynamic data) {
    if (data is Uint8List) return data;
    if (data is List<int>) return Uint8List.fromList(data);
    if (data is String) {
      return Uint8List.fromList(utf8.encode(data));
    }
    throw ArgumentError('Unsupported data type: ${data.runtimeType}');
  }

  Uint8List _toSignatureBytes(dynamic signature) {
    if (signature is Uint8List) return signature;
    if (signature is List<int>) return Uint8List.fromList(signature);
    if (signature is String) {
      // 尝试 Hex
      if (RegExp(r'^[0-9a-fA-F]+$').hasMatch(signature) &&
          signature.length % 2 == 0) {
        final bytes = <int>[];
        for (var i = 0; i < signature.length; i += 2) {
          bytes.add(int.parse(signature.substring(i, i + 2), radix: 16));
        }
        return Uint8List.fromList(bytes);
      }
      // 尝试 Base64
      try {
        return base64Decode(signature);
      } catch (_) {
        return Uint8List.fromList(utf8.encode(signature));
      }
    }
    throw ArgumentError('Unsupported signature type: ${signature.runtimeType}');
  }
}
