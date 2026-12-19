import 'dart:math';
import 'dart:typed_data';

/// 字符集识别结果
class CharsetMatch implements Comparable<CharsetMatch> {
  final String name;
  final int confidence;
  final String? language;

  CharsetMatch(this.name, this.confidence, [this.language]);

  @override
  int compareTo(CharsetMatch other) {
    return other.confidence.compareTo(confidence); // 降序
  }

  @override
  String toString() => 'CharsetMatch($name, confidence=$confidence)';
}

/// 字符集检测器
///
/// 对齐 legado Android 的 ICU4J CharsetDetector 实现
/// 使用字节模式匹配 + 字符频率统计来检测编码
class CharsetRecognizer {
  static const int _bufSize = 8000;

  late Uint8List _inputBytes;
  late int _inputLen;
  final List<int> _byteStats = List.filled(256, 0);
  bool _c1Bytes = false;

  /// 检测字节数据的编码
  CharsetMatch? detect(Uint8List bytes) {
    final matches = detectAll(bytes);
    return matches.isNotEmpty ? matches.first : null;
  }

  /// 检测所有可能的编码，按置信度排序
  List<CharsetMatch> detectAll(Uint8List bytes) {
    if (bytes.isEmpty) return [];

    _prepareInput(bytes);

    final matches = <CharsetMatch>[];

    // UTF-8 检测
    final utf8Match = _detectUtf8();
    if (utf8Match != null) matches.add(utf8Match);

    // UTF-16/32 检测
    final unicodeMatches = _detectUnicode();
    matches.addAll(unicodeMatches);

    // GB18030/GBK 检测 (简体中文)
    final gb18030Match = _detectGb18030();
    if (gb18030Match != null) matches.add(gb18030Match);

    // Big5 检测 (繁体中文)
    final big5Match = _detectBig5();
    if (big5Match != null) matches.add(big5Match);

    // Shift_JIS 检测 (日文)
    final sjisMatch = _detectShiftJis();
    if (sjisMatch != null) matches.add(sjisMatch);

    // EUC-JP 检测 (日文)
    final eucJpMatch = _detectEucJp();
    if (eucJpMatch != null) matches.add(eucJpMatch);

    // EUC-KR 检测 (韩文)
    final eucKrMatch = _detectEucKr();
    if (eucKrMatch != null) matches.add(eucKrMatch);

    // ISO-8859-1 检测 (西欧)
    final latin1Match = _detectIso8859_1();
    if (latin1Match != null) matches.add(latin1Match);

    matches.sort();
    return matches;
  }

  /// 准备输入数据并统计字节频率
  void _prepareInput(Uint8List bytes) {
    _inputLen = min(bytes.length, _bufSize);
    _inputBytes = bytes.length > _bufSize ? bytes.sublist(0, _bufSize) : bytes;

    // 重置统计
    for (int i = 0; i < 256; i++) {
      _byteStats[i] = 0;
    }

    // 统计字节频率
    for (int i = 0; i < _inputLen; i++) {
      _byteStats[_inputBytes[i]]++;
    }

    // 检查 C1 控制字符 (0x80-0x9F)
    _c1Bytes = false;
    for (int i = 0x80; i <= 0x9F; i++) {
      if (_byteStats[i] != 0) {
        _c1Bytes = true;
        break;
      }
    }
  }

  // ============================================================================
  // UTF-8 检测
  // ============================================================================

