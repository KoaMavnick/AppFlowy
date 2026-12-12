import 'package:appflowy_editor/appflowy_editor.dart';
import 'package:flutter/material.dart';

/// One writable element type (a screenplay line type or a novel element).
class WritingElement {
  const WritingElement({
    required this.type,
    required this.label,
    required this.group,
    required this.icon,
    required this.placeholder,
  });

  final String type;
  final String label;

  /// 'Screenplay' | 'Novel'
  final String group;
  final IconData icon;
  final String placeholder;
}

/// Professional writing formats for Notely: Screenplay (Final-Draft style) and
/// Fiction / Novel manuscript. Every element is a normal editable text block
/// (so bold / italic / comments / links all still work) with its own layout.
class NotelyWritingFormats {
  const NotelyWritingFormats._();

  // ---- Screenplay -------------------------------------------------------
  static const String scriptTitle = 'script_title';
  static const String scriptScene = 'script_scene';
  static const String scriptAction = 'script_action';
  static const String scriptCharacter = 'script_character';
  static const String scriptParenthetical = 'script_parenthetical';
  static const String scriptDialogue = 'script_dialogue';
  static const String scriptTransition = 'script_transition';

  // ---- Fiction / Novel --------------------------------------------------
  static const String novelTitle = 'novel_title';
  static const String novelChapter = 'novel_chapter';
  static const String novelBody = 'novel_body';
  static const String novelBreak = 'novel_break';

  static const List<WritingElement> screenplayElements = [
    WritingElement(
      type: scriptScene,
      label: 'Scene Heading',
      group: 'Screenplay',
      icon: Icons.movie_creation_outlined,
      placeholder: 'INT. LOCATION - DAY',
    ),
    WritingElement(
      type: scriptAction,
      label: 'Action',
      group: 'Screenplay',
      icon: Icons.directions_run_rounded,
      placeholder: 'Describe what we see and hear...',
    ),
    WritingElement(
      type: scriptCharacter,
      label: 'Character',
      group: 'Screenplay',
      icon: Icons.person_outline_rounded,
      placeholder: 'CHARACTER NAME',
    ),
    WritingElement(
      type: scriptParenthetical,
      label: 'Parenthetical',
      group: 'Screenplay',
      icon: Icons.short_text_rounded,
      placeholder: '(how they say it)',
    ),
    WritingElement(
      type: scriptDialogue,
      label: 'Dialogue',
      group: 'Screenplay',
      icon: Icons.chat_bubble_outline_rounded,
      placeholder: 'What the character says...',
    ),
    WritingElement(
      type: scriptTransition,
      label: 'Transition',
      group: 'Screenplay',
      icon: Icons.east_rounded,
      placeholder: 'CUT TO:',
    ),
    WritingElement(
      type: scriptTitle,
      label: 'Title Page Line',
      group: 'Screenplay',
      icon: Icons.title_rounded,
      placeholder: 'TITLE OF YOUR SCREENPLAY',
    ),
  ];

  static const List<WritingElement> novelElements = [
    WritingElement(
      type: novelTitle,
      label: 'Book Title',
      group: 'Novel',
      icon: Icons.menu_book_rounded,
      placeholder: 'Title of your novel',
    ),
    WritingElement(
      type: novelChapter,
      label: 'Chapter Heading',
      group: 'Novel',
      icon: Icons.bookmark_border_rounded,
      placeholder: 'Chapter One',
    ),
    WritingElement(
      type: novelBody,
      label: 'Manuscript Paragraph',
      group: 'Novel',
      icon: Icons.notes_rounded,
      placeholder: 'Start writing your story...',
    ),
    WritingElement(
      type: novelBreak,
      label: 'Scene Break',
      group: 'Novel',
      icon: Icons.more_horiz_rounded,
      placeholder: '* * *',
    ),
  ];

  static List<WritingElement> get allElements => [
        ...screenplayElements,
        ...novelElements,
      ];

  static WritingElement? elementFor(String type) {
    for (final e in allElements) {
      if (e.type == type) return e;
    }
    return null;
  }

  static bool isWritingType(String type) => elementFor(type) != null;

  static Set<String> get allTypes => {for (final e in allElements) e.type};

