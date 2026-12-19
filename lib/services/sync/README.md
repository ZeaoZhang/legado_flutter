# WebDAV Synchronization Enhancement

This module provides enhanced WebDAV synchronization capabilities for the Legado iOS app, implementing Phase 6.1 requirements.

## Features

### 1. Incremental Synchronization
- **File Hash Comparison**: Uses MD5 hashing to detect changed files
- **Smart Sync Strategies**: Multiple sync strategies (full, incremental, time-based)
- **Delta Sync**: Only synchronizes files that have changed
- **Efficient Bandwidth Usage**: Minimizes data transfer by skipping unchanged files

### 2. Conflict Detection & Resolution
- **Automatic Conflict Detection**: Detects conflicts when both local and remote versions are modified
- **Multiple Resolution Strategies**:
  - Use Local: Keep local version
  - Use Remote: Keep remote version
  - Keep Both: Save both versions with different names
  - Use Newer: Automatically use the most recent version
  - Ask User: Prompt user to choose resolution
  - Merge: Merge compatible changes
- **Conflict History**: Track and log all conflicts

### 3. Sync Logging & History
- **Comprehensive Logging**: Record all sync operations with detailed metadata
- **Operation Types**: Backup, restore, upload, download, sync, delete, test
- **Statistics**: Track success rates, total size, average duration, conflicts
- **Log Filtering**: Filter logs by operation, status, date range
- **Automatic Cleanup**: Remove old logs (configurable retention period)

### 4. Sync Queue Management
- **Priority Queue**: Support for high/normal/low priority tasks
- **Concurrent Operations**: Configurable number of concurrent sync tasks
- **Retry Logic**: Automatic retry with exponential backoff
- **Task Tracking**: Monitor queued, active, and completed tasks
- **Cancellation Support**: Cancel pending or active sync operations

### 5. Foreground Automatic Sync
- **Automatic Sync**: Runs at the configured interval while the app is active and checks whether sync is due when the app resumes.
- **WiFi-Only Mode**: Applies to automatic sync; manual sync can use cellular.
- **Cancellation**: Leaving the foreground stops data sync from starting another item or transfer. In-flight requests are allowed to finish.
- **Offline Launch**: A saved WebDAV account is retried when synchronization is attempted. The app does not schedule sync in the iOS background.

## Architecture

### Models (`/lib/models/sync/`)

#### `sync_metadata.dart`
Tracks file synchronization state:
- File hash (MD5)
- File size
- Last modified time
- Last sync time
- Remote modification time
- Sync status
- Error information

#### `sync_conflict.dart`
Represents synchronization conflicts:
- Conflict type (modified both, deleted local/remote, etc.)
- Local and remote version metadata
- Resolution strategy
- Detection and resolution timestamps

#### `sync_log_entry.dart`
Logs synchronization operations:
- Operation type and direction
- Sync strategy used
- Status (started, in progress, success, failed, etc.)
- Duration and file size
- Error messages

#### `sync_strategy.dart`
Enumerations for:
- Sync strategies (full, incremental, time-based, manual, auto)
- Conflict resolutions (use local/remote, keep both, merge, ask user, use newer)
- Sync directions (upload, download, bidirectional)

### Services (`/lib/services/sync/`)

#### `incremental_sync_service.dart`
Core incremental synchronization engine:
- File hash calculation (MD5)
- Single file and batch sync operations
- Conflict detection during sync
- Metadata caching and management
- Retry logic with exponential backoff

**Key Methods**:
```dart
Future<SyncResult> performIncrementalSync({
  required String remotePath,
  required File localFile,
  SyncDirection direction = SyncDirection.bidirectional,
  ConflictResolution defaultResolution = ConflictResolution.askUser,
});

Future<BatchSyncResult> performBatchSync({
  required Map<String, File> files,
  SyncDirection direction = SyncDirection.bidirectional,
  void Function(int current, int total)? onProgress,
});
```

#### `conflict_resolution_service.dart`
Manages conflict detection and resolution:
- Detect conflicts between local and remote versions
- Resolve conflicts using various strategies
- Track pending conflicts
- Notify UI of conflicts via streams