  CharsetMatch? _detectUtf8() {
    bool hasBom =
        _inputLen >= 3 &&
        _inputBytes[0] == 0xEF &&
        _inputBytes[1] == 0xBB &&
        _inputBytes[2] == 0xBF;

    int numValid = 0;
    int numInvalid = 0;
    int trailBytes = 0;
    bool hasMultiByte = false;

    for (int i = hasBom ? 3 : 0; i < _inputLen; i++) {
      int b = _inputBytes[i];

      if ((b & 0x80) == 0) {
        // ASCII
        continue;
      }

      if ((b & 0xC0) == 0x80) {
        // Trail byte
        if (trailBytes > 0) {
          trailBytes--;
        } else {
          numInvalid++;
        }
      } else if ((b & 0xE0) == 0xC0) {
        // 2-byte sequence
        trailBytes = 1;
        hasMultiByte = true;
      } else if ((b & 0xF0) == 0xE0) {
        // 3-byte sequence
        trailBytes = 2;
        hasMultiByte = true;
      } else if ((b & 0xF8) == 0xF0) {
        // 4-byte sequence
        trailBytes = 3;
        hasMultiByte = true;
      } else {
        numInvalid++;
      }

      if (trailBytes == 0 && hasMultiByte) {
        numValid++;
      }
    }

    if (hasBom && numInvalid == 0) {
      return CharsetMatch('UTF-8', 100);
    }

    if (numInvalid > 0) {
      return null;
    }

    int confidence;
    if (numValid == 0 && !hasMultiByte) {
      // 纯 ASCII
      confidence = 10;
    } else if (numValid > 0 && numInvalid == 0) {
      confidence = 80 + min(numValid, 20);
    } else {
      confidence = 0;
    }

    return confidence > 0 ? CharsetMatch('UTF-8', confidence) : null;
  }

  // ============================================================================
  // Unicode (UTF-16/32) 检测
  // ============================================================================

  List<CharsetMatch> _detectUnicode() {
    final matches = <CharsetMatch>[];

    if (_inputLen < 2) return matches;

    // UTF-16 BE BOM
    if (_inputBytes[0] == 0xFE && _inputBytes[1] == 0xFF) {
      matches.add(CharsetMatch('UTF-16BE', 100));
    }
    // UTF-16 LE BOM
    else if (_inputBytes[0] == 0xFF && _inputBytes[1] == 0xFE) {
      if (_inputLen >= 4 && _inputBytes[2] == 0x00 && _inputBytes[3] == 0x00) {
        matches.add(CharsetMatch('UTF-32LE', 100));
      } else {
        matches.add(CharsetMatch('UTF-16LE', 100));
      }
    }
    // UTF-32 BE BOM
    else if (_inputLen >= 4 &&
        _inputBytes[0] == 0x00 &&
        _inputBytes[1] == 0x00 &&
        _inputBytes[2] == 0xFE &&
        _inputBytes[3] == 0xFF) {
      matches.add(CharsetMatch('UTF-32BE', 100));
    }

    return matches;
  }

  // ============================================================================
  // GB18030/GBK 检测 (简体中文)
  // ============================================================================

  /// GB18030 常用汉字
  static const List<int> _gb18030CommonChars = [
    0xa1a1,
    0xa1a2,
    0xa1a3,
    0xa1a4,
    0xa1b0,
    0xa1b1,
    0xa1f1,
    0xa1f3,
    0xa3a1,
    0xa3ac,
    0xa3ba,
    0xb1a8,
    0xb1b8,
    0xb1be,
    0xb2bb,
    0xb3c9,
    0xb3f6,
    0xb4f3,
    0xb5bd,
    0xb5c4,
    0xb5e3,
    0xb6af,
    0xb6d4,
    0xb6e0,
    0xb7a2,
    0xb7a8,
    0xb7bd,
    0xb7d6,
    0xb7dd,
    0xb8b4,
    0xb8df,
    0xb8f6,
    0xb9ab,
    0xb9c9,
    0xb9d8,
    0xb9fa,
    0xb9fd,
    0xbacd,
    0xbba7,
    0xbbd6,
    0xbbe1,
    0xbbfa,
    0xbcbc,
    0xbcdb,
    0xbcfe,
    0xbdcc,
    0xbecd,
    0xbedd,
    0xbfb4,
    0xbfc6,
    0xbfc9,
    0xc0b4,
    0xc0ed,
    0xc1cb,
    0xc2db,
    0xc3c7,
    0xc4dc,
    0xc4ea,
    0xc5cc,
    0xc6f7,
    0xc7f8,
    0xc8ab,
    0xc8cb,
    0xc8d5,
    0xc8e7,
    0xc9cf,
    0xc9fa,
    0xcab1,
    0xcab5,
    0xcac7,
    0xcad0,
    0xcad6,
    0xcaf5,
    0xcafd,
    0xccec,
    0xcdf8,
    0xceaa,
    0xcec4,
    0xced2,
    0xcee5,
    0xcfb5,
    0xcfc2,
    0xcfd6,
    0xd0c2,
    0xd0c5,
    0xd0d0,
    0xd0d4,
    0xd1a7,
    0xd2aa,
    0xd2b2,
    0xd2b5,
    0xd2bb,
    0xd2d4,
    0xd3c3,
    0xd3d0,
    0xd3fd,
    0xd4c2,
    0xd4da,
    0xd5e2,
    0xd6d0,
  ];

