import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ChapterMatch { title, sameNumber, sameIndex, first }

/// Keep storage and navigation on TOC row indices. Only synthetic section
/// headings are excluded from the chapter numbers presented to readers.
class ChapterNumbering {
  ChapterNumbering(List<BookChapter> rows)
    : _length = rows.length,
      _headings = [
        for (var i = 0; i < rows.length; i++)
          if (rows[i].isSectionHeader) i,
      ];

  final int _length;
  final List<int> _headings;

  int get count => _length - _headings.length;

  int numberAt(int row) {
    var number = row + 1;
    for (final header in _headings) {
      if (header > row) break;
      number--;
    }
    return number;
  }
}

/// First readable row from [start], including [start] itself.
int? readableRow(List<BookChapter> rows, int start, {bool backwards = false}) {
  for (int i = start; i >= 0 && i < rows.length; i += backwards ? -1 : 1) {
    if (!rows[i].isSectionHeader) return i;
  }
  return null;
}

Future<bool> readTocReversed(Book book) async =>
    book.readConfig?.reverseToc ??
    (await ReadConfigManager(
      sharedPreferences: await SharedPreferences.getInstance(),
    ).loadReadConfig()).reverseToc;

const _numerals = '[0-9０-９零〇一二两三四五六七八九十百千万]+';
final _numberedTitle = RegExp(
  r'^(?:正文\s*)?(?:VIP\s*)?(?:第?\s*'
  '($_numerals)'
  r'\s*卷[\s·:：-]*)?第?\s*'
  '($_numerals)'
  r'\s*[章节回话節話]',
  caseSensitive: false,
);
final _unmarkedNumber = RegExp(_numerals);
final _fullWidthDigits = RegExp('[０-９]');

int? chapterNumberFromTitle(String title, {bool allowUnmarked = false}) {
  final value =
      _numberedTitle.firstMatch(title.trimLeft())?.group(2) ??
      (allowUnmarked ? _unmarkedNumber.firstMatch(title)?.group(0) : null);
  return value == null ? null : _parseNumber(value);
}

typedef _ChapterKey = ({int? volume, int number});

_ChapterKey? _chapterKey(String title) {
  final match = _numberedTitle.firstMatch(title.trimLeft());
  if (match == null) return null;
  final number = _parseNumber(match[2]!);
  if (number == null) return null;
  final volume = match[1];
  return (volume: volume == null ? null : _parseNumber(volume), number: number);
}

int _compareKeys(_ChapterKey a, _ChapterKey b) {
  if (a.volume != null && b.volume != null && a.volume != b.volume) {
    return a.volume!.compareTo(b.volume!);
  }
  return a.number.compareTo(b.number);
}

int? _parseNumber(String value) {
  if (_fullWidthDigits.hasMatch(value)) {
    value = value.replaceAllMapped(
      _fullWidthDigits,
      (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0),
    );
  }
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

final _numberQuery = RegExp(r'^第?\s*([0-9０-９]+)\s*章?$');
final _namedQuery = RegExp(
  r'^第?\s*'
  '($_numerals)'
  r'\s*章$',
);

/// A prologue or a volume heading can shift all row indices. Prefer the
/// number in the source title, including repeated numbers across volumes.
/// The returned positions are relative to the unfiltered chapter list.
List<int>? chapterNumberPositions(String query, List<BookChapter> chapters) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) return null;
  final match =
      _numberQuery.firstMatch(trimmed) ?? _namedQuery.firstMatch(trimmed);
  if (match == null) return null;
  final number = _parseNumber(match[1]!);
  if (number == null) return null;
  final matches = <int>[];
  int? ordinal;
  var headings = 0;
  for (var i = 0; i < chapters.length; i++) {
    final chapter = chapters[i];
    if (chapter.isSectionHeader) headings++;
    if (chapter.isVolume) continue;
    if (chapter.index + 1 - headings == number) ordinal = i;
    if (chapterNumberFromTitle(chapter.title) == number) matches.add(i);
  }
  if (matches.isEmpty && ordinal != null) matches.add(ordinal);
  return matches;
}

final _volumeHeading = RegExp('^第?\\s*($_numerals)\\s*卷');

int? _headingNumber(String title) {
  final match = _volumeHeading.firstMatch(title.trimLeft());
  return match == null ? null : _parseNumber(match[1]!);
}

/// The repository stores source order, even when the reader is reversed.
int? chapterVolumeAt(List<BookChapter> sourceOrder, int index) {
  if (index < 0 || index >= sourceOrder.length) return null;
  for (var i = index - 1; i >= 0; i--) {
    if (sourceOrder[i].isVolume) return _headingNumber(sourceOrder[i].title);
  }
  return null;
}

