import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:appflowy/plugins/productivity/productivity_store.dart';
import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nanoid/nanoid.dart';
import 'package:provider/provider.dart';

class CounterBlockKeys {
  const CounterBlockKeys._();

  static const String type = 'notely_counter';
  static const String counterId = 'counter_id';
  static const String label = 'label';
  static const String value = 'value';
  static const String step = 'step';
  static const String minValue = 'min_value';
  static const String maxValue = 'max_value';
  static const String showHistory = 'show_history';
  static const String historyDeltas = 'history_deltas';
}

Node counterBlockNode({
  String? counterId,
  String label = 'Counter',
  int value = 0,
  int step = 1,
  int? minValue,
  int? maxValue,
  bool showHistory = true,
  List<int> historyDeltas = const [],
}) =>
    Node(
      type: CounterBlockKeys.type,
      attributes: {
        CounterBlockKeys.counterId: counterId ?? nanoid(8),
        CounterBlockKeys.label: label,
        CounterBlockKeys.value: value,
        CounterBlockKeys.step: step,
        if (minValue != null) CounterBlockKeys.minValue: minValue,
        if (maxValue != null) CounterBlockKeys.maxValue: maxValue,
        CounterBlockKeys.showHistory: showHistory,
        if (historyDeltas.isNotEmpty)
          CounterBlockKeys.historyDeltas: historyDeltas,
      },
    );

final SelectionMenuItem counterBlockSlashMenuItem = SelectionMenuItem.node(
  getName: () => 'Counter',
  iconBuilder: (_, onSelected, style) => Icon(
    Icons.exposure_plus_1_rounded,
    size: 18,
    color: onSelected
        ? style.selectionMenuItemSelectedIconColor
        : style.selectionMenuItemIconColor,
  ),
  keywords: const ['counter', 'tally', 'count', 'tracker', 'metric', 'number'],
  nodeBuilder: (_, __) => counterBlockNode(),
  replace: (_, node) => node.delta?.isEmpty ?? false,
);

class CounterBlockComponentBuilder extends BlockComponentBuilder {
  CounterBlockComponentBuilder({super.configuration});

  @override
  BlockComponentWidget build(BlockComponentContext blockComponentContext) {
    final node = blockComponentContext.node;
    return CounterBlockWidget(
      key: ValueKey(node.id),
      node: node,
      configuration: configuration,
      showActions: showActions(node),
      actionBuilder: (context, state) =>
          actionBuilder(blockComponentContext, state),
    );
  }
}

class CounterBlockWidget extends BlockComponentStatefulWidget {
  const CounterBlockWidget({
    super.key,
    required super.node,
    super.configuration = const BlockComponentConfiguration(),
    super.showActions,
    super.actionBuilder,
  });

  @override
  State<CounterBlockWidget> createState() => _CounterBlockWidgetState();
}

class _CounterBlockWidgetState extends State<CounterBlockWidget> {
  late EditorState _editorState;
  bool _editingLabel = false;
  bool _editingValue = false;
  late TextEditingController _labelCtrl;
  late TextEditingController _valueCtrl;
  final FocusNode _labelFocus = FocusNode();
  final FocusNode _valueFocus = FocusNode();

  String get _counterId {
    final id = widget.node.attributes[CounterBlockKeys.counterId]?.toString();
    return (id != null && id.isNotEmpty) ? id : widget.node.id;
  }

  String get _label =>
      widget.node.attributes[CounterBlockKeys.label]?.toString() ?? 'Counter';
  int get _value =>
      (widget.node.attributes[CounterBlockKeys.value] as num?)?.toInt() ?? 0;
  int get _step =>
      ((widget.node.attributes[CounterBlockKeys.step] as num?)?.toInt() ?? 1)
          .clamp(1, 1000000);
  int? get _minValue =>
      (widget.node.attributes[CounterBlockKeys.minValue] as num?)?.toInt();
  int? get _maxValue =>
      (widget.node.attributes[CounterBlockKeys.maxValue] as num?)?.toInt();
  bool get _showHistory =>
      widget.node.attributes[CounterBlockKeys.showHistory] as bool? ?? true;