  CharsetMatch? _detectGb18030() {
    int doubleByteCount = 0;
    int commonCharCount = 0;
    int badCharCount = 0;

    for (int i = 0; i < _inputLen;) {
      int b1 = _inputBytes[i];

      if (b1 <= 0x80) {
        // 单字节
        i++;
        continue;
      }

      if (i + 1 >= _inputLen) break;
      int b2 = _inputBytes[i + 1];

      if (b1 >= 0x81 && b1 <= 0xFE) {
        // 双字节或四字节
        if ((b2 >= 0x40 && b2 <= 0x7E) || (b2 >= 0x80 && b2 <= 0xFE)) {
          // 有效双字节
          doubleByteCount++;
          int charValue = (b1 << 8) | b2;
          if (_binarySearch(_gb18030CommonChars, charValue)) {
            commonCharCount++;
          }
          i += 2;
        } else if (b2 >= 0x30 && b2 <= 0x39) {
          // 四字节序列
          if (i + 3 < _inputLen) {
            int b3 = _inputBytes[i + 2];
            int b4 = _inputBytes[i + 3];
            if (b3 >= 0x81 && b3 <= 0xFE && b4 >= 0x30 && b4 <= 0x39) {
              i += 4;
              continue;
            }
          }
          badCharCount++;
          i++;
        } else {
          badCharCount++;
          i++;
        }
      } else {
        badCharCount++;
        i++;
      }

      // 提前退出
      if (badCharCount >= 2 && badCharCount * 5 >= doubleByteCount) {
        break;
      }
    }

    return _calculateMbcsConfidence(
      doubleByteCount,
      commonCharCount,
      badCharCount,
      'GB18030',
      'zh',
    );
  }

  // ============================================================================
  // Big5 检测 (繁体中文)
  // ============================================================================

  static const List<int> _big5CommonChars = [
    0xa140,
    0xa141,
    0xa142,
    0xa143,
    0xa147,
    0xa149,
    0xa175,
    0xa176,
    0xa440,
    0xa446,
    0xa447,
    0xa448,
    0xa451,
    0xa454,
    0xa457,
    0xa464,
    0xa46a,
    0xa46c,
    0xa477,
    0xa4a3,
    0xa4a4,
    0xa4a7,
    0xa4c1,
    0xa4ce,
    0xa4d1,
    0xa4df,
    0xa4e8,
    0xa4fd,
    0xa540,
    0xa548,
    0xa558,
    0xa569,
    0xa5cd,
    0xa5e7,
    0xa657,
    0xa661,
    0xa662,
    0xa668,
    0xa670,
    0xa6a8,
    0xa6b3,
    0xa6b9,
    0xa6d3,
    0xa6db,
    0xa6e6,
    0xa6f2,
    0xa740,
    0xa751,
    0xa759,
    0xa7da,
    0xa8a3,
    0xa8a5,
    0xa8ad,
    0xa8d1,
    0xa8d3,
    0xa8e4,
    0xa8fc,
    0xa9c0,
    0xa9d2,
    0xa9f3,
    0xaa6b,
    0xaaba,
    0xaabe,
    0xaacc,
    0xaafc,
    0xac47,
    0xac4f,
    0xacb0,
    0xacd2,
    0xad59,
    0xaec9,
    0xafe0,
    0xb0ea,
    0xb16f,
    0xb2b3,
    0xb2c4,
    0xb36f,
    0xb44c,
    0xb44e,
    0xb54c,
    0xb5a5,
    0xb5bd,
    0xb5d0,
    0xb5d8,
    0xb671,
    0xb7ed,
    0xb867,
    0xb944,
    0xbad8,
    0xbb44,
    0xbba1,
    0xbdd1,
    0xc2c4,
    0xc3b9,
    0xc440,
    0xc45f,
  ];

