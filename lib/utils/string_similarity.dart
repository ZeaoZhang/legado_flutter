import 'dart:math';

/// 字符串相似度计算工具类
/// 使用 Jaro-Winkler 距离算法
class StringSimilarity {
  /// 计算两个字符串的相似度（0.0-1.0）
  /// 使用 Jaro-Winkler 算法，对前缀匹配给予更高权重
  static double calculate(String s1, String s2) {
    if (s1.isEmpty && s2.isEmpty) return 1.0;
    if (s1.isEmpty || s2.isEmpty) return 0.0;
    if (s1 == s2) return 1.0;

    // 先进行标准化处理
    final str1 = _normalize(s1);
    final str2 = _normalize(s2);

    // 使用 Jaro-Winkler 距离
    return _jaroWinklerDistance(str1, str2);
  }

  /// 标准化字符串（去除空格、转小写等）
  static String _normalize(String str) {
    return str.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
  }

  /// Jaro-Winkler 距离算法
  static double _jaroWinklerDistance(String s1, String s2) {
    final jaroDistance = _jaroDistance(s1, s2);

    // 如果 Jaro 距离太低，不需要计算前缀加权
    if (jaroDistance < 0.7) {
      return jaroDistance;
    }

    // 计算公共前缀长度（最多4个字符）
    int prefix = 0;
    final maxPrefix = min(min(s1.length, s2.length), 4);
    for (int i = 0; i < maxPrefix; i++) {
      if (s1[i] == s2[i]) {
        prefix++;
      } else {
        break;
      }
    }

    // Jaro-Winkler = Jaro + (prefix * p * (1 - Jaro))
    // p 通常取 0.1
    const p = 0.1;
    return jaroDistance + (prefix * p * (1.0 - jaroDistance));
  }

  /// Jaro 距离算法
  static double _jaroDistance(String s1, String s2) {
    final len1 = s1.length;
    final len2 = s2.length;

    if (len1 == 0 && len2 == 0) return 1.0;
    if (len1 == 0 || len2 == 0) return 0.0;

    // 匹配窗口大小
    final matchWindow = max((max(len1, len2) / 2).floor() - 1, 0);

    final s1Matches = List<bool>.filled(len1, false);
    final s2Matches = List<bool>.filled(len2, false);

    int matches = 0;
    int transpositions = 0;

    // 查找匹配
    for (int i = 0; i < len1; i++) {
      final start = max(0, i - matchWindow);
      final end = min(i + matchWindow + 1, len2);

      for (int j = start; j < end; j++) {
        if (s2Matches[j] || s1[i] != s2[j]) continue;
        s1Matches[i] = true;
        s2Matches[j] = true;
        matches++;
        break;
      }
    }

    if (matches == 0) return 0.0;

    // 计算换位次数
    int k = 0;
    for (int i = 0; i < len1; i++) {
      if (!s1Matches[i]) continue;
      while (!s2Matches[k]) {
        k++;
      }
      if (s1[i] != s2[k]) {
        transpositions++;
      }
      k++;
    }

    // Jaro 距离公式
    return (matches / len1 +
            matches / len2 +
            (matches - transpositions / 2) / matches) /
        3.0;
  }

  /// Levenshtein 距离（编辑距离）
  /// 返回需要多少次编辑操作才能将 s1 转换为 s2
  static int levenshteinDistance(String s1, String s2) {
    if (s1.isEmpty) return s2.length;
    if (s2.isEmpty) return s1.length;

    final len1 = s1.length;
    final len2 = s2.length;

    // 创建距离矩阵
    final matrix = List.generate(
      len1 + 1,
      (i) => List<int>.filled(len2 + 1, 0),
    );

    // 初始化第一行和第一列
    for (int i = 0; i <= len1; i++) {
      matrix[i][0] = i;
    }
    for (int j = 0; j <= len2; j++) {
      matrix[0][j] = j;
    }

    // 动态规划计算距离
    for (int i = 1; i <= len1; i++) {
      for (int j = 1; j <= len2; j++) {
        final cost = s1[i - 1] == s2[j - 1] ? 0 : 1;
        matrix[i][j] = min(
          min(
            matrix[i - 1][j] + 1, // 删除
            matrix[i][j - 1] + 1, // 插入
          ),
          matrix[i - 1][j - 1] + cost, // 替换
        );
      }
    }

    return matrix[len1][len2];
  }

  /// 基于 Levenshtein 距离计算相似度
  static double levenshteinSimilarity(String s1, String s2) {
    final maxLen = max(s1.length, s2.length);
    if (maxLen == 0) return 1.0;

    final distance = levenshteinDistance(s1, s2);
    return 1.0 - (distance / maxLen);
  }

  /// 计算书名和作者的综合相似度
  /// nameWeight: 书名权重（默认0.7）
  /// authorWeight: 作者权重（默认0.3）
  static double calculateBookSimilarity(
    String bookName1,
    String author1,
    String bookName2,
    String author2, {
    double nameWeight = 0.7,
    double authorWeight = 0.3,
  }) {
    final nameSimilarity = calculate(bookName1, bookName2);
    final authorSimilarity = calculate(author1, author2);

    return nameSimilarity * nameWeight + authorSimilarity * authorWeight;
  }

  /// 判断是否为同一本书（相似度阈值）
  static bool isSameBook(
    String bookName1,
    String author1,
    String bookName2,
    String author2, {
    double threshold = 0.8,
  }) {
    final similarity = calculateBookSimilarity(
      bookName1,
      author1,
      bookName2,
      author2,
    );
    return similarity >= threshold;
  }
}
