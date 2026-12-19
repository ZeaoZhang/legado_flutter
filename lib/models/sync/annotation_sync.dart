import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/text_annotation.dart';
import 'package:legado_ios/models/sync/sync_item.dart';

part 'annotation_sync.g.dart';

@JsonSerializable()
class AnnotationSync {
  final String bookUrl;
  final String deviceId;
  final DateTime lastSyncTime;
  final List<AnnotationSyncItem> annotations;

  AnnotationSync({
    required this.bookUrl,
    required this.deviceId,
    required this.lastSyncTime,
    required this.annotations,
  });

  factory AnnotationSync.fromAnnotations(
    String bookUrl,
    List<TextAnnotation> annotations, {
    required String deviceId,
  }) {
    return AnnotationSync(
      bookUrl: bookUrl,
      deviceId: deviceId,
      lastSyncTime: DateTime.now(),
      annotations: annotations
          .map((a) => AnnotationSyncItem.fromTextAnnotation(a))
          .toList(),
    );
  }

  factory AnnotationSync.fromJson(Map<String, dynamic> json) =>
      _$AnnotationSyncFromJson(json);

  Map<String, dynamic> toJson() => _$AnnotationSyncToJson(this);

  /// Merges this AnnotationSync with another remote AnnotationSync.
  /// Remote annotations take precedence if there are conflicts (same ID, different content).
  AnnotationSync mergeWith(AnnotationSync remote) {
    final mergedAnnotations = <AnnotationSyncItem>[];
    final remoteMap = {for (var item in remote.annotations) item.id: item};

    // Add all remote annotations
    mergedAnnotations.addAll(remote.annotations);

    // Add local annotations that are not in remote, or are newer
    for (final localItem in annotations) {
      if (!remoteMap.containsKey(localItem.id)) {
        mergedAnnotations.add(localItem);
      } else {
        // If both contain, remote takes precedence unless local is newer
        final remoteItem = remoteMap[localItem.id]!;
        if (localItem.updateTime.isAfter(remoteItem.updateTime)) {
          // Local is newer, replace remote with local
          final index = mergedAnnotations.indexWhere(
            (item) => item.id == localItem.id,
          );
          if (index != -1) {
            mergedAnnotations[index] = localItem;
          } else {
            // This case should ideally not happen if remoteMap is correctly built
            mergedAnnotations.add(localItem);
          }
        }
      }
    }

    return AnnotationSync(
      bookUrl: bookUrl,
      deviceId: deviceId, // Keep local deviceId
      lastSyncTime: DateTime.now(),
      annotations: mergedAnnotations,
    );
  }
}

@JsonSerializable()
class AnnotationSyncItem extends SyncItem {
  final int id;
  final int chapterIndex;
  final String chapterName;
  final int startOffset;
  final int endOffset;
  final String selectedText;
  final String note;
  final String annotationType;
  final String color;
  final DateTime createTime;
  final DateTime updateTime;

  AnnotationSyncItem({
    required this.id,
    required this.chapterIndex,
    required this.chapterName,
    required this.startOffset,
    required this.endOffset,
    required this.selectedText,
    required this.note,
    required this.annotationType,
    required this.color,
    required this.createTime,
    required this.updateTime,
    super.deleted, // Provide a default value, and it's not required by json_serializable
  });

  factory AnnotationSyncItem.fromTextAnnotation(TextAnnotation annotation) {
    return AnnotationSyncItem(
      id: annotation.id,
      chapterIndex: annotation.chapterIndex,
      chapterName: annotation.chapterName,
      startOffset: annotation.startOffset,
      endOffset: annotation.endOffset,
      selectedText: annotation.selectedText,
      note: annotation.note,
      annotationType: annotation.annotationType.toString().split('.').last,
      color: annotation.color,
      createTime: DateTime.fromMillisecondsSinceEpoch(annotation.createTime),
      updateTime: DateTime.fromMillisecondsSinceEpoch(annotation.updateTime),
      deleted: false,
    );
  }

  TextAnnotation toTextAnnotation() {
    return TextAnnotation(
      id: id,
      bookUrl: '', // BookUrl will be set by the service
      bookName: '', // BookName will be set by the service
      bookAuthor: '', // BookAuthor will be set by the service
      chapterIndex: chapterIndex,
      chapterName: chapterName,
      startOffset: startOffset,
      endOffset: endOffset,
      selectedText: selectedText,
      note: note,
      annotationType: AnnotationType.values.firstWhere(
        (e) => e.toString().split('.').last == annotationType,
        orElse: () => AnnotationType.highlight,
      ),
      color: color,
      createTime: createTime.millisecondsSinceEpoch,
      updateTime: updateTime.millisecondsSinceEpoch,
    );
  }

  factory AnnotationSyncItem.fromJson(Map<String, dynamic> json) =>
      _$AnnotationSyncItemFromJson(json);

  Map<String, dynamic> toJson() => _$AnnotationSyncItemToJson(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AnnotationSyncItem &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          chapterIndex == other.chapterIndex &&
          chapterName == other.chapterName &&
          startOffset == other.startOffset &&
          endOffset == other.endOffset &&
          selectedText == other.selectedText &&
          note == other.note &&
          annotationType == other.annotationType &&
          color == other.color &&
          createTime == other.createTime &&
          updateTime == other.updateTime &&
          deleted == other.deleted;

  @override
  int get hashCode =>
      id.hashCode ^
      chapterIndex.hashCode ^
      chapterName.hashCode ^
      startOffset.hashCode ^
      endOffset.hashCode ^
      selectedText.hashCode ^
      note.hashCode ^
      annotationType.hashCode ^
      color.hashCode ^
      createTime.hashCode ^
      updateTime.hashCode ^
      deleted.hashCode;
}