  CharsetMatch? _detectBig5() {
    int doubleByteCount = 0;
    int commonCharCount = 0;
    int badCharCount = 0;

    for (int i = 0; i < _inputLen;) {
      int b1 = _inputBytes[i];

      if (b1 <= 0x7f || b1 == 0xff) {
        // 单字节
        i++;
        continue;
      }

      if (i + 1 >= _inputLen) break;
      int b2 = _inputBytes[i + 1];

      if (b2 < 0x40 || b2 == 0x7f || b2 == 0xff) {
        badCharCount++;
        i++;
      } else {
        doubleByteCount++;
        int charValue = (b1 << 8) | b2;
        if (_binarySearch(_big5CommonChars, charValue)) {
          commonCharCount++;
        }
        i += 2;
      }

      if (badCharCount >= 2 && badCharCount * 5 >= doubleByteCount) {
        break;
      }
    }

    return _calculateMbcsConfidence(
      doubleByteCount,
      commonCharCount,
      badCharCount,
      'Big5',
      'zh',
    );
  }

  // ============================================================================
  // Shift_JIS 检测 (日文)
  // ============================================================================

  static const List<int> _sjisCommonChars = [
    0x8140,
    0x8141,
    0x8142,
    0x8145,
    0x815b,
    0x8169,
    0x816a,
    0x8175,
    0x8176,
    0x82a0,
    0x82a2,
    0x82a4,
    0x82a9,
    0x82aa,
    0x82ab,
    0x82ad,
    0x82af,
    0x82b1,
    0x82b3,
    0x82b5,
    0x82b7,
    0x82bd,
    0x82be,
    0x82c1,
    0x82c4,
    0x82c5,
    0x82c6,
    0x82c8,
    0x82c9,
    0x82cc,
    0x82cd,
    0x82dc,
    0x82e0,
    0x82e7,
    0x82e8,
    0x82e9,
    0x82ea,
    0x82f0,
    0x82f1,
    0x8341,
    0x8343,
    0x834e,
    0x834f,
    0x8358,
    0x835e,
    0x8362,
    0x8367,
    0x8375,
    0x8376,
    0x8389,
    0x838a,
    0x838b,
    0x838d,
    0x8393,
    0x8e96,
    0x93fa,
    0x95aa,
  ];

  CharsetMatch? _detectShiftJis() {
    int doubleByteCount = 0;
    int commonCharCount = 0;
    int badCharCount = 0;

    for (int i = 0; i < _inputLen;) {
      int b1 = _inputBytes[i];

      if (b1 <= 0x7f || (b1 > 0xa0 && b1 <= 0xdf)) {
        // 单字节 (ASCII 或半角假名)
        i++;
        continue;
      }

      if (i + 1 >= _inputLen) break;
      int b2 = _inputBytes[i + 1];

      if (!((b2 >= 0x40 && b2 <= 0x7f) || (b2 >= 0x80 && b2 <= 0xff))) {
        badCharCount++;
        i++;
      } else {
        doubleByteCount++;
        int charValue = (b1 << 8) | b2;
        if (_binarySearch(_sjisCommonChars, charValue)) {
          commonCharCount++;
        }
        i += 2;
      }

      if (badCharCount >= 2 && badCharCount * 5 >= doubleByteCount) {
        break;
      }
    }

    return _calculateMbcsConfidence(
      doubleByteCount,
      commonCharCount,
      badCharCount,
      'Shift_JIS',
      'ja',
    );
  }

