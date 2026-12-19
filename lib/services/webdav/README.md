# WebDAV Service

A comprehensive WebDAV client wrapper for cloud synchronization in the Legado iOS app.

## Features

- Connection management and authentication
- File upload/download operations with progress tracking
- Directory listing and creation
- File existence checking and metadata retrieval
- Automatic configuration persistence
- Comprehensive error handling

## Usage

### Initialization

```dart
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/models/webdav_config.dart';

final webDavService = WebDavService();
await webDavService.init();
```

### Configuration

```dart
final config = WebDavConfig(
  url: 'https://your-webdav-server.com',
  username: 'your-username',
  password: 'your-password',
  directory: 'legado', // Optional base directory
);

await webDavService.configure(config);
```

### Upload File

```dart
final localFile = File('/path/to/local/file.txt');
await webDavService.uploadFile(
  localFile,
  'backup/file.txt',
  onProgress: (sent, total) {
    print('Upload progress: $sent / $total');
  },
);
```

### Download File

```dart
final localFile = File('/path/to/save/file.txt');
await webDavService.downloadFile(
  'backup/file.txt',
  localFile,
  onProgress: (received, total) {
    print('Download progress: $received / $total');
  },
);
```

### List Directory

```dart
final files = await webDavService.listDirectory('backup');
for (final file in files) {
  print('${file.name} - ${file.size} bytes - ${file.isDirectory ? 'DIR' : 'FILE'}');
}
```

### Check File Existence

```dart
final exists = await webDavService.fileExists('backup/file.txt');
if (exists) {
  print('File exists on server');
}
```

### Delete File

```dart
await webDavService.deleteFile('backup/file.txt');
```

### Get File Info

```dart
final fileInfo = await webDavService.getFileInfo('backup/file.txt');
print('Size: ${fileInfo?.size} bytes');
print('Modified: ${fileInfo?.modifiedTime}');
print('Type: ${fileInfo?.contentType}');
```

## Error Handling

The service uses custom exceptions for different error scenarios:

```dart
import 'package:legado_ios/services/webdav/webdav_exceptions.dart';

try {
  await webDavService.uploadFile(file, 'remote/path.txt');
} on WebDavConfigException catch (e) {
  print('Configuration error: $e');
} on WebDavConnectionException catch (e) {
  print('Connection error: $e');
} on WebDavOperationException catch (e) {
  print('Operation failed: $e');
} catch (e) {
  print('Unexpected error: $e');
}
```

## Integration with Sync Manager

The WebDAV service is designed to work with the `WebDavSyncManager`:

```dart
import 'package:legado_ios/services/sync/webdav_sync_manager.dart';

final syncManager = WebDavSyncManager();
await syncManager.init();

// Perform sync operations
await syncManager.performManualSync(
  localFile: File('local/path.txt'),
  remotePath: 'remote/path.txt',
);
```

## Notes

- iOS stores the account in the device-only Keychain. SharedPreferences holds the active entry marker, not the password. A replacement is written to a separate entry and read back before activation. Existing plaintext preferences are removed after successful migration. Other platforms use SharedPreferences.
- First-time bidirectional writes require a server that honors `If-None-Match: *`. A `412` means another device created the file: read the winner and resolve the conflict. A failed probe is not evidence of absence.
- The service uses a singleton pattern - use `WebDavService()` to get the instance
- All paths are relative to the configured base directory
- Connection timeout: 30 seconds
- Send/Receive timeout: 60 seconds