({int index, ChapterMatch reason, bool ambiguous}) matchChapter(
  String? title,
  List<BookChapter> readingOrder, {
  required bool reversed,
  int? oldIndex,
  int? oldVolume,
}) {
  final name = title?.trim() ?? '';
  final wanted = _chapterKey(name);
  final volume = wanted?.volume ?? oldVolume;
  int? section;
  int? heading;
  int? best;
  int? bestVolume;
  int? bestHeading;
  var bestRank = 0;
  var bestReason = ChapterMatch.first;
  var ambiguous = false;
  var conflictingVolume = false;
  int? first;
  _ChapterKey? lowest;
  // Walk source order so headings apply to their following rows. The last
  // copy in a section wins over a pinned duplicate, not over another volume.
  for (var row = 0; row < readingOrder.length; row++) {
    final i = reversed ? readingOrder.length - 1 - row : row;
    final chapter = readingOrder[i];
    if (chapter.isVolume) {
      section = _headingNumber(chapter.title);
      heading = row;
      continue;
    }
    first ??= i;
    final text = chapter.title.trim();
    final key = _chapterKey(text);
    final candidateVolume = key?.volume ?? section;
    if (key != null) {
      final candidate = (volume: candidateVolume, number: key.number);
      if (lowest == null || _compareKeys(candidate, lowest) < 0) {
        lowest = candidate;
        first = i;
      }
    }
    final exact = name.isNotEmpty && name == text;
    if (!exact && (wanted == null || key?.number != wanted.number)) continue;
    if (volume != null &&
        candidateVolume != null &&
        volume != candidateVolume) {
      conflictingVolume = true;
      continue;
    }
    // Confirmed volume takes priority over a bare title in a pinned block.
    final rank =
        (volume != null && volume == candidateVolume ? 2 : 0) + (exact ? 2 : 1);
    if (rank < bestRank) continue;
    if (rank > bestRank) {
      ambiguous = false;
    } else if (best != null &&
        (bestVolume != candidateVolume ||
            bestHeading != heading ||
            readingOrder[best].title.trim() != text)) {
      ambiguous = true;
    }
    best = i;
    bestRank = rank;
    bestReason = exact ? ChapterMatch.title : ChapterMatch.sameNumber;
    bestVolume = candidateVolume;
    bestHeading = heading;
  }
  // A bare match cannot establish the old volume when another copy is
  // explicitly in a different volume. Only a confirmed match can win.
  ambiguous = ambiguous || (conflictingVolume && bestVolume == null);
  if (best != null && !ambiguous) {
    return (index: best, reason: bestReason, ambiguous: false);
  }
  if ((wanted == null || lowest == null || ambiguous || volume != null) &&
      oldIndex != null &&
      oldIndex >= 0 &&
      oldIndex < readingOrder.length &&
      !readingOrder[oldIndex].isVolume) {
    return (
      index: oldIndex,
      reason: ChapterMatch.sameIndex,
      ambiguous: ambiguous,
    );
  }
  return (index: first ?? 0, reason: ChapterMatch.first, ambiguous: ambiguous);
}

String? resolveLatestChapterTitle(
  List<BookChapter> sourceOrder, {
  String? preferredTitle,
}) {
  final index = latestChapterIndex(sourceOrder, preferredTitle: preferredTitle);
  return index < 0 ? null : sourceOrder[index].title;
}

int latestChapterIndex(
  List<BookChapter> chapters, {
  String? preferredTitle,
  bool reversed = false,
}) {
  final preferred = preferredTitle?.trim();
  var first = -1;
  var last = -1;
  var preferredIndex = -1;
  var highestIndex = -1;
  int? section;
  _ChapterKey? previous;
  _ChapterKey? highest;
  var direction = 0;
  var hasUnnumberedHeading = false;
  int? previousVolume;
  var volumeDirection = 0;
  for (var row = 0; row < chapters.length; row++) {
    final i = reversed ? chapters.length - 1 - row : row;
    final chapter = chapters[i];
    if (chapter.isVolume) {
      section = _headingNumber(chapter.title);
      if (section == null) {
        hasUnnumberedHeading = true;
      } else {
        if (previousVolume != null) {
          volumeDirection += section.compareTo(previousVolume);
        }
        previousVolume = section;
      }
      previous = null;
      continue;
    }
    if (preferred != null &&
        preferred.isNotEmpty &&
        chapter.title.trim() == preferred) {
      preferredIndex = i;
    }
    if (first < 0) first = i;
    last = i;
    final parsed = _chapterKey(chapter.title);
    if (parsed == null) continue;
    final key = (volume: parsed.volume ?? section, number: parsed.number);
    // A pinned chapter outside the numbered volumes has no comparable
    // volume. Prefer the full catalogue even when chapter numbers restart.
    if (highest == null ||
        (key.volume != null && highest.volume == null) ||
        ((key.volume == null) == (highest.volume == null) &&
            _compareKeys(key, highest) >= 0)) {
      highest = key;
      highestIndex = i;
    }
    if (previous != null) direction += _compareKeys(key, previous);
    previous = key;
  }
  if (preferredIndex >= 0) {
    return highestIndex >= 0 && chapters[highestIndex].title.trim() == preferred
        ? highestIndex
        : preferredIndex;
  }
  final edge = (volumeDirection != 0 ? volumeDirection : direction) < 0
      ? first
      : last;
  if (edge < 0 ||
      highest == null ||
      (hasUnnumberedHeading && highest.volume == null) ||
      chapterNumberFromTitle(chapters[edge].title) == null) {
    return edge;
  }
  return highestIndex;
}