  // ============================================================================
  // EUC-JP 检测 (日文)
  // ============================================================================

  static const List<int> _eucJpCommonChars = [
    0xa1a1,
    0xa1a2,
    0xa1a3,
    0xa1a6,
    0xa1bc,
    0xa1ca,
    0xa1cb,
    0xa1d6,
    0xa1d7,
    0xa4a2,
    0xa4a4,
    0xa4a6,
    0xa4a8,
    0xa4aa,
    0xa4ab,
    0xa4ac,
    0xa4ad,
    0xa4af,
    0xa4b1,
    0xa4b3,
    0xa4b5,
    0xa4b7,
    0xa4b9,
    0xa4bb,
    0xa4bd,
    0xa4bf,
    0xa4c0,
    0xa4c1,
    0xa4c3,
    0xa4c4,
    0xa4c6,
    0xa4c7,
    0xa4c8,
    0xa4c9,
    0xa4ca,
    0xa4cb,
    0xa4ce,
    0xa4cf,
    0xa4d0,
    0xa4de,
    0xa4df,
    0xa4e1,
    0xa4e2,
    0xa4e4,
    0xa4e8,
    0xa4e9,
    0xa4ea,
    0xa4eb,
    0xa4ec,
    0xa4ef,
    0xa4f2,
    0xa4f3,
    0xa5a2,
    0xa5a3,
    0xa5a4,
    0xa5a6,
    0xa5a7,
    0xa5aa,
    0xa5ad,
    0xa5af,
    0xa5b0,
    0xa5b3,
    0xa5b5,
    0xa5b7,
    0xa5b8,
    0xa5b9,
    0xa5bf,
    0xa5c3,
    0xa5c6,
    0xa5c7,
    0xa5c8,
    0xa5c9,
    0xa5cb,
    0xa5d0,
    0xa5d5,
    0xa5d6,
    0xa5d7,
    0xa5de,
    0xa5e0,
    0xa5e1,
    0xa5e5,
    0xa5e9,
    0xa5ea,
    0xa5eb,
    0xa5ec,
    0xa5ed,
    0xa5f3,
    0xb8a9,
    0xb9d4,
    0xbaee,
    0xbbc8,
    0xbef0,
    0xbfb7,
    0xc4ea,
    0xc6fc,
    0xc7bd,
    0xcab8,
    0xcaf3,
    0xcbdc,
    0xcdd1,
  ];

  CharsetMatch? _detectEucJp() {
    int doubleByteCount = 0;
    int commonCharCount = 0;
    int badCharCount = 0;

    for (int i = 0; i < _inputLen;) {
      int b1 = _inputBytes[i];

      if (b1 <= 0x8d) {
        // 单字节
        i++;
        continue;
      }

      if (i + 1 >= _inputLen) break;
      int b2 = _inputBytes[i + 1];

      if (b1 >= 0xA1 && b1 <= 0xfe) {
        // 双字节
        if (b2 < 0xa1) {
          badCharCount++;
          i++;
        } else {
          doubleByteCount++;
          int charValue = (b1 << 8) | b2;
          if (_binarySearch(_eucJpCommonChars, charValue)) {
            commonCharCount++;
          }
          i += 2;
        }
      } else if (b1 == 0x8e) {
        // Code Set 2 (半角假名)
        if (b2 < 0xa1) {
          badCharCount++;
        }
        i += 2;
      } else if (b1 == 0x8f) {
        // Code Set 3 (三字节)
        if (i + 2 >= _inputLen) break;
        int b3 = _inputBytes[i + 2];
        if (b3 < 0xa1) {
          badCharCount++;
        }
        i += 3;
      } else {
        i++;
      }

      if (badCharCount >= 2 && badCharCount * 5 >= doubleByteCount) {
        break;
      }
    }

    return _calculateMbcsConfidence(
      doubleByteCount,
      commonCharCount,
      badCharCount,
      'EUC-JP',
      'ja',
    );
  }

