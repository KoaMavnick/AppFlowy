import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:appflowy/plugins/security/security_vault_service.dart';
import 'package:appflowy_backend/dispatch/dispatch.dart';
import 'package:appflowy_backend/protobuf/flowy-error/errors.pb.dart';
import 'package:appflowy_backend/protobuf/flowy-search/notification.pb.dart';
import 'package:appflowy_backend/protobuf/flowy-search/query.pb.dart';
import 'package:appflowy_backend/protobuf/flowy-search/result.pb.dart';
import 'package:appflowy_result/appflowy_result.dart';
import 'package:fixnum/fixnum.dart';

class SearchBackendService {
  static Future<FlowyResult<SearchResponseStream, FlowyError>> performSearch(
    String keyword,
  ) async {
    final searchId = DateTime.now().millisecondsSinceEpoch.toString();
    final stream = SearchResponseStream(searchId: searchId, keyword: keyword);

    final request = SearchQueryPB(
      search: keyword,
      searchId: searchId,
      streamPort: Int64(stream.nativePort),
    );

    unawaited(SearchEventStreamSearch(request).send());
    return FlowyResult.success(stream);
  }
}

class SearchResponseStream {
  SearchResponseStream({
    required this.searchId,
    this.keyword = '',
  }) {
    _port.handler = _controller.add;
    _subscription = _controller.stream.listen(
      (Uint8List data) => _onResultsChanged(data),
    );
  }

  final String searchId;
  final String keyword;
  final RawReceivePort _port = RawReceivePort();
  final StreamController<Uint8List> _controller = StreamController.broadcast();
  late StreamSubscription<Uint8List> _subscription;
  void Function(
    List<SearchResponseItemPB> items,
    String searchId,
    bool searching,
    bool generatingAIOverview,
  )? _onServerItems;
  void Function(
    List<SearchSummaryPB> summaries,
    String searchId,
    bool searching,
    bool generatingAIOverview,
  )? _onSummaries;

  void Function(
    List<LocalSearchResponseItemPB> items,
    String searchId,
  )? _onLocalItems;

  void Function(String searchId)? _onFinished;
  int get nativePort => _port.sendPort.nativePort;

  Future<void> dispose() async {
    await _subscription.cancel();
    _port.close();
  }

  void _onResultsChanged(Uint8List data) {
    final searchState = SearchStatePB.fromBuffer(data);

    if (searchState.hasResponse()) {
      if (searchState.response.hasSearchResult()) {
        final safeItems = searchState.response.searchResult.items
            .where(
              (it) => SecurityVaultService.instance.shouldIncludeInSearch(
                viewId: it.id,
                displayName: it.displayName,
                query: keyword,
              ),
            )
            .toList();
        _onServerItems?.call(
          safeItems,
          searchId,
          searchState.response.searching,
          searchState.response.generatingAiSummary,
        );
      }
      if (searchState.response.hasSearchSummary()) {
        _onSummaries?.call(
          searchState.response.searchSummary.items,
          searchId,
          searchState.response.searching,
          searchState.response.generatingAiSummary,
        );
      }

      if (searchState.response.hasLocalSearchResult()) {
        final safeLocal = searchState.response.localSearchResult.items
            .where(
              (it) => SecurityVaultService.instance.shouldIncludeInSearch(
                viewId: it.id,
                displayName: it.displayName,
                query: keyword,
              ),
            )
            .toList();
        _onLocalItems?.call(
          safeLocal,
          searchId,
        );
      }
    } else {
      _onFinished?.call(searchId);
    }
  }

  void listen({
    required void Function(
      List<SearchResponseItemPB> items,
      String searchId,
      bool isLoading,
      bool generatingAIOverview,
    )? onServerItems,
    required void Function(
      List<SearchSummaryPB> summaries,
      String searchId,
      bool isLoading,
      bool generatingAIOverview,
    )? onSummaries,
    required void Function(
      List<LocalSearchResponseItemPB> items,
      String searchId,
    )? onLocalItems,
    required void Function(String searchId)? onFinished,
  }) {
    _onServerItems = onServerItems;
    _onSummaries = onSummaries;
    _onLocalItems = onLocalItems;
    _onFinished = onFinished;
  }
}
