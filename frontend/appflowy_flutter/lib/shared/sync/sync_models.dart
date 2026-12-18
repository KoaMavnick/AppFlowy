enum SyncItemType {
  folderTree('folder_tree'),
  document('document'),
  database('database'),
  databaseRow('database_row'),
  writingProject('writing_project'),
  task('task'),
  habit('habit'),
  counter('counter'),
  sheet('sheet'),
  calendarEvent('calendar_event'),
  userTemplate('user_template'),
  syncedBlock('synced_block'),
  securityVault('security_vault'),
  appearance('appearance'),
  customFont('custom_font'),
  recordingManifest('recording_manifest'),
  mediaBlob('media_blob');

  const SyncItemType(this.id);
  final String id;

  static SyncItemType fromId(String? raw) {
    return SyncItemType.values.firstWhere(
      (e) => e.id == raw,
      orElse: () => SyncItemType.document,
    );
  }
}

enum SyncOp {
  upsert('upsert'),
  delete('delete'),
  move('move'),
  counterDelta('counter_delta');

  const SyncOp(this.id);
  final String id;

  static SyncOp fromId(String? raw) {
    return SyncOp.values.firstWhere(
      (e) => e.id == raw,
      orElse: () => SyncOp.upsert,
    );
  }
}

enum SyncStateKind {
  signedOut,
  paused,
  offline,
  syncing,
  synced,
  error,
}

class SyncChangeRecord {
  const SyncChangeRecord({
    required this.changeId,
    required this.itemId,
    required this.itemType,
    required this.op,
    required this.hlc,
    required this.deviceId,
    this.schemaVersion = 2,
    this.payload = const {},
    this.fieldHlc = const {},
    this.compressed = false,
    this.compressedB64,
    this.chunkIndex = 0,
    this.chunkCount = 1,
    this.chunkGroupId,
    this.sha256 = '',
    this.createdAtMs = 0,
    this.retryCount = 0,
    this.nextRetryMs = 0,
  });

  factory SyncChangeRecord.fromJson(Map<String, dynamic> json) {
    final rawFieldHlc = json['fieldHlc'];
    final parsedFieldHlc = <String, String>{};
    if (rawFieldHlc is Map) {
      rawFieldHlc.forEach((k, v) {
        if (k != null && v != null) {
          parsedFieldHlc[k.toString()] = v.toString();
        }
      });
    }
    return SyncChangeRecord(
      changeId: (json['changeId'] ?? '').toString(),
      itemId: (json['itemId'] ?? '').toString(),
      itemType: SyncItemType.fromId(json['itemType']?.toString()),
      op: SyncOp.fromId(json['op']?.toString()),
      hlc: (json['hlc'] ?? '').toString(),
      deviceId: (json['deviceId'] ?? '').toString(),
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 2,
      payload: (json['payload'] as Map?)?.cast<String, dynamic>() ?? const {},
      fieldHlc: parsedFieldHlc,
      compressed: json['compressed'] == true,
      compressedB64: json['compressedB64']?.toString(),
      chunkIndex: (json['chunkIndex'] as num?)?.toInt() ?? 0,
      chunkCount: (json['chunkCount'] as num?)?.toInt() ?? 1,
      chunkGroupId: json['chunkGroupId']?.toString(),
      sha256: (json['sha256'] ?? '').toString(),
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
      retryCount: (json['retryCount'] as num?)?.toInt() ?? 0,
      nextRetryMs: (json['nextRetryMs'] as num?)?.toInt() ?? 0,
    );
  }

  final String changeId;
  final String itemId;
  final SyncItemType itemType;
  final SyncOp op;
  final String hlc;
  final String deviceId;
  final int schemaVersion;
  final Map<String, dynamic> payload;
  final Map<String, String> fieldHlc;
  final bool compressed;
  final String? compressedB64;
  final int chunkIndex;
  final int chunkCount;
  final String? chunkGroupId;
  final String sha256;
  final int createdAtMs;
  final int retryCount;
  final int nextRetryMs;