  /// The order used by Tab / Shift+Tab to cycle the current screenplay line.
  static const List<String> _screenplayCycle = [
    scriptScene,
    scriptAction,
    scriptCharacter,
    scriptParenthetical,
    scriptDialogue,
    scriptTransition,
  ];

  /// What an empty "Enter" at the end of a line should turn into next.
  /// `null` means "keep the editor's default behaviour (same type)".
  static String? nextTypeAfterEnter(String type) {
    switch (type) {
      case scriptScene:
        return scriptAction;
      case scriptCharacter:
        return scriptDialogue;
      case scriptParenthetical:
        return scriptDialogue;
      case scriptDialogue:
        return scriptAction;
      case scriptTransition:
        return scriptScene;
      case scriptTitle:
        return scriptTitle;
      case novelTitle:
        return novelChapter;
      case novelChapter:
        return novelBody;
      case novelBreak:
        return novelBody;
      default:
        return null;
    }
  }

  // ---------------------------------------------------------------------
  // Block builders (layout + typography)
  // ---------------------------------------------------------------------

  static const List<String> _mono = [
    'Courier Prime',
    'Courier New',
    'Liberation Mono',
    'DejaVu Sans Mono',
    'monospace',
  ];
  static const List<String> _serif = [
    'Georgia',
    'Times New Roman',
    'Liberation Serif',
    'DejaVu Serif',
    'serif',
  ];

  static TextStyle _scriptStyle(TextStyle base, {FontWeight? weight}) {
    return base.copyWith(
      fontFamily: 'Courier New',
      fontFamilyFallback: _mono,
      fontSize: 15,
      height: 1.55,
      fontWeight: weight ?? FontWeight.w400,
    );
  }

  static TextStyle _novelStyle(
    TextStyle base, {
    double size = 17.5,
    FontWeight? weight,
  }) {
    return base.copyWith(
      fontFamily: 'Georgia',
      fontFamilyFallback: _serif,
      fontSize: size,
      height: 1.8,
      fontWeight: weight ?? FontWeight.w400,
    );
  }

  /// Builds the block component builders for every writing element, reusing
  /// the paragraph block (so typing/formatting behave like a normal note).
  static Map<String, BlockComponentBuilder> buildBlockBuilders(
    BlockComponentConfiguration base,
  ) {
    BlockComponentConfiguration cfg(
      String type, {
      required EdgeInsets padding,
      required TextStyle Function(TextStyle) style,
      TextAlign align = TextAlign.start,
    }) {
      final placeholder = elementFor(type)?.placeholder ?? '';
      return base.copyWith(
        padding: (_) => padding,
        textStyle: (node, {textSpan}) =>
            style(base.textStyle(node, textSpan: textSpan)),
        textAlign: (_) => align,
        placeholderText: (_) => placeholder,
        placeholderTextStyle: (node, {textSpan}) => style(
          base.placeholderTextStyle(node, textSpan: textSpan),
        ),
      );
    }

    ParagraphBlockComponentBuilder paragraph(BlockComponentConfiguration c) =>
        ParagraphBlockComponentBuilder(
          configuration: c,
          showPlaceholder: (editorState, node) {
            final sel = editorState.selection;
            return sel != null &&
                sel.isSingle &&
                sel.start.path.equals(node.path) &&
                (node.delta?.isEmpty ?? true);
          },
        );

    return {
      scriptTitle: paragraph(
        cfg(
          scriptTitle,
          padding: const EdgeInsets.fromLTRB(60, 30, 60, 4),
          style: (b) => _scriptStyle(b, weight: FontWeight.w700)
              .copyWith(fontSize: 20),
          align: TextAlign.center,
        ),
      ),
      scriptScene: paragraph(
        cfg(
          scriptScene,
          padding: const EdgeInsets.fromLTRB(8, 22, 8, 4),
          style: (b) => _scriptStyle(b, weight: FontWeight.w700),
        ),
      ),
      scriptAction: paragraph(
        cfg(
          scriptAction,
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          style: _scriptStyle,
        ),
      ),
      scriptCharacter: paragraph(
        cfg(
          scriptCharacter,
          padding: const EdgeInsets.fromLTRB(230, 14, 8, 0),
          style: _scriptStyle,
        ),
      ),
      scriptParenthetical: paragraph(
        cfg(
          scriptParenthetical,
          padding: const EdgeInsets.fromLTRB(180, 0, 120, 0),
          style: _scriptStyle,
        ),
      ),
      scriptDialogue: paragraph(
        cfg(
          scriptDialogue,
          padding: const EdgeInsets.fromLTRB(120, 0, 90, 6),
          style: _scriptStyle,
        ),
      ),
      scriptTransition: paragraph(
        cfg(
          scriptTransition,
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
          style: _scriptStyle,
          align: TextAlign.end,
        ),
      ),
      novelTitle: paragraph(
        cfg(
          novelTitle,
          padding: const EdgeInsets.fromLTRB(40, 40, 40, 12),
          style: (b) => _novelStyle(b, size: 34, weight: FontWeight.w700),
          align: TextAlign.center,
        ),
      ),
      novelChapter: paragraph(
        cfg(
          novelChapter,
          padding: const EdgeInsets.fromLTRB(40, 36, 40, 18),
          style: (b) => _novelStyle(b, size: 25, weight: FontWeight.w700),
          align: TextAlign.center,
        ),
      ),
      novelBody: paragraph(
        cfg(
          novelBody,
          padding: const EdgeInsets.fromLTRB(28, 2, 28, 9),
          style: _novelStyle,
          align: TextAlign.justify,
        ),
      ),
      novelBreak: paragraph(
        cfg(
          novelBreak,
          padding: const EdgeInsets.fromLTRB(40, 12, 40, 12),
          style: (b) => _novelStyle(b, size: 20),
          align: TextAlign.center,
        ),
      ),
    };
  }

