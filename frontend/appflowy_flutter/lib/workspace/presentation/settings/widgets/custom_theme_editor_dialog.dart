import 'package:appflowy/workspace/application/settings/appearance/appearance_cubit.dart';
import 'package:appflowy/workspace/application/settings/appearance/custom_theme_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

Future<CustomThemeDefinition?> showCustomThemeEditorDialog(
  BuildContext context, {
  CustomThemeDefinition? initial,
}) {
  return showDialog<CustomThemeDefinition>(
    context: context,
    builder: (_) => _CustomThemeEditorDialog(
      initial: initial ?? CustomThemeService.curatedPresets.first,
      appearanceCubit: context.read<AppearanceSettingsCubit>(),
    ),
  );
}

class _CustomThemeEditorDialog extends StatefulWidget {
  const _CustomThemeEditorDialog({
    required this.initial,
    required this.appearanceCubit,
  });

  final CustomThemeDefinition initial;
  final AppearanceSettingsCubit appearanceCubit;

  @override
  State<_CustomThemeEditorDialog> createState() =>
      _CustomThemeEditorDialogState();
}

class _CustomThemeEditorDialogState extends State<_CustomThemeEditorDialog> {
  late final TextEditingController _nameCtrl = TextEditingController(
    text: widget.initial.name == CustomThemeService.curatedPresets.first.name
        ? 'My Custom Theme'
        : widget.initial.name,
  );
  late ThemePaletteTokens _light = widget.initial.light;
  late ThemePaletteTokens _dark = widget.initial.dark;
  bool _editingDark = true;
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  ThemePaletteTokens get _active => _editingDark ? _dark : _light;

  void _updateActive(ThemePaletteTokens next) {
    setState(() {
      if (_editingDark) {
        _dark = next;
      } else {
        _light = next;
      }
    });
  }