  String get compositeKey => '${itemType.id}:$itemId';

  SyncChangeRecord copyWith({
    String? changeId,
    String? itemId,
    SyncItemType? itemType,
    SyncOp? op,
    String? hlc,
    String? deviceId,
    int? schemaVersion,
    Map<String, dynamic>? payload,
    Map<String, String>? fieldHlc,
    bool? compressed,
    String? compressedB64,
    int? chunkIndex,
    int? chunkCount,
    String? chunkGroupId,
    String? sha256,
    int? createdAtMs,
    int? retryCount,
    int? nextRetryMs,
  }) =>
      SyncChangeRecord(
        changeId: changeId ?? this.changeId,
        itemId: itemId ?? this.itemId,
        itemType: itemType ?? this.itemType,
        op: op ?? this.op,
        hlc: hlc ?? this.hlc,
        deviceId: deviceId ?? this.deviceId,
        schemaVersion: schemaVersion ?? this.schemaVersion,
        payload: payload ?? this.payload,
        fieldHlc: fieldHlc ?? this.fieldHlc,
        compressed: compressed ?? this.compressed,
        compressedB64: compressedB64 ?? this.compressedB64,
        chunkIndex: chunkIndex ?? this.chunkIndex,
        chunkCount: chunkCount ?? this.chunkCount,
        chunkGroupId: chunkGroupId ?? this.chunkGroupId,
        sha256: sha256 ?? this.sha256,
        createdAtMs: createdAtMs ?? this.createdAtMs,
        retryCount: retryCount ?? this.retryCount,
        nextRetryMs: nextRetryMs ?? this.nextRetryMs,
      );

  Map<String, dynamic> toJson() => {
        'changeId': changeId,
        'itemId': itemId,
        'itemType': itemType.id,
        'op': op.id,
        'hlc': hlc,
        'deviceId': deviceId,
        'schemaVersion': schemaVersion,
        'payload': payload,
        if (fieldHlc.isNotEmpty) 'fieldHlc': fieldHlc,
        'compressed': compressed,
        if (compressedB64 != null) 'compressedB64': compressedB64,
        'chunkIndex': chunkIndex,
        'chunkCount': chunkCount,
        if (chunkGroupId != null) 'chunkGroupId': chunkGroupId,
        'sha256': sha256,
        'createdAtMs': createdAtMs,
        'retryCount': retryCount,
        'nextRetryMs': nextRetryMs,
      };
}

class SyncTombstone {
  const SyncTombstone({
    required this.compositeKey,
    required this.itemId,
    required this.itemType,
    required this.deletedAtHlc,
    required this.deletedAtMs,
    required this.deviceId,
  });

  factory SyncTombstone.fromJson(Map<String, dynamic> json) => SyncTombstone(
        compositeKey: (json['compositeKey'] ?? '').toString(),
        itemId: (json['itemId'] ?? '').toString(),
        itemType: SyncItemType.fromId(json['itemType']?.toString()),
        deletedAtHlc: (json['deletedAtHlc'] ?? '').toString(),
        deletedAtMs: (json['deletedAtMs'] as num?)?.toInt() ?? 0,
        deviceId: (json['deviceId'] ?? '').toString(),
      );

  final String compositeKey;
  final String itemId;
  final SyncItemType itemType;
  final String deletedAtHlc;
  final int deletedAtMs;
  final String deviceId;

  Map<String, dynamic> toJson() => {
        'compositeKey': compositeKey,
        'itemId': itemId,
        'itemType': itemType.id,
        'deletedAtHlc': deletedAtHlc,
        'deletedAtMs': deletedAtMs,
        'deviceId': deviceId,
      };
}

class ConflictCopyRecord {
  const ConflictCopyRecord({
    required this.conflictId,
    required this.itemId,
    required this.itemType,
    required this.title,
    required this.localDeviceId,
    required this.remoteDeviceId,
    required this.localHlc,
    required this.remoteHlc,
    required this.localSummary,
    required this.remoteSummary,
    required this.localPayload,
    required this.remotePayload,
    required this.createdAtMs,
    this.resolved = false,
    this.resolution = '',
  });