  // ---------------------------------------------------------------------
  // Editing helpers
  // ---------------------------------------------------------------------

  static Node newNode(String type, {String text = ''}) {
    return Node(
      type: type,
      attributes: {
        blockComponentDelta: (Delta()..insert(text)).toJson(),
      },
    );
  }

  /// Turns the block(s) at the cursor into [type], keeping the text.
  static Future<void> convertSelectionTo(
    EditorState editorState,
    String type,
  ) async {
    final selection = editorState.selection;
    if (selection == null) return;
    await editorState.formatNode(
      selection,
      (node) => node.copyWith(
        type: type,
        attributes: {...node.attributes},
      ),
    );
  }

  /// Inserts [nodes] after the block at the cursor (or at the end).
  static Future<void> insertNodes(
    EditorState editorState,
    List<Node> nodes,
  ) async {
    if (nodes.isEmpty) return;
    final selection = editorState.selection;
    final rootCount = editorState.document.root.children.length;
    final index = selection != null && selection.end.path.isNotEmpty
        ? (selection.end.path.first + 1).clamp(0, rootCount)
        : rootCount;
    final txn = editorState.transaction;
    for (var i = 0; i < nodes.length; i++) {
      txn.insertNode([index + i], nodes[i]);
    }
    txn.afterSelection = Selection.collapsed(
      Position(path: [index + nodes.length - 1]),
    );
    await editorState.apply(txn);
  }

  static List<Node> screenplayTemplate() => [
        newNode(scriptTitle, text: 'TITLE OF YOUR SCREENPLAY'),
        newNode(scriptTitle, text: 'Written by Your Name'),
        newNode(scriptTransition, text: 'FADE IN:'),
        newNode(scriptScene, text: 'INT. COFFEE SHOP - DAY'),
        newNode(
          scriptAction,
          text:
              'Rain streaks the windows. MAYA (30s, restless) stares at a cold cup of coffee.',
        ),
        newNode(scriptCharacter, text: 'MAYA'),
        newNode(scriptParenthetical, text: '(quietly)'),
        newNode(scriptDialogue, text: 'He said he would be here by now.'),
        newNode(scriptTransition, text: 'CUT TO:'),
        newNode(scriptScene, text: 'EXT. CITY STREET - CONTINUOUS'),
        newNode(scriptAction),
      ];

