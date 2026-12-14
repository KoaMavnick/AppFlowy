import 'package:appflowy/plugins/document/application/page_appearance_service.dart';
import 'package:flowy_infra_ui/style_widget/button.dart';
import 'package:flowy_infra_ui/style_widget/text.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Notion-style per-page typography and layout controls (Font style, Small text,
/// Full width) rendered inside the page `...` menu.
class PageAppearanceActions extends StatelessWidget {
  const PageAppearanceActions({
    super.key,
    required this.viewId,
  });

  final String viewId;

  @override
  Widget build(BuildContext context) {
    final notifier = PageAppearanceService.instance.notifierFor(viewId);
    return ValueListenableBuilder<PageAppearanceSettings>(
      valueListenable: notifier,
      builder: (context, settings, _) {
        final theme = Theme.of(context);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
              child: Row(
                children: PageFontStyle.values.map((style) {
                  final isSelected = settings.fontStyle == style;
                  final previewFamily = switch (style) {
                    PageFontStyle.standard => null,
                    PageFontStyle.serif => 'serif',
                    PageFontStyle.mono => 'monospace',
                  };
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => PageAppearanceService.instance
                            .setFontStyle(viewId, style),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? theme.colorScheme.primary
                                    .withValues(alpha: 0.14)
                                : theme.hoverColor.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: isSelected
                                  ? theme.colorScheme.primary
                                  : theme.dividerColor.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Ag',
                                style: TextStyle(
                                  fontFamily: previewFamily,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: isSelected
                                      ? theme.colorScheme.primary
                                      : theme.textTheme.bodyMedium?.color,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                style.label,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: isSelected
                                      ? theme.colorScheme.primary
                                      : theme.hintColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            _PageSwitchAction(
              icon: Icons.text_fields,
              label: 'Small text',
              value: settings.smallText,
              onChanged: (v) =>
                  PageAppearanceService.instance.setSmallText(viewId, v),
            ),
            _PageSwitchAction(
              icon: Icons.width_full_outlined,
              label: 'Full width',
              value: settings.fullWidth,
              onChanged: (v) =>
                  PageAppearanceService.instance.setFullWidth(viewId, v),
            ),
          ],
        );
      },
    );
  }
}

class _PageSwitchAction extends StatelessWidget {
  const _PageSwitchAction({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(vertical: 2.0),
      child: FlowyIconTextButton(
        margin: const EdgeInsets.symmetric(horizontal: 6),
        onTap: () => onChanged(!value),
        leftIconBuilder: (_) => Icon(
          icon,
          size: 16,
          color: Theme.of(context).iconTheme.color,
        ),
        iconPadding: 10.0,
        textBuilder: (_) => FlowyText(
          label,
          figmaLineHeight: 18.0,
        ),
        rightIconBuilder: (_) => Container(
          width: 30,
          height: 20,
          margin: const EdgeInsets.only(right: 6),
          child: FittedBox(
            fit: BoxFit.fill,
            child: CupertinoSwitch(
              value: value,
              activeTrackColor: Theme.of(context).colorScheme.primary,
              onChanged: onChanged,
            ),
          ),
        ),
      ),
    );
  }
}