  factory ConflictCopyRecord.fromJson(Map<String, dynamic> json) =>
      ConflictCopyRecord(
        conflictId: (json['conflictId'] ?? '').toString(),
        itemId: (json['itemId'] ?? '').toString(),
        itemType: SyncItemType.fromId(json['itemType']?.toString()),
        title: (json['title'] ?? '').toString(),
        localDeviceId: (json['localDeviceId'] ?? '').toString(),
        remoteDeviceId: (json['remoteDeviceId'] ?? '').toString(),
        localHlc: (json['localHlc'] ?? '').toString(),
        remoteHlc: (json['remoteHlc'] ?? '').toString(),
        localSummary: (json['localSummary'] ?? '').toString(),
        remoteSummary: (json['remoteSummary'] ?? '').toString(),
        localPayload:
            (json['localPayload'] as Map?)?.cast<String, dynamic>() ?? const {},
        remotePayload:
            (json['remotePayload'] as Map?)?.cast<String, dynamic>() ?? const {},
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
        resolved: json['resolved'] == true,
        resolution: (json['resolution'] ?? '').toString(),
      );

  final String conflictId;
  final String itemId;
  final SyncItemType itemType;
  final String title;
  final String localDeviceId;
  final String remoteDeviceId;
  final String localHlc;
  final String remoteHlc;
  final String localSummary;
  final String remoteSummary;
  final Map<String, dynamic> localPayload;
  final Map<String, dynamic> remotePayload;
  final int createdAtMs;
  final bool resolved;
  final String resolution;

  ConflictCopyRecord copyWith({
    bool? resolved,
    String? resolution,
  }) =>
      ConflictCopyRecord(
        conflictId: conflictId,
        itemId: itemId,
        itemType: itemType,
        title: title,
        localDeviceId: localDeviceId,
        remoteDeviceId: remoteDeviceId,
        localHlc: localHlc,
        remoteHlc: remoteHlc,
        localSummary: localSummary,
        remoteSummary: remoteSummary,
        localPayload: localPayload,
        remotePayload: remotePayload,
        createdAtMs: createdAtMs,
        resolved: resolved ?? this.resolved,
        resolution: resolution ?? this.resolution,
      );

  Map<String, dynamic> toJson() => {
        'conflictId': conflictId,
        'itemId': itemId,
        'itemType': itemType.id,
        'title': title,
        'localDeviceId': localDeviceId,
        'remoteDeviceId': remoteDeviceId,
        'localHlc': localHlc,
        'remoteHlc': remoteHlc,
        'localSummary': localSummary,
        'remoteSummary': remoteSummary,
        'localPayload': localPayload,
        'remotePayload': remotePayload,
        'createdAtMs': createdAtMs,
        'resolved': resolved,
        'resolution': resolution,
      };
}

class SyncDeviceInfo {
  const SyncDeviceInfo({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.lastSeenMs,
    this.appVersion = '',
    this.fcmToken = '',
    this.isCurrent = false,
  });

  factory SyncDeviceInfo.fromJson(
    Map<String, dynamic> json, {
    String? currentDeviceId,
  }) {
    final id = (json['deviceId'] ?? '').toString();
    return SyncDeviceInfo(
      deviceId: id,
      name: (json['name'] ?? id).toString(),
      platform: (json['platform'] ?? 'unknown').toString(),
      lastSeenMs: (json['lastSeenMs'] as num?)?.toInt() ?? 0,
      appVersion: (json['appVersion'] ?? '').toString(),
      fcmToken: (json['fcmToken'] ?? '').toString(),
      isCurrent: currentDeviceId != null && id == currentDeviceId,
    );
  }

