import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ChapterMatch { title, sameNumber, sameIndex, first }

Future<bool> readTocReversed(Book book) async =>
    book.readConfig?.reverseToc ??
    (await ReadConfigManager(
      sharedPreferences: await SharedPreferences.getInstance(),
    ).loadReadConfig()).reverseToc;

final _numberedTitle = RegExp(
  r'^(?:正文\s*)?第?\s*([0-9零〇一二两三四五六七八九十百千万]+)\s*[章节回话節話]',
);

int? _chapterNumber(String title) {
  final value = _numberedTitle.firstMatch(title.trimLeft())?.group(1);
  if (value == null) return null;
  final decimal = int.tryParse(value);
  if (decimal != null) return decimal;
  const digits = '零一二三四五六七八九';
  const units = {'十': 10, '百': 100, '千': 1000, '万': 10000};
  var total = 0;
  var number = 0;
  for (var i = 0; i < value.length; i++) {
    final ch = value[i];
    final unit = units[ch];
    if (unit == null) {
      final digit = ch == '两'
          ? 2
          : ch == '〇'
          ? 0
          : digits.indexOf(ch);
      if (digit < 0) return null;
      number = number * 10 + digit;
    } else {
      total = unit == 10000
          ? (total + number) * unit
          : total + (number == 0 ? 1 : number) * unit;
      number = 0;
    }
  }
  return total + number;
}

({int index, ChapterMatch reason}) matchChapter(
  String? title,
  List<BookChapter> readingOrder, {
  required bool reversed,
  int? oldIndex,
}) {
  final name = title?.trim() ?? '';
  final wanted = _chapterNumber(name);
  int? sameName;
  int? sameNumber;
  int? first;
  int? lowestNumber;
  // A pinned latest block can repeat chapters with different URLs. Read
  // from the source tail to prefer the occurrence in the full directory.
  for (
    var sourceIndex = readingOrder.length - 1;
    sourceIndex >= 0;
    sourceIndex--
  ) {
    final i = reversed ? readingOrder.length - 1 - sourceIndex : sourceIndex;
    final chapter = readingOrder[i];
    if (chapter.isVolume) continue;
    final text = chapter.title.trim();
    if (name.isNotEmpty && name == text) {
      if (wanted != null || i == oldIndex) {
        return (index: i, reason: ChapterMatch.title);
      }
      sameName ??= i;
    }
    final number = _chapterNumber(text);
    if (number == null) continue;
    if (number == wanted) sameNumber ??= i;
    if (lowestNumber == null || number < lowestNumber) {
      lowestNumber = number;
      first = i;
    }
  }
  if (sameName != null) return (index: sameName, reason: ChapterMatch.title);
  if (sameNumber != null) {
    return (index: sameNumber, reason: ChapterMatch.sameNumber);
  }
  if ((wanted == null || lowestNumber == null) &&
      oldIndex != null &&
      oldIndex >= 0 &&
      oldIndex < readingOrder.length &&
      !readingOrder[oldIndex].isVolume) {
    return (index: oldIndex, reason: ChapterMatch.sameIndex);
  }
  if (first == null) {
    for (
      var sourceIndex = 0;
      sourceIndex < readingOrder.length;
      sourceIndex++
    ) {
      final i = reversed ? readingOrder.length - 1 - sourceIndex : sourceIndex;
      if (!readingOrder[i].isVolume) {
        first = i;
        break;
      }
    }
  }
  return (index: first ?? 0, reason: ChapterMatch.first);
}

String? resolveLatestChapterTitle(
  List<BookChapter> sourceOrder, {
  String? preferredTitle,
}) {
  final preferred = preferredTitle?.trim();
  BookChapter? first;
  BookChapter? last;
  int? previous;
  int? highestNumber;
  BookChapter? highestChapter;
  var direction = 0;
  for (final chapter in sourceOrder) {
    if (chapter.isVolume) continue;
    if (preferred != null &&
        preferred.isNotEmpty &&
        chapter.title.trim() == preferred) {
      return chapter.title;
    }
    first ??= chapter;
    last = chapter;
    final number = _chapterNumber(chapter.title);
    if (number == null) continue;
    if (highestNumber == null || number >= highestNumber) {
      highestNumber = number;
      highestChapter = chapter;
    }
    if (previous != null) direction += number.compareTo(previous);
    previous = number;
  }
  final edge = direction < 0 ? first : last;
  final edgeNumber = edge == null ? null : _chapterNumber(edge.title);
  if (edgeNumber != null && edgeNumber != highestNumber) {
    return highestChapter?.title;
  }
  return edge?.title;
}
