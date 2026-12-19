class RssReadRecordKey {
  static const String separator = '\u001F';

  const RssReadRecordKey._();

  static String forArticle(String origin, String link) {
    return '$origin$separator$link';
  }

  static bool isComposite(String record) {
    return record.contains(separator);
  }

  static String sqlExpression(String tableAlias) {
    return "$tableAlias.origin || char(31) || $tableAlias.link";
  }

  static String sqlColumnsExpression(String originExpression, String linkExpression) {
    return '$originExpression || char(31) || $linkExpression';
  }
}