  final String deviceId;
  final String name;
  final String platform;
  final int lastSeenMs;
  final String appVersion;
  final String fcmToken;
  final bool isCurrent;

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'name': name,
        'platform': platform,
        'lastSeenMs': lastSeenMs,
        'appVersion': appVersion,
        if (fcmToken.isNotEmpty) 'fcmToken': fcmToken,
      };
}

class SyncErrorEntry {
  const SyncErrorEntry({
    required this.timestampMs,
    required this.message,
    this.code = '',
    this.itemRef = '',
  });

  factory SyncErrorEntry.fromJson(Map<String, dynamic> json) => SyncErrorEntry(
        timestampMs: (json['timestampMs'] as num?)?.toInt() ?? 0,
        message: (json['message'] ?? '').toString(),
        code: (json['code'] ?? '').toString(),
        itemRef: (json['itemRef'] ?? '').toString(),
      );

  final int timestampMs;
  final String message;
  final String code;
  final String itemRef;

  Map<String, dynamic> toJson() => {
        'timestampMs': timestampMs,
        'message': message,
        if (code.isNotEmpty) 'code': code,
        if (itemRef.isNotEmpty) 'itemRef': itemRef,
      };
}

class SyncDryRunReport {
  const SyncDryRunReport({
    required this.toUploadCount,
    required this.toDownloadCount,
    required this.conflictCount,
    required this.tombstoneCount,
    this.uploadItems = const [],
    this.downloadItems = const [],
    this.conflictItems = const [],
    this.backupPath = '',
  });

  final int toUploadCount;
  final int toDownloadCount;
  final int conflictCount;
  final int tombstoneCount;
  final List<String> uploadItems;
  final List<String> downloadItems;
  final List<String> conflictItems;
  final String backupPath;
}

class SyncReconcileReport {
  const SyncReconcileReport({
    required this.timestampMs,
    required this.matched,
    required this.requeuedUploads,
    required this.refetchedRemote,
    required this.localCounts,
    required this.remoteCounts,
  });

  final int timestampMs;
  final bool matched;
  final int requeuedUploads;
  final int refetchedRemote;
  final Map<String, int> localCounts;
  final Map<String, int> remoteCounts;
}

enum SyncMediaTransferState {
  pending,
  uploading,
  downloading,
  remotePlaceholder,
  completed,
  failed,
}

class SyncMediaTask {
  const SyncMediaTask({
    required this.mediaId,
    required this.sha256,
    required this.remotePath,
    required this.localPath,
    required this.fileName,
    this.mimeType = 'application/octet-stream',
    this.byteSize = 0,
    this.uploadedBytes = 0,
    this.state = SyncMediaTransferState.pending,
    this.retryCount = 0,
    this.nextRetryMs = 0,
    this.lastError = '',
    this.hlc = '',
  });

  factory SyncMediaTask.fromJson(Map<String, dynamic> json) => SyncMediaTask(
        mediaId: (json['mediaId'] ?? '').toString(),
        sha256: (json['sha256'] ?? '').toString(),
        remotePath: (json['remotePath'] ?? '').toString(),
        localPath: (json['localPath'] ?? '').toString(),
        fileName: (json['fileName'] ?? '').toString(),
        mimeType:
            (json['mimeType'] ?? 'application/octet-stream').toString(),
        byteSize: (json['byteSize'] as num?)?.toInt() ?? 0,
        uploadedBytes: (json['uploadedBytes'] as num?)?.toInt() ?? 0,
        state: SyncMediaTransferState.values.firstWhere(
          (e) => e.name == json['state']?.toString(),
          orElse: () => SyncMediaTransferState.pending,
        ),
        retryCount: (json['retryCount'] as num?)?.toInt() ?? 0,
        nextRetryMs: (json['nextRetryMs'] as num?)?.toInt() ?? 0,
        lastError: (json['lastError'] ?? '').toString(),
        hlc: (json['hlc'] ?? '').toString(),
      );