  // ============================================================================
  // EUC-KR 检测 (韩文)
  // ============================================================================

  static const List<int> _eucKrCommonChars = [
    0xb0a1,
    0xb0b3,
    0xb0c5,
    0xb0cd,
    0xb0d4,
    0xb0e6,
    0xb0ed,
    0xb0f8,
    0xb0fa,
    0xb0fc,
    0xb1b8,
    0xb1b9,
    0xb1c7,
    0xb1d7,
    0xb1e2,
    0xb3aa,
    0xb3bb,
    0xb4c2,
    0xb4cf,
    0xb4d9,
    0xb4eb,
    0xb5a5,
    0xb5b5,
    0xb5bf,
    0xb5c7,
    0xb5e9,
    0xb6f3,
    0xb7af,
    0xb7c2,
    0xb7ce,
    0xb8a6,
    0xb8ae,
    0xb8b6,
    0xb8b8,
    0xb8bb,
    0xb8e9,
    0xb9ab,
    0xb9ae,
    0xb9cc,
    0xb9ce,
    0xb9fd,
    0xbab8,
    0xbace,
    0xbad0,
    0xbaf1,
    0xbbe7,
    0xbbf3,
    0xbbfd,
    0xbcad,
    0xbcba,
    0xbcd2,
    0xbcf6,
    0xbdba,
    0xbdc0,
    0xbdc3,
    0xbdc5,
    0xbec6,
    0xbec8,
    0xbedf,
    0xbeee,
    0xbef8,
    0xbefa,
    0xbfa1,
    0xbfa9,
    0xbfc0,
    0xbfe4,
    0xbfeb,
    0xbfec,
    0xbff8,
    0xc0a7,
    0xc0af,
    0xc0b8,
    0xc0ba,
    0xc0bb,
    0xc0bd,
    0xc0c7,
    0xc0cc,
    0xc0ce,
    0xc0cf,
    0xc0d6,
    0xc0da,
    0xc0e5,
    0xc0fb,
    0xc0fc,
    0xc1a4,
    0xc1a6,
    0xc1b6,
    0xc1d6,
    0xc1df,
    0xc1f6,
    0xc1f8,
    0xc4a1,
    0xc5cd,
    0xc6ae,
    0xc7cf,
    0xc7d1,
    0xc7d2,
    0xc7d8,
    0xc7e5,
    0xc8ad,
  ];

  CharsetMatch? _detectEucKr() {
    int doubleByteCount = 0;
    int commonCharCount = 0;
    int badCharCount = 0;

    for (int i = 0; i < _inputLen;) {
      int b1 = _inputBytes[i];

      if (b1 <= 0x8d) {
        // 单字节
        i++;
        continue;
      }

      if (i + 1 >= _inputLen) break;
      int b2 = _inputBytes[i + 1];

      if (b1 >= 0xA1 && b1 <= 0xfe) {
        // 双字节
        if (b2 < 0xa1) {
          badCharCount++;
          i++;
        } else {
          doubleByteCount++;
          int charValue = (b1 << 8) | b2;
          if (_binarySearch(_eucKrCommonChars, charValue)) {
            commonCharCount++;
          }
          i += 2;
        }
      } else {
        i++;
      }

      if (badCharCount >= 2 && badCharCount * 5 >= doubleByteCount) {
        break;
      }
    }

    return _calculateMbcsConfidence(
      doubleByteCount,
      commonCharCount,
      badCharCount,
      'EUC-KR',
      'ko',
    );
  }

  // ============================================================================
  // ISO-8859-1 检测 (西欧)
  // ============================================================================