**Key Methods**:
```dart
SyncConflict? detectConflict({
  required String remotePath,
  String? localHash,
  String? remoteHash,
  // ... other parameters
});

Future<ConflictResolution> resolveConflict(
  SyncConflict conflict,
  ConflictResolution defaultResolution,
);
```

#### `sync_log_service.dart`
Comprehensive sync operation logging:
- Log sync start, progress, and completion
- Query logs by operation, status, date range
- Generate statistics (success rate, average duration, etc.)
- Automatic log cleanup

**Key Methods**:
```dart
Future<String> logSyncStart({
  required String remotePath,
  required SyncDirection direction,
  required SyncStrategy strategy,
});

SyncStatistics getStatistics({DateTime? since});
```

#### `sync_queue_service.dart`
Queue management for sync operations:
- Priority-based task queue
- Concurrent task execution
- Automatic retry with configurable attempts
- Task lifecycle management

**Key Methods**:
```dart
Future<String> addTask({
  required String remotePath,
  required File localFile,
  SyncPriority priority = SyncPriority.normal,
});

Future<void> cancelTask(String taskId);
```

#### `webdav_sync_manager.dart`
High-level synchronization coordinator:
- Integrates all sync services
- Manages auto sync scheduling
- Provides unified API for sync operations
- Exposes sync state via streams

**Key Methods**:
```dart
Future<void> init();
void startAutoSync();
Future<SyncResult> performManualSync({
  required File localFile,
  required String remotePath,
  SyncDirection direction = SyncDirection.bidirectional,
});
```

### UI (`/lib/pages/sync/` & `/lib/widgets/sync/`)

#### Pages
- **`webdav_sync_page.dart`**: Main sync management interface
- **`sync_log_page.dart`**: View and filter sync logs
- **`sync_settings_page.dart`**: Configure sync preferences

#### Widgets
- **`sync_status_indicator.dart`**: Real-time sync status display
- **`sync_progress_card.dart`**: Progress visualization during sync
- **`conflict_item_card.dart`**: Display and resolve conflicts

### Provider (`/lib/providers/`)

#### `webdav_sync_provider.dart`
State management for sync UI:
- Manages sync state (syncing, progress, messages)
- Caches statistics and logs
- Provides reactive updates to UI
- Delegates operations to `WebDavSyncManager`

## Usage Examples

### Initialize Sync Manager

```dart
final syncManager = WebDavSyncManager();
await syncManager.init();
```

### Enable Auto Sync

```dart
await syncManager.setAutoSyncEnabled(true);
await syncManager.setAutoSyncInterval(30); // Every 30 minutes
```

### Perform Manual Sync

```dart
final result = await syncManager.performManualSync(
  localFile: File('/path/to/file'),
  remotePath: 'remote/path/file.json',
  direction: SyncDirection.bidirectional,
);

if (result.success) {
  print('Sync successful');
} else {
  print('Sync failed: ${result.error}');
}
```

### Batch Sync

```dart
final files = {
  'remote/file1.json': File('/local/file1.json'),
  'remote/file2.json': File('/local/file2.json'),
};

final result = await syncManager.performBatchSync(
  files: files,
  direction: SyncDirection.upload,
  onProgress: (current, total) {
    print('Progress: $current/$total');
  },
);

print('Success: ${result.successCount}/${result.totalFiles}');
if (result.hasConflicts) {
  print('Conflicts: ${result.conflicts.length}');
}
```

### Handle Conflicts

```dart
// Listen to conflicts
syncManager.conflictService.conflictStream.listen((conflict) {
  print('Conflict detected: ${conflict.remotePath}');
  // Show UI to user
});

// Resolve conflict
await syncManager.resolveConflict(
  conflictId,
  ConflictResolution.useNewer,
);
```

### Query Sync Logs

