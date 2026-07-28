import 'dart:convert';
import 'dart:io';

import '../hash/local_sha256.dart';

/// Current source-identity schema used by the default key generator.
const int keySchemaVersion = 2;

/// Current physical directory layout for persistent blobs.
const int diskLayoutVersion = 1;

/// Current metadata record schema.
const int metadataSchemaVersion = 1;

/// Returns a confined, versioned blob directory for [containerName].
String blobDirectoryFor(String cacheRoot, String containerName) {
  final namespace = localSha256Hex(
    utf8.encode('all_image_cache|blobs|v$diskLayoutVersion|$containerName'),
  );
  return '$cacheRoot${Platform.pathSeparator}blobs'
      '${Platform.pathSeparator}v$diskLayoutVersion'
      '${Platform.pathSeparator}$namespace';
}