  Future<void> _pickColor({
    required String label,
    required Color current,
    required ValueChanged<Color> onPicked,
  }) async {
    final hexCtrl = TextEditingController(
      text: ThemePaletteTokens.colorToInt(current)
          .toRadixString(16)
          .padLeft(8, '0')
          .substring(2)
          .toUpperCase(),
    );
    final swatches = <Color>[
      const Color(0xFF191919),
      const Color(0xFF202020),
      const Color(0xFF252525),
      const Color(0xFF2F2F2F),
      const Color(0xFF0E0E0E),
      const Color(0xFF2E3440),
      const Color(0xFFFFFFFF),
      const Color(0xFFF7F7F5),
      const Color(0xFFF1F1EF),
      const Color(0xFFE9E9E7),
      const Color(0xFFFCFBF8),
      const Color(0xFFEBEBEB),
      const Color(0xFF9B9A97),
      const Color(0xFF37352F),
      const Color(0xFF2383E2),
      const Color(0xFF16A34A),
      const Color(0xFFD97706),
      const Color(0xFF9333EA),
      const Color(0xFFE11D48),
      const Color(0xFF88C0D0),
    ];

    final chosen = await showDialog<Color>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Pick $label Color'),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in swatches)
                    InkWell(
                      onTap: () => Navigator.of(dialogContext).pop(c),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: c,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: ThemePaletteTokens.colorToInt(c) ==
                                    ThemePaletteTokens.colorToInt(current)
                                ? Theme.of(context).colorScheme.primary
                                : Colors.grey.withValues(alpha: 0.4),
                            width: ThemePaletteTokens.colorToInt(c) ==
                                    ThemePaletteTokens.colorToInt(current)
                                ? 2
                                : 1,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: hexCtrl,
                decoration: const InputDecoration(
                  prefixText: '#',
                  labelText: 'Hex color (6 digits)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final cleaned = hexCtrl.text.trim().replaceAll('#', '');
              final parsed = int.tryParse(cleaned, radix: 16);
              if (parsed != null && cleaned.length == 6) {
                Navigator.of(dialogContext).pop(Color(0xFF000000 | parsed));
              } else {
                Navigator.of(dialogContext).pop(current);
              }
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    hexCtrl.dispose();
    if (chosen != null) onPicked(chosen);
  }

  Future<void> _saveAndApply() async {
    final name = _nameCtrl.text.trim().isEmpty
        ? 'Custom Theme'
        : _nameCtrl.text.trim();
    setState(() => _saving = true);
    try {
      final def = CustomThemeDefinition(name: name, light: _light, dark: _dark);
      await CustomThemeService.instance.saveCustomTheme(def);
      await widget.appearanceCubit.setTheme(def.name);
      if (mounted) Navigator.of(context).pop(def);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = _active;
    return AlertDialog(
      title: const Text('Custom Theme Studio'),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Theme name',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Light')),
                      ButtonSegment(value: true, label: Text('Dark')),
                    ],
                    selected: {_editingDark},
                    onSelectionChanged: (v) =>
                        setState(() => _editingDark = v.first),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final preset in CustomThemeService.curatedPresets)
                    ActionChip(
                      label: Text('Load ${preset.name}'),
                      onPressed: () {
                        setState(() {
                          _light = preset.light;
                          _dark = preset.dark;
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        _TokenRow(
                          label: 'Canvas / Surface',
                          color: tokens.surface,
                          onTap: () => _pickColor(
                            label: 'Canvas',
                            current: tokens.surface,
                            onPicked: (c) =>
                                _updateActive(tokens.copyWith(surface: c)),
                          ),
                        ),
                        _TokenRow(
                          label: 'Sidebar',
                          color: tokens.sidebarBg,
                          onTap: () => _pickColor(
                            label: 'Sidebar',
                            current: tokens.sidebarBg,
                            onPicked: (c) =>
                                _updateActive(tokens.copyWith(sidebarBg: c)),
                          ),
                        ),
                        _TokenRow(
                          label: 'Cards & Inputs',
                          color: tokens.cardBg,
                          onTap: () => _pickColor(
                            label: 'Cards',
                            current: tokens.cardBg,
                            onPicked: (c) =>
                                _updateActive(tokens.copyWith(cardBg: c)),
                          ),
                        ),
                        _TokenRow(
                          label: 'Borders',
                          color: tokens.border,
                          onTap: () => _pickColor(
                            label: 'Borders',
                            current: tokens.border,
                            onPicked: (c) =>
                                _updateActive(tokens.copyWith(border: c)),
                          ),
                        ),
                        _TokenRow(
                          label: 'Hover Surface',
                          color: tokens.hover,
                          onTap: () => _pickColor(
                            label: 'Hover',
                            current: tokens.hover,
                            onPicked: (c) =>
                                _updateActive(tokens.copyWith(hover: c)),
                          ),
                        ),
                        _TokenRow(
                          label: 'Primary Text',
                          color: tokens.text,
                          onTap: () => _pickColor(
                            label: 'Primary Text',
                            current: tokens.text,
                            onPicked: (c) =>
                                _updateActive(tokens.copyWith(text: c)),
                          ),
                        ),
                        _TokenRow(
                          label: 'Muted Text',
                          color: tokens.mutedText,
                          onTap: () => _pickColor(
                            label: 'Muted Text',
                            current: tokens.mutedText,
                            onPicked: (c) =>
                                _updateActive(tokens.copyWith(mutedText: c)),
                          ),
                        ),
                        _TokenRow(
                          label: 'Accent',
                          color: tokens.accent,
                          onTap: () => _pickColor(
                            label: 'Accent',
                            current: tokens.accent,
                            onPicked: (c) =>
                                _updateActive(tokens.copyWith(accent: c)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(child: _buildLivePreview(tokens)),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _saveAndApply,
          child: Text(_saving ? 'Saving...' : 'Save & Apply Theme'),
        ),
      ],
    );
  }

  Widget _buildLivePreview(ThemePaletteTokens t) {
    return Container(
      height: 260,
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: t.border),
      ),
      child: Row(
        children: [
          Container(
            width: 90,
            decoration: BoxDecoration(
              color: t.sidebarBg,
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(9),
              ),
              border: Border(right: BorderSide(color: t.border)),
            ),
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Notely',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: t.text,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(
                    color: t.hover,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    'Wiki Home',
                    style: TextStyle(fontSize: 10, color: t.text),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Screenplay',
                  style: TextStyle(fontSize: 10, color: t.mutedText),
                ),
                const SizedBox(height: 4),
                Text(
                  'Novel Draft',
                  style: TextStyle(fontSize: 10, color: t.mutedText),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Page Title',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: t.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Clean neutral chrome and subtle hairlines.',
                    style: TextStyle(fontSize: 11, color: t.mutedText),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: t.cardBg,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: t.border),
                    ),
                    child: Text(
                      'Card / Callout block preview',
                      style: TextStyle(fontSize: 11, color: t.text),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: t.accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'Primary Action',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TokenRow extends StatelessWidget {
  const _TokenRow({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.45)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
      ),
    );
  }
}
