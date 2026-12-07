import 'dart:async';

import 'package:file_cast/domain/models/requisition.dart';
import 'package:file_cast/domain/repositories/connectivity_repository.dart';
import 'package:file_cast/domain/repositories/requisition_repository.dart';
import 'package:file_cast/ui/features/requisitions/list/view_models/requisition_list_state.dart';
import 'package:flutter/foundation.dart';

class RequisitionListViewModel extends ChangeNotifier {
  RequisitionListViewModel({
    required RequisitionRepository repository,
    required ConnectivityRepository connectivity,
  }) : _repository = repository,
       _connectivity = connectivity,
       _connectivityStatus = connectivity.currentStatus;

  static const _pageSize = 20;
  static const _queryDebounce = Duration(milliseconds: 350);

  final RequisitionRepository _repository;
  final ConnectivityRepository _connectivity;
  StreamSubscription<ConnectivityStatus>? _connectivitySubscription;
  ConnectivityStatus _connectivityStatus;

  RequisitionListState _state = const RequisitionListState();
  Timer? _queryDebounceTimer;
  bool _isLoadingFirstPage = false;
  bool _isLoadingMore = false;
  bool _hasMore = false;
  int _nextPage = 1;
  int _requestSequence = 0;
  bool _reloadWhenReady = false;
  bool _mineOnly = false;
  String? _loadMoreError;
  String? _finalizingId;
  final Map<String, RequisitionLocation> _locations = {};
  final Map<String, int> _documentEvidenceCounts = {};

  RequisitionListState get state => _state;
  List<Requisition> get visibleItems => _state.filteredItems;
  RequisitionLocation? locationFor(String requisitionId) =>
      _locations[requisitionId];
  int documentEvidenceCountFor(String requisitionId) =>
      _documentEvidenceCounts[requisitionId] ?? 0;
  bool get hasMore => _hasMore;
  bool get mineOnly => _mineOnly;
  bool get isLoadingMore => _isLoadingMore;
  String? get loadMoreError => _loadMoreError;
  bool get isFinalizing => _finalizingId != null;
  bool get isWorkingOffline =>
      _connectivityStatus == ConnectivityStatus.offline ||
      _connectivityStatus == ConnectivityStatus.limited;

  @override
  void dispose() {
    _queryDebounceTimer?.cancel();
    _connectivitySubscription?.cancel();
    super.dispose();
  }

  Future<void> load() {
    _connectivitySubscription ??= _connectivity.changes.listen((status) {
      final wasWorkingOffline = isWorkingOffline;
      _connectivityStatus = status;
      notifyListeners();
      if (wasWorkingOffline && status == ConnectivityStatus.online) {
        unawaited(_loadFirstPage(showRefreshing: true));
      }
    });
    return _loadFirstPage();
  }

  Future<void> refresh() => _loadFirstPage(showRefreshing: true);

  void updateQuery(String value) {
    _state = _state.copyWith(query: value);
    _hasMore = false;
    _loadMoreError = null;
    notifyListeners();
    _queryDebounceTimer?.cancel();
    _queryDebounceTimer = Timer(_queryDebounce, () {
      unawaited(_loadFirstPage());
    });
  }

  void updateStatus(RequisitionStatus? value) {
    _state = _state.copyWith(statusFilter: value);
    _queryDebounceTimer?.cancel();
    notifyListeners();
    unawaited(_loadFirstPage());
  }

  void updateMineOnly(bool value) {
    if (_mineOnly == value) return;
    _mineOnly = value;
    _queryDebounceTimer?.cancel();
    _hasMore = false;
    _loadMoreError = null;
    _state = _state.copyWith(
      items: const <Requisition>[],
      filteredItems: const <Requisition>[],
      phase: RequisitionListPhase.loading,
    );
    notifyListeners();
    unawaited(_loadFirstPage());
  }

  void updateDateRange({DateTime? start, DateTime? end}) {
    _state = _state.copyWith(startDate: start, endDate: end);
    _queryDebounceTimer?.cancel();
    _hasMore = false;
    _loadMoreError = null;
    _applyDateFilter();
    unawaited(_loadFirstPage());
  }

  void clearFilters() {
    _queryDebounceTimer?.cancel();
    _mineOnly = false;
    _state = _state.copyWith(
      query: '',
      statusFilter: null,
      startDate: null,
      endDate: null,
    );
    _hasMore = false;
    _loadMoreError = null;
    notifyListeners();
    unawaited(_loadFirstPage());
  }

  Future<void> loadMore() async {
    if (!_hasMore || _isLoadingMore || _isLoadingFirstPage) return;

    final mineOnly = _mineOnly;
    _isLoadingMore = true;
    _loadMoreError = null;
    notifyListeners();

    try {
      final page = await _repository.getRequisitions(
        page: _nextPage,
        limit: _pageSize,
        search: _state.query,
        status: _state.statusFilter,
        mineOnly: mineOnly,
        startAt: _state.startDate,
        endBefore: _endBefore,
      );
      if (mineOnly != _mineOnly) return;
      final merged = _mergeUnique(_state.items, page.items);
      final incomingIds = page.items.map((item) => item.id).toSet();
      _locations.removeWhere((id, _) => incomingIds.contains(id));
      _locations.addAll(page.locations);
      _documentEvidenceCounts.removeWhere(
        (id, _) => incomingIds.contains(id),
      );
      _documentEvidenceCounts.addAll(page.documentEvidenceCounts);
      _nextPage = page.page + 1;
      _hasMore = page.page < page.pageCount;
      final filtered = _filterByDate(merged);
      _state = _state.copyWith(
        items: List<Requisition>.unmodifiable(merged),
        filteredItems: filtered,
        page: page.page,
        pageSize: _pageSize,
        phase: filtered.isEmpty && !_hasMore
            ? RequisitionListPhase.empty
            : RequisitionListPhase.content,
        errorMessage: null,
      );
    } catch (_) {
      _loadMoreError = 'No se pudo cargar más requisas.';
    } finally {
      _isLoadingMore = false;
      notifyListeners();
      if (_reloadWhenReady && !_isLoadingFirstPage) {
        _reloadWhenReady = false;
        unawaited(_loadFirstPage());
      }
    }
  }