  List<int> get _historyValues {
    final raw = widget.node.attributes[CounterBlockKeys.historyDeltas];
    if (raw is List) {
      return raw.whereType<num>().map((e) => e.toInt()).toList();
    }
    return const [];
  }

  @override
  void initState() {
    super.initState();
    _labelCtrl = TextEditingController(text: _label);
    _valueCtrl = TextEditingController(text: '$_value');
    _labelFocus.addListener(() {
      if (!_labelFocus.hasFocus && _editingLabel) {
        _commitLabel();
      }
    });
    _valueFocus.addListener(() {
      if (!_valueFocus.hasFocus && _editingValue) {
        _commitDirectValue();
      }
    });
    ProductivityStore.instance.countersNotifier.addListener(_onStoreChanged);
    unawaited(_syncFromStoreOrRegister());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    try {
      _editorState = context.read<EditorState>();
    } catch (_) {
      _editorState = EditorState.blank();
    }
  }

  @override
  void didUpdateWidget(covariant CounterBlockWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_editingLabel && _labelCtrl.text != _label) {
      _labelCtrl.text = _label;
    }
    if (!_editingValue && _valueCtrl.text != '$_value') {
      _valueCtrl.text = '$_value';
    }
  }

  @override
  void dispose() {
    ProductivityStore.instance.countersNotifier.removeListener(_onStoreChanged);
    _labelCtrl.dispose();
    _valueCtrl.dispose();
    _labelFocus.dispose();
    _valueFocus.dispose();
    super.dispose();
  }

  Future<void> _syncFromStoreOrRegister() async {
    final items = await ProductivityStore.instance.loadCounters();
    final match = items.where((c) => c.id == _counterId).firstOrNull;
    if (match != null) {
      if (mounted &&
          (match.value != _value ||
              match.label != _label ||
              match.step != _step)) {
        await _persistNodeOnly(
          label: match.label,
          value: match.value,
          step: match.step,
          minValue: match.minValue,
          maxValue: match.maxValue,
        );
      }
    } else {
      await ProductivityStore.instance.upsertCounter(
        NotelyCounterItem(
          id: _counterId,
          label: _label,
          value: _value,
          step: _step,
          minValue: _minValue,
          maxValue: _maxValue,
        ),
      );
    }
  }

  void _onStoreChanged() {
    if (!mounted) return;
    final match = ProductivityStore.instance.countersNotifier.value
        .where((c) => c.id == _counterId)
        .firstOrNull;
    if (match == null) return;
    if (match.value != _value || match.label != _label || match.step != _step) {
      unawaited(
        _persistNodeOnly(
          label: match.label,
          value: match.value,
          step: match.step,
          minValue: match.minValue,
          maxValue: match.maxValue,
        ),
      );
    }
  }

  int _clamp(int raw) {
    var v = raw;
    if (_minValue != null && v < _minValue!) v = _minValue!;
    if (_maxValue != null && v > _maxValue!) v = _maxValue!;
    return v;
  }

  Future<void> _persistNodeOnly({
    required String label,
    required int value,
    required int step,
    int? minValue,
    int? maxValue,
    bool clearMin = false,
    bool clearMax = false,
    bool? showHistory,
    List<int>? historyValues,
  }) async {
    final txn = _editorState.transaction
      ..updateNode(widget.node, {
        CounterBlockKeys.counterId: _counterId,
        CounterBlockKeys.label: label,
        CounterBlockKeys.value: value,
        CounterBlockKeys.step: step,
        if (clearMin)
          CounterBlockKeys.minValue: null
        else if (minValue != null)
          CounterBlockKeys.minValue: minValue,
        if (clearMax)
          CounterBlockKeys.maxValue: null
        else if (maxValue != null)
          CounterBlockKeys.maxValue: maxValue,
        if (showHistory != null) CounterBlockKeys.showHistory: showHistory,
        if (historyValues != null)
          CounterBlockKeys.historyDeltas: historyValues,
      });
    await _editorState.apply(txn);
    if (mounted) setState(() {});
  }

  Future<void> _updateAll({
    String? label,
    int? value,
    int? step,
    int? minValue,
    bool clearMin = false,
    int? maxValue,
    bool clearMax = false,
    bool? showHistory,
    bool appendHistory = false,
  }) async {
    final nextLabel = label ?? _label;
    final nextStep = (step ?? _step).clamp(1, 1000000);
    final nextMin = clearMin ? null : (minValue ?? _minValue);
    final nextMax = clearMax ? null : (maxValue ?? _maxValue);

    var nextVal = value ?? _value;
    if (nextMin != null && nextVal < nextMin) nextVal = nextMin;
    if (nextMax != null && nextVal > nextMax) nextVal = nextMax;

    final nextHistory = appendHistory
        ? [..._historyValues, nextVal].takeLast(24)
        : _historyValues;

    await _persistNodeOnly(
      label: nextLabel,
      value: nextVal,
      step: nextStep,
      minValue: nextMin,
      maxValue: nextMax,
      clearMin: clearMin,
      clearMax: clearMax,
      showHistory: showHistory,
      historyValues: nextHistory,
    );

    final existing = ProductivityStore.instance.countersNotifier.value
        .where((c) => c.id == _counterId)
        .firstOrNull;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final storeHistory = existing?.historyMs ?? const <int>[];
    await ProductivityStore.instance.upsertCounter(
      NotelyCounterItem(
        id: _counterId,
        label: nextLabel,
        value: nextVal,
        step: nextStep,
        minValue: nextMin,
        maxValue: nextMax,
        historyMs: appendHistory
            ? [...storeHistory.take(199), nowMs]
            : storeHistory,
      ),
    );
  }

  Future<void> _commitLabel() async {
    final next = _labelCtrl.text.trim();
    setState(() => _editingLabel = false);
    if (next.isNotEmpty && next != _label) {
      await _updateAll(label: next);
    } else {
      _labelCtrl.text = _label;
    }
  }

  Future<void> _commitDirectValue() async {
    final parsed = int.tryParse(_valueCtrl.text.trim());
    setState(() => _editingValue = false);
    if (parsed != null) {
      await _updateAll(value: _clamp(parsed), appendHistory: true);
    } else {
      _valueCtrl.text = '$_value';
    }
  }

  Future<void> _openSettingsDialog() async {
    final stepCtrl = TextEditingController(text: '$_step');
    final minCtrl =
        TextEditingController(text: _minValue == null ? '' : '$_minValue');
    final maxCtrl =
        TextEditingController(text: _maxValue == null ? '' : '$_maxValue');
    var showHist = _showHistory;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Counter Settings'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: stepCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Step (+/-)',
                  hintText: '1',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: minCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Min (optional)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: maxCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Max (optional)',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: showHist,
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Show history sparkline',
                  style: TextStyle(fontSize: 13),
                ),
                onChanged: (v) => setDlgState(() => showHist = v ?? true),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      final parsedStep = int.tryParse(stepCtrl.text.trim()) ?? _step;
      final parsedMin = int.tryParse(minCtrl.text.trim());
      final parsedMax = int.tryParse(maxCtrl.text.trim());
      await _updateAll(
        step: parsedStep.clamp(1, 1000000),
        minValue: parsedMin,
        clearMin: minCtrl.text.trim().isEmpty,
        maxValue: parsedMax,
        clearMax: maxCtrl.text.trim().isEmpty,
        showHistory: showHist,
      );
    }
    stepCtrl.dispose();
    minCtrl.dispose();
    maxCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final atMin = _minValue != null && _value <= _minValue!;
    final atMax = _maxValue != null && _value >= _maxValue!;
    final storeEntry = ProductivityStore.instance.countersNotifier.value
        .where((c) => c.id == _counterId)
        .firstOrNull;
    final historyCount = storeEntry?.historyMs.length ?? _historyValues.length;

    Widget child = Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: _editingLabel
                    ? Focus(
                        onKeyEvent: (_, ev) {
                          if (ev is KeyDownEvent &&
                              ev.logicalKey == LogicalKeyboardKey.escape) {
                            _labelCtrl.text = _label;
                            setState(() => _editingLabel = false);
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: TextField(
                          controller: _labelCtrl,
                          focusNode: _labelFocus,
                          autofocus: true,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _commitLabel(),
                        ),
                      )
                    : InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () {
                          _labelCtrl.text = _label;
                          setState(() => _editingLabel = true);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            _label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
              ),
              IconButton(
                tooltip: 'Reset to 0',
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                onPressed: () =>
                    _updateAll(value: _clamp(0), appendHistory: true),
              ),
              IconButton(
                tooltip: 'Counter settings',
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                icon: const Icon(Icons.tune_rounded, size: 18),
                onPressed: _openSettingsDialog,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 44,
                height: 44,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: atMin
                      ? null
                      : () => _updateAll(
                            value: _clamp(_value - _step),
                            appendHistory: true,
                          ),
                  child: const Tooltip(
                    message: 'Decrease',
                    child: Icon(Icons.remove_rounded, size: 20),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _editingValue
                    ? Focus(
                        onKeyEvent: (_, ev) {
                          if (ev is KeyDownEvent &&
                              ev.logicalKey == LogicalKeyboardKey.escape) {
                            _valueCtrl.text = '$_value';
                            setState(() => _editingValue = false);
                            return KeyEventResult.handled;
                          }
                          return KeyEventResult.ignored;
                        },
                        child: TextField(
                          controller: _valueCtrl,
                          focusNode: _valueFocus,
                          autofocus: true,
                          textAlign: TextAlign.center,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                          ),
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _commitDirectValue(),
                        ),
                      )
                    : InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          _valueCtrl.text = '$_value';
                          setState(() => _editingValue = true);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            children: [
                              Text(
                                '$_value',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              if (_step != 1 ||
                                  _minValue != null ||
                                  _maxValue != null)
                                Text(
                                  [
                                    if (_step != 1) 'step $_step',
                                    if (_minValue != null) 'min $_minValue',
                                    if (_maxValue != null) 'max $_maxValue',
                                  ].join(' · '),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: theme.hintColor,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 14),
              SizedBox(
                width: 44,
                height: 44,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: atMax
                      ? null
                      : () => _updateAll(
                            value: _clamp(_value + _step),
                            appendHistory: true,
                          ),
                  child: const Tooltip(
                    message: 'Increase',
                    child: Icon(Icons.add_rounded, size: 20),
                  ),
                ),
              ),
            ],
          ),
          if (_showHistory && _historyValues.length >= 2) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  'History ($historyCount)',
                  style: TextStyle(fontSize: 11, color: theme.hintColor),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 22,
                    child: CustomPaint(
                      painter: _CounterSparklinePainter(
                        values: _historyValues,
                        lineColor: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );

    if (widget.showActions && widget.actionBuilder != null) {
      child = BlockComponentActionWrapper(
        node: widget.node,
        actionBuilder: widget.actionBuilder!,
        child: child,
      );
    }
    return child;
  }
}

class _CounterSparklinePainter extends CustomPainter {
  const _CounterSparklinePainter({
    required this.values,
    required this.lineColor,
  });

  final List<int> values;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2 || size.width <= 0 || size.height <= 0) return;
    final minV = values.reduce(math.min).toDouble();
    final maxV = values.reduce(math.max).toDouble();
    final span = math.max(1.0, maxV - minV);
    final path = ui.Path();
    for (int i = 0; i < values.length; i++) {
      final x = (i / (values.length - 1)) * size.width;
      final norm = (values[i] - minV) / span;
      final y = size.height - norm * (size.height - 4) - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CounterSparklinePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.lineColor != lineColor;
}

extension _TakeLastList<T> on List<T> {
  List<T> takeLast(int maxLen) =>
      length <= maxLen ? this : sublist(length - maxLen);
}