  final String mediaId;
  final String sha256;
  final String remotePath;
  final String localPath;
  final String fileName;
  final String mimeType;
  final int byteSize;
  final int uploadedBytes;
  final SyncMediaTransferState state;
  final int retryCount;
  final int nextRetryMs;
  final String lastError;
  final String hlc;

  SyncMediaTask copyWith({
    String? remotePath,
    String? localPath,
    int? uploadedBytes,
    SyncMediaTransferState? state,
    int? retryCount,
    int? nextRetryMs,
    String? lastError,
    String? hlc,
  }) =>
      SyncMediaTask(
        mediaId: mediaId,
        sha256: sha256,
        remotePath: remotePath ?? this.remotePath,
        localPath: localPath ?? this.localPath,
        fileName: fileName,
        mimeType: mimeType,
        byteSize: byteSize,
        uploadedBytes: uploadedBytes ?? this.uploadedBytes,
        state: state ?? this.state,
        retryCount: retryCount ?? this.retryCount,
        nextRetryMs: nextRetryMs ?? this.nextRetryMs,
        lastError: lastError ?? this.lastError,
        hlc: hlc ?? this.hlc,
      );

  Map<String, dynamic> toJson() => {
        'mediaId': mediaId,
        'sha256': sha256,
        'remotePath': remotePath,
        'localPath': localPath,
        'fileName': fileName,
        'mimeType': mimeType,
        'byteSize': byteSize,
        'uploadedBytes': uploadedBytes,
        'state': state.name,
        'retryCount': retryCount,
        'nextRetryMs': nextRetryMs,
        'lastError': lastError,
        'hlc': hlc,
      };
}

class SyncStatusSnapshot {
  const SyncStatusSnapshot({
    this.kind = SyncStateKind.signedOut,
    this.lastSuccessMs = 0,
    this.pendingOutboxCount = 0,
    this.pendingMediaCount = 0,
    this.unresolvedConflicts = 0,
    this.bootstrapProgress = 1.0,
    this.isBootstrapping = false,
    this.paused = false,
    this.wifiOnlyMedia = false,
    this.keepInTrayOnClose = true,
    this.lastError,
    this.lastReconcile,
  });

  final SyncStateKind kind;
  final int lastSuccessMs;
  final int pendingOutboxCount;
  final int pendingMediaCount;
  final int unresolvedConflicts;
  final double bootstrapProgress;
  final bool isBootstrapping;
  final bool paused;
  final bool wifiOnlyMedia;
  final bool keepInTrayOnClose;
  final String? lastError;
  final SyncReconcileReport? lastReconcile;

  SyncStatusSnapshot copyWith({
    SyncStateKind? kind,
    int? lastSuccessMs,
    int? pendingOutboxCount,
    int? pendingMediaCount,
    int? unresolvedConflicts,
    double? bootstrapProgress,
    bool? isBootstrapping,
    bool? paused,
    bool? wifiOnlyMedia,
    bool? keepInTrayOnClose,
    String? lastError,
    bool clearError = false,
    SyncReconcileReport? lastReconcile,
  }) =>
      SyncStatusSnapshot(
        kind: kind ?? this.kind,
        lastSuccessMs: lastSuccessMs ?? this.lastSuccessMs,
        pendingOutboxCount: pendingOutboxCount ?? this.pendingOutboxCount,
        pendingMediaCount: pendingMediaCount ?? this.pendingMediaCount,
        unresolvedConflicts: unresolvedConflicts ?? this.unresolvedConflicts,
        bootstrapProgress: bootstrapProgress ?? this.bootstrapProgress,
        isBootstrapping: isBootstrapping ?? this.isBootstrapping,
        paused: paused ?? this.paused,
        wifiOnlyMedia: wifiOnlyMedia ?? this.wifiOnlyMedia,
        keepInTrayOnClose: keepInTrayOnClose ?? this.keepInTrayOnClose,
        lastError: clearError ? null : (lastError ?? this.lastError),
        lastReconcile: lastReconcile ?? this.lastReconcile,
      );
}