  Future<String?> finalizeRequisition(String requisitionId) async {
    if (isWorkingOffline) {
      return 'La requisa sólo puede finalizarse cuando exista conexión con el servidor.';
    }
    if (_finalizingId != null) return 'Ya se está finalizando una requisa.';

    _finalizingId = requisitionId;
    notifyListeners();
    try {
      await _repository.finalizeRequisition(requisitionId);
      await _loadFirstPage();
      return null;
    } catch (error) {
      return _messageFromError(
        error,
        fallback: 'No se pudo finalizar la requisa.',
      );
    } finally {
      _finalizingId = null;
      notifyListeners();
    }
  }

  Future<void> _loadFirstPage({bool showRefreshing = false}) async {
    if (_isLoadingFirstPage || _isLoadingMore) {
      _reloadWhenReady = true;
      return;
    }

    _isLoadingFirstPage = true;
    final requestId = ++_requestSequence;
    final mineOnly = _mineOnly;
    _nextPage = 1;
    _hasMore = false;
    _loadMoreError = null;

    final keepContent = showRefreshing && _state.items.isNotEmpty;
    _state = _state.copyWith(
      phase: keepContent
          ? RequisitionListPhase.content
          : RequisitionListPhase.loading,
      isRefreshing: showRefreshing,
      errorMessage: null,
      page: 0,
      pageSize: _pageSize,
    );
    notifyListeners();

    try {
      final page = await _repository.getRequisitions(
        page: 1,
        limit: _pageSize,
        search: _state.query,
        status: _state.statusFilter,
        mineOnly: mineOnly,
        startAt: _state.startDate,
        endBefore: _endBefore,
      );
      if (requestId != _requestSequence || mineOnly != _mineOnly) return;

      final filtered = _filterByDate(page.items);
      final incomingIds = page.items.map((item) => item.id).toSet();
      _locations.removeWhere((id, _) => incomingIds.contains(id));
      _locations.addAll(page.locations);
      _documentEvidenceCounts.removeWhere(
        (id, _) => incomingIds.contains(id),
      );
      _documentEvidenceCounts.addAll(page.documentEvidenceCounts);
      _nextPage = page.page + 1;
      _hasMore = page.page < page.pageCount;
      _state = _state.copyWith(
        items: List<Requisition>.unmodifiable(page.items),
        filteredItems: filtered,
        page: page.page,
        pageSize: _pageSize,
        phase: filtered.isEmpty && !_hasMore
            ? RequisitionListPhase.empty
            : RequisitionListPhase.content,
        isRefreshing: false,
        errorMessage: null,
      );
    } catch (error) {
      if (requestId != _requestSequence || mineOnly != _mineOnly) return;
      _state = _state.copyWith(
        phase: keepContent
            ? RequisitionListPhase.content
            : RequisitionListPhase.error,
        isRefreshing: false,
        errorMessage: keepContent
            ? 'No se pudo actualizar el listado.'
            : _messageFromError(
                error,
                fallback: 'No se pudo cargar el listado de requisas.',
              ),
      );
    } finally {
      if (requestId == _requestSequence) {
        _isLoadingFirstPage = false;
        notifyListeners();
        if (_reloadWhenReady) {
          _reloadWhenReady = false;
          unawaited(_loadFirstPage());
        }
      }
    }
  }

  void _applyDateFilter() {
    final filtered = _filterByDate(_state.items);
    _state = _state.copyWith(
      filteredItems: filtered,
      phase: filtered.isEmpty && !_hasMore
          ? RequisitionListPhase.empty
          : RequisitionListPhase.content,
    );
    notifyListeners();
  }

  DateTime? get _endBefore {
    final end = _state.endDate;
    return end == null ? null : DateTime(end.year, end.month, end.day + 1);
  }

  List<Requisition> _filterByDate(Iterable<Requisition> items) {
    final endExclusive = _state.endDate == null
        ? null
        : DateTime(
            _state.endDate!.year,
            _state.endDate!.month,
            _state.endDate!.day + 1,
          );

    return List<Requisition>.unmodifiable(
      items.where((item) {
        final matchesStart =
            _state.startDate == null ||
            !item.registeredAt.isBefore(_state.startDate!);
        final matchesEnd =
            endExclusive == null || item.registeredAt.isBefore(endExclusive);
        return matchesStart && matchesEnd;
      }),
    );
  }

  List<Requisition> _mergeUnique(
    Iterable<Requisition> current,
    Iterable<Requisition> incoming,
  ) {
    final byId = <String, Requisition>{
      for (final item in current) item.id: item,
    };
    for (final item in incoming) {
      byId[item.id] = item;
    }
    return byId.values.toList(growable: false);
  }

  String _messageFromError(Object error, {required String fallback}) {
    final message = error.toString().replaceFirst('Bad state: ', '').trim();
    return message.isEmpty ? fallback : message;
  }
}