  static List<Node> novelTemplate() => [
        newNode(novelTitle, text: 'Title of Your Novel'),
        newNode(novelChapter, text: 'Chapter One'),
        newNode(
          novelBody,
          text:
              'The morning the letter arrived, nobody in the house believed in omens. By evening, they all did.',
        ),
        newNode(
          novelBody,
          text:
              'She read it twice at the window, then folded it into the pocket of her coat and said nothing at all.',
        ),
        newNode(novelBreak, text: '* * *'),
        newNode(novelChapter, text: 'Chapter Two'),
        newNode(novelBody),
      ];

  // ---------------------------------------------------------------------
  // Keyboard behaviour (Enter flow + Tab cycling) — screenplay style
  // ---------------------------------------------------------------------

  static final CommandShortcutEvent enterFlowCommand = CommandShortcutEvent(
    key: 'notely writing enter flow',
    getDescription: () => 'Notely: move to the next screenplay/novel element',
    command: 'enter',
    handler: (editorState) {
      final selection = editorState.selection;
      if (selection == null || !selection.isCollapsed) {
        return KeyEventResult.ignored;
      }
      final node = editorState.getNodeAtPath(selection.start.path);
      final delta = node?.delta;
      if (node == null || delta == null) return KeyEventResult.ignored;
      final next = nextTypeAfterEnter(node.type);
      if (next == null || selection.start.offset != delta.length) {
        return KeyEventResult.ignored;
      }
      // Title lines: keep default same-type behaviour.
      if (next == node.type) return KeyEventResult.ignored;
      final txn = editorState.transaction
        ..insertNode(node.path.next, newNode(next))
        ..afterSelection = Selection.collapsed(
          Position(path: node.path.next),
        );
      editorState.apply(txn);
      return KeyEventResult.handled;
    },
  );

  static KeyEventResult _cycle(EditorState editorState, int step) {
    final selection = editorState.selection;
    if (selection == null || !selection.isCollapsed) {
      return KeyEventResult.ignored;
    }
    final node = editorState.getNodeAtPath(selection.start.path);
    if (node == null) return KeyEventResult.ignored;
    final idx = _screenplayCycle.indexOf(node.type);
    if (idx < 0) return KeyEventResult.ignored;
    final next = _screenplayCycle[
        (idx + step + _screenplayCycle.length) % _screenplayCycle.length];
    convertSelectionTo(editorState, next);
    return KeyEventResult.handled;
  }

  static final CommandShortcutEvent tabCycleCommand = CommandShortcutEvent(
    key: 'notely writing tab cycle',
    getDescription: () => 'Notely: cycle the screenplay element type',
    command: 'tab',
    handler: (editorState) => _cycle(editorState, 1),
  );

  static final CommandShortcutEvent shiftTabCycleCommand = CommandShortcutEvent(
    key: 'notely writing shift tab cycle',
    getDescription: () => 'Notely: cycle the screenplay element type backwards',
    command: 'shift+tab',
    handler: (editorState) => _cycle(editorState, -1),
  );

  static List<CommandShortcutEvent> get commandShortcuts => [
        enterFlowCommand,
        tabCycleCommand,
        shiftTabCycleCommand,
      ];

  // ---------------------------------------------------------------------
  // Slash-menu items ("/scene", "/dialogue", "/chapter" ...)
  // ---------------------------------------------------------------------

  static List<SelectionMenuItem> get slashMenuItems => [
        for (final e in allElements)
          SelectionMenuItem.node(
            getName: () => '${e.group}: ${e.label}',
            iconBuilder: (editorState, onSelected, style) => Icon(
              e.icon,
              size: 18,
              color: onSelected
                  ? style.selectionMenuItemSelectedIconColor
                  : style.selectionMenuItemIconColor,
            ),
            keywords: [
              e.group.toLowerCase(),
              e.label.toLowerCase(),
              if (e.group == 'Screenplay') 'script',
              if (e.group == 'Screenplay') 'film',
              if (e.group == 'Novel') 'fiction',
              if (e.group == 'Novel') 'manuscript',
            ],
            nodeBuilder: (editorState, _) => newNode(e.type),
            replace: (_, node) => node.delta?.isEmpty ?? false,
          ),
      ];
}