  CharsetMatch? _detectIso8859_1() {
    // 如果有 C1 控制字符 (0x80-0x9F)，可能是 windows-1252
    if (_c1Bytes) {
      return CharsetMatch('windows-1252', 20);
    }

    // 检查高位字节的合理性
    int highByteCount = 0;
    for (int i = 0x80; i <= 0xFF; i++) {
      highByteCount += _byteStats[i];
    }

    if (highByteCount > 0 && highByteCount < _inputLen * 0.3) {
      return CharsetMatch('ISO-8859-1', 30);
    }

    return null;
  }

  // ============================================================================
  // 辅助方法
  // ============================================================================

  /// 计算多字节字符集的置信度
  CharsetMatch? _calculateMbcsConfidence(
    int doubleByteCount,
    int commonCharCount,
    int badCharCount,
    String name,
    String language,
  ) {
    if (doubleByteCount <= 10 && badCharCount == 0) {
      if (doubleByteCount == 0) {
        return null;
      }
      return CharsetMatch(name, 10, language);
    }

    if (doubleByteCount < 20 * badCharCount) {
      return null;
    }

    int confidence;
    if (commonCharCount == 0) {
      confidence = 30 + doubleByteCount - 20 * badCharCount;
      if (confidence > 100) confidence = 100;
    } else {
      double maxVal = log(doubleByteCount / 4);
      double scaleFactor = 90.0 / maxVal;
      confidence = (log(commonCharCount + 1) * scaleFactor + 10).toInt();
      confidence = min(confidence, 100);
    }

    return confidence > 0 ? CharsetMatch(name, confidence, language) : null;
  }

  /// 二分查找
  bool _binarySearch(List<int> sortedList, int value) {
    int low = 0;
    int high = sortedList.length - 1;

    while (low <= high) {
      int mid = (low + high) ~/ 2;
      if (sortedList[mid] == value) {
        return true;
      } else if (sortedList[mid] < value) {
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return false;
  }
}

/// 扩展 EncodingDetector 使用 CharsetRecognizer
extension CharsetRecognizerExtension on CharsetRecognizer {
  /// 从 HTML 内容中检测编码
  String? getHtmlEncode(Uint8List bytes) {
    try {
      // 尝试解析 HTML head 中的 charset 声明
      final headOpenBytes = '<head>'.codeUnits;
      final headCloseBytes = '</head>'.codeUnits;

      int startIndex = _indexOf(bytes, headOpenBytes);
      if (startIndex > -1) {
        int endIndex = _indexOf(bytes, headCloseBytes, startIndex);
        if (endIndex > -1) {
          final head = String.fromCharCodes(
            bytes.sublist(startIndex, endIndex + headCloseBytes.length),
          );

          // 查找 charset
          final charsetMatch = RegExp(
            r'<meta[^>]+charset\s*=\s*["\x27]?([^"\x27\s>]+)',
            caseSensitive: false,
          ).firstMatch(head);

          if (charsetMatch != null) {
            return charsetMatch.group(1);
          }

          // 查找 http-equiv content-type
          final contentTypeMatch = RegExp(
            r'<meta[^>]+http-equiv\s*=\s*["\x27]?content-type["\x27]?[^>]+content\s*=\s*["\x27]?[^"\x27]*charset\s*=\s*([^"\x27\s>]+)',
            caseSensitive: false,
          ).firstMatch(head);

          if (contentTypeMatch != null) {
            return contentTypeMatch.group(1);
          }
        }
      }
    } catch (_) {}

    // 使用统计检测
    final match = detect(bytes);
    return match?.name ?? 'UTF-8';
  }

  int _indexOf(Uint8List bytes, List<int> pattern, [int start = 0]) {
    outer:
    for (int i = start; i <= bytes.length - pattern.length; i++) {
      for (int j = 0; j < pattern.length; j++) {
        if (bytes[i + j] != pattern[j]) continue outer;
      }
      return i;
    }
    return -1;
  }
}