```dart
// Get recent logs
final recentLogs = syncManager.getRecentLogs(limit: 50);

// Get failed logs
final failedLogs = syncManager.logService.getFailedLogs();

// Get statistics
final stats = syncManager.getStatistics(
  since: DateTime.now().subtract(Duration(days: 7)),
);
print('Success rate: ${stats.successRateFormatted}');
print('Total size: ${stats.totalSizeFormatted}');
```

### Using the Provider

```dart
// In your widget tree
MultiProvider(
  providers: [
    ChangeNotifierProvider(create: (context) => WebDavSyncProvider(dataSync: context.read<SyncProvider>())),
  ],
  child: MyApp(),
)

// In your widgets
Consumer<WebDavSyncProvider>(
  builder: (context, provider, child) {
    if (provider.isSyncing) {
      return CircularProgressIndicator(
        value: provider.syncProgress,
      );
    }
    // ... other UI
  },
)
```

## Configuration

### Auto Sync Settings

- **Enabled**: Toggle automatic synchronization
- **Interval**: Sync frequency in minutes (5, 10, 15, 30, 60, etc.)
- **WiFi Only**: Only sync when connected to WiFi

### Conflict Resolution Settings

- **Default Strategy**: Choose default conflict resolution method
- **Ask User**: Prompt for resolution (default)
- **Use Newer**: Automatically use most recent version
- **Use Local/Remote**: Always prefer one version

### Advanced Settings

- **Clear Cache**: Remove metadata cache (forces full sync)
- **Clear Old Logs**: Delete logs older than specified days
- **Max Retries**: Configure retry attempts for failed operations
- **Retry Delay**: Set delay between retry attempts

## Performance Considerations

### Hash Calculation
- Uses MD5 for fast hash calculation
- Caches hashes to avoid recalculation
- Suitable for change detection (not for security)

### Metadata Caching
- Stores file metadata in SharedPreferences
- Reduces redundant hash calculations
- Enables quick change detection

### Batch Operations
- Processes multiple files efficiently
- Configurable concurrency limits
- Progress callbacks for UI updates

### Network Optimization
- Exponential backoff for retries
- WiFi-only mode to save mobile data
- Cancellable operations

## Error Handling

### Retry Logic
```dart
// Automatic retry with exponential backoff
int retries = 0;
while (retries < maxRetries) {
  try {
    await uploadFile(remotePath, localFile);
    return;
  } catch (e) {
    retries++;
    if (retries >= maxRetries) rethrow;
    await Future.delayed(Duration(seconds: retries * 2));
  }
}
```

### Error Logging
All errors are logged with:
- Error message
- Stack trace (in debug mode)
- Operation context
- Timestamp

## Testing

### Unit Tests
Test coverage for:
- Hash calculation
- Conflict detection
- Sync logic
- Queue management

### Integration Tests
- End-to-end sync operations
- Conflict resolution flows
- Network error scenarios

## Future Enhancements

1. **Compression**: Compress files before upload
2. **Encryption**: Encrypt sensitive data
3. **Delta Encoding**: Transfer only changed portions
4. **Parallel Uploads**: Multiple concurrent uploads
5. **Background Worker**: True iOS background sync is not implemented.
6. **Smart Scheduling**: Sync during idle times
7. **Bandwidth Limiting**: Throttle sync speed
8. **Selective Sync**: Choose which files to sync

## Dependencies

```yaml
dependencies:
  crypto: ^3.0.0          # File hashing
  shared_preferences: ^2.0.0  # Persistence
  provider: ^6.0.0        # State management
  webdav_client: ^1.0.0   # WebDAV protocol
  intl: ^0.18.0           # Date formatting
```

## Integration with Legado Android

This implementation follows the patterns established in the Android version:
- `/legado/app/src/main/java/io/legado/app/help/storage/Backup.kt`
- `/legado/app/src/main/java/io/legado/app/help/storage/Restore.kt`
- `/legado/app/src/main/java/io/legado/app/lib/webdav/WebDav.kt`

Key similarities:
- Incremental backup/restore strategies
- Conflict detection and resolution
- Progress tracking and logging
- Network error handling

## License

This module is part of the Legado iOS project and follows the same license.
