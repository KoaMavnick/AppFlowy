import 'package:appflowy/plugins/database/application/row/row_template_service.dart';
import 'package:appflowy/plugins/document/presentation/editor_plugins/plugins.dart';
import 'package:appflowy/plugins/spreadsheet/spreadsheet_model.dart';
import 'package:appflowy/shared/icon_emoji_picker/flowy_icon_emoji_picker.dart';
import 'package:appflowy/workspace/application/templates/workspace_template_bundle.dart';
import 'package:appflowy_backend/protobuf/flowy-database2/protobuf.dart';
import 'package:appflowy_editor/appflowy_editor.dart';

/// Built-in offline-first workspace bundles covering Notion core workflows
/// and Notely's native Screenplay & Novel/Manuscript page types.
class BuiltInTemplateBundles {
  const BuiltInTemplateBundles._();

  static List<TemplateBundle> get all => [
        wiki,
        personalDashboard,
        projectTracker,
        financeTracker,
        financeSpreadsheet,
        crm,
        habitTracker,
        writingHub,
        blank,
      ];

  static TemplateBundle? byId(String id) {
    for (final b in all) {
      if (b.id == id) return b;
    }
    return null;
  }

  static Node _dbEmbedNode({
    required String type,
    required String parentRef,
    required String viewRef,
  }) {
    return Node(
      type: type,
      attributes: {
        DatabaseBlockKeys.parentID: '@ref:$parentRef',
        DatabaseBlockKeys.viewID: '@ref:$viewRef',
      },
    );
  }

  static Map<String, dynamic> _dbEmbed({
    required String type,
    required String parentRef,
    required String viewRef,
  }) =>
      _dbEmbedNode(type: type, parentRef: parentRef, viewRef: viewRef).toJson();

  // ---------------------------------------------------------------------------
  // (a) Wiki
  // ---------------------------------------------------------------------------
  static TemplateBundle get wiki {
    final docGettingStarted = [
      breadcrumbsBlockNode().toJson(),
      headingNode(level: 1, text: 'Getting Started').toJson(),
      calloutNode(
        emoji: EmojiIconData.emoji('👋'),
        delta: Delta()
          ..insert(
            'Welcome to your offline Wiki. Edit pages freely, link concepts with [[ or @, and organize guides in the Docs database.',
          ),
      ).toJson(),
      headingNode(level: 2, text: 'Workspace Conventions').toJson(),
      bulletedListNode(text: 'Use Verified status for canonical reference docs.')
          .toJson(),
      bulletedListNode(
        text: 'Use Synced blocks for recurring navigation or warnings.',
      ).toJson(),
      bulletedListNode(
        text: 'Type /breadcrumb, /button, or /linked database to extend pages.',
      ).toJson(),
    ];

    final docHandbook = [
      breadcrumbsBlockNode().toJson(),
      headingNode(level: 1, text: 'Architecture & Style Guide').toJson(),
      syncedBlockNode(
        syncId: '@ref:sync_wiki_banner',
        children: [
          calloutNode(
            emoji: EmojiIconData.emoji('📌'),
            delta: Delta()
              ..insert(
                'Shared Wiki Navigation — edits here stay synced across the Wiki Home and Handbook.',
              ),
          ),
        ],
      ).toJson(),
      headingNode(level: 2, text: 'Writing Clear Documentation').toJson(),
      paragraphNode(
        text:
            'Keep each topic concise, add a Status & Owner in the Docs table, and link related pages so backlinks build automatically.',
      ).toJson(),
      todoListNode(checked: true, text: 'Add page icon & breadcrumb').toJson(),
      todoListNode(checked: false, text: 'Mark Verified when reviewed')
          .toJson(),
    ];

    final homeNodes = [
      breadcrumbsBlockNode().toJson(),
      calloutNode(
        emoji: EmojiIconData.emoji('📚'),
        delta: Delta()
          ..insert(
            'Personal & Knowledge Wiki — Everything lives locally offline. Browse handbooks below or filter the Docs database.',
          ),
      ).toJson(),
      syncedBlockNode(
        syncId: '@ref:sync_wiki_banner',
        children: [
          calloutNode(
            emoji: EmojiIconData.emoji('📌'),
            delta: Delta()
              ..insert(
                'Shared Wiki Navigation — edits here stay synced across the Wiki Home and Handbook.',
              ),
          ),
        ],
      ).toJson(),
      simpleColumnsNode(
        children: [
          simpleColumnNode(
            ratio: 0.52,
            children: [
              headingNode(level: 2, text: 'Handbook Pages'),
              subPageNode(viewId: '@ref:page_getting_started'),
              subPageNode(viewId: '@ref:page_handbook'),
              outlineBlockNode(),
            ],
          ),
          simpleColumnNode(
            ratio: 0.48,
            children: [
              headingNode(level: 2, text: 'Quick Actions'),
              actionButtonBlockNode(
                label: 'New Wiki Doc',
                icon: '📝',
                steps: const [
                  ActionButtonStep(
                    type: ActionStepType.addDbRow,
                    targetViewId: '@ref:db_docs',
                    title: 'New Wiki Entry',
                    openAfter: true,
                  ),
                ],
              ),
              actionButtonBlockNode(
                label: 'New Handbook Subpage',
                icon: '📄',
                style: 'green',
                steps: const [
                  ActionButtonStep(
                    type: ActionStepType.createSubpage,
                    title: 'Untitled Handbook Page',
                    openAfter: true,
                  ),
                ],
              ),
              paragraphNode(
                text:
                    'Tip: Open the ... menu at top-right to toggle Full width or lock canonical reference pages.',
              ),
            ],
          ),
        ],
      ).toJson(),
      headingNode(level: 2, text: 'Docs Directory').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.gridType,
        parentRef: 'wiki_home',
        viewRef: 'db_docs',
      ),
      headingNode(level: 2, text: 'Docs Gallery View').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.gridType,
        parentRef: 'wiki_home',
        viewRef: 'lv_docs_gallery',
      ),
    ];

    return TemplateBundle(
      id: 'wiki',
      name: 'Wiki',
      icon: '📚',
      category: 'Wiki',
      isBuiltIn: true,
      description:
          'Home dashboard, nested handbook pages, Docs database (Status, Owner, Tags, Verified), synced navigation & linked views.',
      rootRef: 'wiki_home',
      syncedBlocks: [
        TemplateSyncedBlockSpec(
          refId: 'sync_wiki_banner',
          childrenNodes: [
            calloutNode(
              emoji: EmojiIconData.emoji('📌'),
              delta: Delta()
                ..insert(
                  'Shared Wiki Navigation — edits here stay synced across the Wiki Home and Handbook.',
                ),
            ).toJson(),
          ],
        ),
      ],
      pages: [
        TemplatePageSpec(
          refId: 'wiki_home',
          title: 'Wiki Home',
          icon: '📚',
          fullWidth: true,
          documentNodes: homeNodes,
        ),
        TemplatePageSpec(
          refId: 'page_getting_started',
          parentRef: 'wiki_home',
          title: 'Getting Started',
          icon: '👋',
          documentNodes: docGettingStarted,
        ),
        TemplatePageSpec(
          refId: 'page_handbook',
          parentRef: 'wiki_home',
          title: 'Architecture & Style Guide',
          icon: '🧭',
          documentNodes: docHandbook,
        ),
      ],
      databases: [
        TemplateDatabaseSpec(
          refId: 'db_docs',
          parentPageRef: 'wiki_home',
          title: 'Docs',
          fields: [
            TemplateFieldSpec(
              refId: 'f_doc_name',
              name: 'Title',
              fieldType: FieldType.RichText.value,
              isPrimary: true,
            ),
            TemplateFieldSpec(
              refId: 'f_doc_status',
              name: 'Status',
              fieldType: FieldType.Status.value,
              options: const [
                TemplateSelectOptionSpec(
                  name: 'Draft',
                  colorIndex: 1,
                ),
                TemplateSelectOptionSpec(
                  name: 'In Review',
                  colorIndex: 4,
                  statusGroup: 1,
                ),
                TemplateSelectOptionSpec(
                  name: 'Verified',
                  colorIndex: 6,
                  statusGroup: 2,
                ),
              ],
            ),
            TemplateFieldSpec(
              refId: 'f_doc_owner',
              name: 'Owner Email',
              fieldType: FieldType.Email.value,
            ),
            TemplateFieldSpec(
              refId: 'f_doc_tags',
              name: 'Tags',
              fieldType: FieldType.MultiSelect.value,
              options: const [
                TemplateSelectOptionSpec(name: 'Onboarding', colorIndex: 2),
                TemplateSelectOptionSpec(name: 'Guide', colorIndex: 5),
                TemplateSelectOptionSpec(name: 'Reference', colorIndex: 7),
              ],
            ),
            TemplateFieldSpec(
              refId: 'f_doc_verified',
              name: 'Verified',
              fieldType: FieldType.Checkbox.value,
            ),
            TemplateFieldSpec(
              refId: 'f_doc_updated',
              name: 'Last Edited',
              fieldType: FieldType.LastEditedTime.value,
            ),
          ],
          linkedViews: const [
            TemplateLinkedViewSpec(
              refId: 'lv_docs_gallery',
              parentPageRef: 'wiki_home',
              name: 'Docs Cards',
              layout: 3, // Gallery
            ),
          ],
          rowTemplates: const [
            DatabaseRowTemplate(
              id: 'wiki_doc_tpl',
              name: 'Standard Wiki Doc',
              icon: '📄',
              defaultTitle: 'Untitled Doc',
              bodyText:
                  '## Overview\nSummarize what this page covers.\n## Key Decisions\n- [ ] Confirmed offline workflow',
              isDefault: true,
            ),
          ],
          rows: [
            TemplateRowSpec(
              refId: 'row_doc_1',
              icon: '📖',
              cells: {
                'primary': 'Local-First Storage Overview',
                'f_doc_status': 'Verified',
                'f_doc_owner': 'owner@local.notely',
                'f_doc_tags': 'Reference,Guide',
                'f_doc_verified': 'Yes',
              },
              bodyNodes: [
                headingNode(level: 2, text: 'Summary').toJson(),
                paragraphNode(
                  text:
                      'All notes, databases, relations, and templates live offline inside your local workspace.',
                ).toJson(),
              ],
            ),
            TemplateRowSpec(
              refId: 'row_doc_2',
              icon: '✍️',
              cells: {
                'primary': 'Writing Formats Guide',
                'f_doc_status': 'In Review',
                'f_doc_owner': 'writer@local.notely',
                'f_doc_tags': 'Guide',
                'f_doc_verified': 'No',
              },
            ),
            TemplateRowSpec(
              refId: 'row_doc_3',
              icon: '⚡',
              cells: {
                'primary': 'Keyboard Shortcuts Cheat Sheet',
                'f_doc_status': 'Draft',
                'f_doc_owner': 'owner@local.notely',
                'f_doc_tags': 'Onboarding',
                'f_doc_verified': 'No',
              },
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // (b) Personal Dashboard
  // ---------------------------------------------------------------------------
  static TemplateBundle get personalDashboard {
    final nowIso = DateTime.now().toIso8601String();
    final tomorrowIso =
        DateTime.now().add(const Duration(days: 1)).toIso8601String();

    final homeNodes = [
      breadcrumbsBlockNode().toJson(),
      calloutNode(
        emoji: EmojiIconData.emoji('🏡'),
        delta: Delta()
          ..insert(
            'Personal Command Center — Tasks, Projects, Calendar schedule, and quick notes in one offline dashboard.',
          ),
      ).toJson(),
      simpleColumnsNode(
        children: [
          simpleColumnNode(
            ratio: 0.5,
            children: [
              headingNode(level: 2, text: 'Quick Capture'),
              actionButtonBlockNode(
                label: 'Add Task',
                icon: '✅',
                steps: const [
                  ActionButtonStep(
                    type: ActionStepType.addDbRow,
                    targetViewId: '@ref:db_pd_tasks',
                    title: 'New Action Item',
                  ),
                ],
              ),
              actionButtonBlockNode(
                label: 'Add Note',
                icon: '🗒️',
                style: 'amber',
                steps: const [
                  ActionButtonStep(
                    type: ActionStepType.addDbRow,
                    targetViewId: '@ref:db_pd_notes',
                    title: 'Quick Note',
                    openAfter: true,
                  ),
                ],
              ),
            ],
          ),
          simpleColumnNode(
            ratio: 0.5,
            children: [
              headingNode(level: 2, text: 'Today Focus'),
              todoListNode(checked: false, text: 'Review inbox & priorities'),
              todoListNode(checked: false, text: 'Finish top milestone'),
              todoListNode(checked: true, text: 'Workspace runs 100% offline'),
            ],
          ),
        ],
      ).toJson(),
      headingNode(level: 2, text: 'Task Board').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.boardType,
        parentRef: 'pd_home',
        viewRef: 'db_pd_tasks',
      ),
      simpleColumnsNode(
        children: [
          simpleColumnNode(
            ratio: 0.55,
            children: [
              headingNode(level: 2, text: 'Schedule Calendar'),
              _dbEmbedNode(
                type: DatabaseBlockKeys.calendarType,
                parentRef: 'pd_home',
                viewRef: 'lv_pd_calendar',
              ),
            ],
          ),
          simpleColumnNode(
            ratio: 0.45,
            children: [
              headingNode(level: 2, text: 'Scratchpad Notes'),
              _dbEmbedNode(
                type: DatabaseBlockKeys.gridType,
                parentRef: 'pd_home',
                viewRef: 'db_pd_notes',
              ),
            ],
          ),
        ],
      ).toJson(),
    ];

    return TemplateBundle(
      id: 'personal_dashboard',
      name: 'Personal Dashboard',
      icon: '🏡',
      category: 'Dashboard',
      isBuiltIn: true,
      description:
          '2-column daily workspace with Quick-Add buttons, Task Board, Schedule Calendar, and Notes feed.',
      rootRef: 'pd_home',
      pages: [
        TemplatePageSpec(
          refId: 'pd_home',
          title: 'Personal Dashboard',
          icon: '🏡',
          fullWidth: true,
          documentNodes: homeNodes,
        ),
      ],
      databases: [
        TemplateDatabaseSpec(
          refId: 'db_pd_tasks',
          parentPageRef: 'pd_home',
          title: 'Tasks',
          icon: '✅',
          defaultLayout: DatabaseLayoutPB.Board.value,
          fields: [
            TemplateFieldSpec(
              refId: 'f_pd_t_name',
              name: 'Task',
              fieldType: FieldType.RichText.value,
              isPrimary: true,
            ),
            TemplateFieldSpec(
              refId: 'f_pd_t_status',
              name: 'Status',
              fieldType: FieldType.Status.value,
              options: const [
                TemplateSelectOptionSpec(
                  name: 'To Do',
                ),
                TemplateSelectOptionSpec(
                  name: 'Doing',
                  colorIndex: 4,
                  statusGroup: 1,
                ),
                TemplateSelectOptionSpec(
                  name: 'Done',
                  colorIndex: 6,
                  statusGroup: 2,
                ),
              ],
            ),
            TemplateFieldSpec(
              refId: 'f_pd_t_due',
              name: 'Due Date',
              fieldType: FieldType.DateTime.value,
            ),
            TemplateFieldSpec(
              refId: 'f_pd_t_priority',
              name: 'Priority',
              fieldType: FieldType.SingleSelect.value,
              options: const [
                TemplateSelectOptionSpec(name: 'High', colorIndex: 8),
                TemplateSelectOptionSpec(name: 'Medium', colorIndex: 3),
                TemplateSelectOptionSpec(name: 'Low', colorIndex: 5),
              ],
            ),
          ],
          linkedViews: const [
            TemplateLinkedViewSpec(
              refId: 'lv_pd_calendar',
              parentPageRef: 'pd_home',
              name: 'Tasks Calendar',
              layout: 2, // Calendar
            ),
          ],
          rows: [
            TemplateRowSpec(
              refId: 'row_pd_1',
              icon: '🎯',
              cells: {
                'primary': 'Plan weekly priorities',
                'f_pd_t_status': 'Doing',
                'f_pd_t_due': nowIso,
                'f_pd_t_priority': 'High',
              },
            ),
            TemplateRowSpec(
              refId: 'row_pd_2',
              icon: '📖',
              cells: {
                'primary': 'Organize reading notes',
                'f_pd_t_status': 'To Do',
                'f_pd_t_due': tomorrowIso,
                'f_pd_t_priority': 'Medium',
              },
            ),
          ],
        ),
        TemplateDatabaseSpec(
          refId: 'db_pd_notes',
          parentPageRef: 'pd_home',
          title: 'Notes',
          icon: '🗒️',
          defaultLayout: DatabaseLayoutPB.List_.value,
          fields: [
            TemplateFieldSpec(
              refId: 'f_pd_n_title',
              name: 'Note',
              fieldType: FieldType.RichText.value,
              isPrimary: true,
            ),
            TemplateFieldSpec(
              refId: 'f_pd_n_tag',
              name: 'Area',
              fieldType: FieldType.SingleSelect.value,
              options: const [
                TemplateSelectOptionSpec(name: 'Ideas', colorIndex: 6),
                TemplateSelectOptionSpec(name: 'Journal', colorIndex: 2),
                TemplateSelectOptionSpec(name: 'Reading', colorIndex: 4),
              ],
            ),
          ],
          rows: const [
            TemplateRowSpec(
              refId: 'row_pd_n1',
              icon: '💡',
              cells: {
                'primary': 'Morning Reflection',
                'f_pd_n_tag': 'Journal',
              },
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // (c) Project Tracker
  // ---------------------------------------------------------------------------
  static TemplateBundle get projectTracker {
    final nowIso = DateTime.now().toIso8601String();
    final nextWeekIso =
        DateTime.now().add(const Duration(days: 7)).toIso8601String();

    final homeNodes = [
      breadcrumbsBlockNode().toJson(),
      calloutNode(
        emoji: EmojiIconData.emoji('🚀'),
        delta: Delta()
          ..insert(
            'Project Tracker — Projects & Tasks synced via two-way Relations, Rollups, Formulas, and Timeline view.',
          ),
      ).toJson(),
      simpleColumnsNode(
        children: [
          simpleColumnNode(
            ratio: 0.5,
            children: [
              actionButtonBlockNode(
                label: 'New Project',
                icon: '📁',
                steps: const [
                  ActionButtonStep(
                    type: ActionStepType.addDbRow,
                    targetViewId: '@ref:db_pt_projects',
                    title: 'New Project',
                    openAfter: true,
                  ),
                ],
              ),
            ],
          ),
          simpleColumnNode(
            ratio: 0.5,
            children: [
              actionButtonBlockNode(
                label: 'New Task',
                style: 'green',
                steps: const [
                  ActionButtonStep(
                    type: ActionStepType.addDbRow,
                    targetViewId: '@ref:db_pt_tasks',
                    title: 'New Deliverable',
                  ),
                ],
              ),
            ],
          ),
        ],
      ).toJson(),
      headingNode(level: 2, text: 'Active Projects Overview').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.gridType,
        parentRef: 'pt_home',
        viewRef: 'db_pt_projects',
      ),
      headingNode(level: 2, text: 'Project Timeline').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.gridType,
        parentRef: 'pt_home',
        viewRef: 'lv_pt_timeline',
      ),
      headingNode(level: 2, text: 'Tasks Board').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.boardType,
        parentRef: 'pt_home',
        viewRef: 'db_pt_tasks',
      ),
    ];

    return TemplateBundle(
      id: 'project_tracker',
      name: 'Project Tracker',
      icon: '🚀',
      category: 'Projects',
      isBuiltIn: true,
      description:
          'Two-way Projects ↔ Tasks relation, task count Rollup, Formula summary, and Timeline + Board views.',
      rootRef: 'pt_home',
      pages: [
        TemplatePageSpec(
          refId: 'pt_home',
          title: 'Project Tracker',
          icon: '🚀',
          fullWidth: true,
          documentNodes: homeNodes,
        ),
      ],
      databases: [
        TemplateDatabaseSpec(
          refId: 'db_pt_projects',
          parentPageRef: 'pt_home',
          title: 'Projects',
          icon: '📁',
          defaultLayout: DatabaseLayoutPB.Grid.value,
          fields: [
            TemplateFieldSpec(
              refId: 'f_pt_p_name',
              name: 'Project',
              fieldType: FieldType.RichText.value,
              isPrimary: true,
            ),
            TemplateFieldSpec(
              refId: 'f_pt_p_status',
              name: 'Status',
              fieldType: FieldType.Status.value,
              options: const [
                TemplateSelectOptionSpec(
                  name: 'Planned',
                  colorIndex: 1,
                ),
                TemplateSelectOptionSpec(
                  name: 'Active',
                  colorIndex: 4,
                  statusGroup: 1,
                ),
                TemplateSelectOptionSpec(
                  name: 'Shipped',
                  colorIndex: 6,
                  statusGroup: 2,
                ),
              ],
            ),
            TemplateFieldSpec(
              refId: 'f_pt_p_target',
              name: 'Target Date',
              fieldType: FieldType.DateTime.value,
            ),
            TemplateFieldSpec(
              refId: 'f_pt_p_tasks_rel',
              name: 'Tasks',
              fieldType: FieldType.Relation.value,
              relationTargetDbRef: 'db_pt_tasks',
              relationTwoWay: true,
            ),
            TemplateFieldSpec(
              refId: 'f_pt_p_task_count',
              name: 'Task Count',
              fieldType: FieldType.Rollup.value,
              rollupRelationFieldRef: 'f_pt_p_tasks_rel',
              rollupTargetFieldName: 'Task',
              rollupFunction: RollupFunctionPB.RollupCountAll.value,
            ),
            TemplateFieldSpec(
              refId: 'f_pt_p_summary',
              name: 'Scale Score',
              fieldType: FieldType.Formula.value,
              formulaExpression: 'prop("Task Count") * 10',
            ),
          ],
          linkedViews: const [
            TemplateLinkedViewSpec(
              refId: 'lv_pt_timeline',
              parentPageRef: 'pt_home',
              name: 'Roadmap Timeline',
              layout: 5, // Timeline
            ),
          ],
          rows: [
            TemplateRowSpec(
              refId: 'row_pt_p1',
              icon: '🧩',
              cells: {
                'primary': 'Desktop Release v1',
                'f_pt_p_status': 'Active',
                'f_pt_p_target': nextWeekIso,
              },
            ),
            TemplateRowSpec(
              refId: 'row_pt_p2',
              icon: '🎨',
              cells: {
                'primary': 'Design Polish',
                'f_pt_p_status': 'Planned',
                'f_pt_p_target': nowIso,
              },
            ),
          ],
        ),
        TemplateDatabaseSpec(
          refId: 'db_pt_tasks',
          parentPageRef: 'pt_home',
          title: 'Project Tasks',
          icon: '☑️',
          defaultLayout: DatabaseLayoutPB.Board.value,
          fields: [
            TemplateFieldSpec(
              refId: 'f_pt_t_name',
              name: 'Task',
              fieldType: FieldType.RichText.value,
              isPrimary: true,
            ),
            TemplateFieldSpec(
              refId: 'f_pt_t_status',
              name: 'Stage',
              fieldType: FieldType.Status.value,
              options: const [
                TemplateSelectOptionSpec(
                  name: 'Backlog',
                ),
                TemplateSelectOptionSpec(
                  name: 'In Progress',
                  colorIndex: 4,
                  statusGroup: 1,
                ),
                TemplateSelectOptionSpec(
                  name: 'Complete',
                  colorIndex: 6,
                  statusGroup: 2,
                ),
              ],
            ),
            TemplateFieldSpec(
              refId: 'f_pt_t_hours',
              name: 'Hours',
              fieldType: FieldType.Number.value,
            ),
          ],
          rows: [
            TemplateRowSpec(
              refId: 'row_pt_t1',
              icon: '🔧',
              cells: {
                'primary': 'Verify offline storage',
                'f_pt_t_status': 'In Progress',
                'f_pt_t_hours': '4',
              },
              relationLinks: {
                'f_pt_p_tasks_rel': ['row_pt_p1'],
              },
            ),
            TemplateRowSpec(
              refId: 'row_pt_t2',
              icon: '🧪',
              cells: {
                'primary': 'Write integration checklist',
                'f_pt_t_status': 'Backlog',
                'f_pt_t_hours': '2',
              },
              relationLinks: {
                'f_pt_p_tasks_rel': ['row_pt_p1'],
              },
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // (d) Writing Hub (Screenplay & Novel/Manuscript first-class)
  // ---------------------------------------------------------------------------
  static TemplateBundle get writingHub {
    final screenplayDocNodes = NotelyPageTemplates.documentFor(
      NotelyPageKind.screenplay,
    ).root.children.map((n) => n.toJson()).toList();
    final novelDocNodes = NotelyPageTemplates.documentFor(
      NotelyPageKind.novel,
    ).root.children.map((n) => n.toJson()).toList();

    final homeNodes = [
      breadcrumbsBlockNode().toJson(),
      calloutNode(
        emoji: EmojiIconData.emoji('🎬'),
        delta: Delta()
          ..insert(
            'Writing Studio — Manage screenplays, novels, chapters, and scenes. New rows created from templates open directly in Screenplay or Manuscript formatting.',
          ),
      ).toJson(),
      simpleColumnsNode(
        children: [
          simpleColumnNode(
            ratio: 0.5,
            children: [
              headingNode(level: 2, text: 'Quick Create'),
              actionButtonBlockNode(
                label: 'New Screenplay Page',
                icon: '🎬',
                steps: const [
                  ActionButtonStep(
                    type: ActionStepType.createSubpage,
                    title: 'Untitled Script',
                    pageKind: 'screenplay',
                    openAfter: true,
                  ),
                ],
              ),
              actionButtonBlockNode(
                label: 'New Novel Chapter',
                icon: '📖',
                style: 'green',
                steps: const [
                  ActionButtonStep(
                    type: ActionStepType.createSubpage,
                    title: 'Untitled Chapter',
                    pageKind: 'novel',
                    openAfter: true,
                  ),
                ],
              ),
            ],
          ),
          simpleColumnNode(
            ratio: 0.5,
            children: [
              headingNode(level: 2, text: 'Active Drafts'),
              subPageNode(viewId: '@ref:page_sample_script'),
              subPageNode(viewId: '@ref:page_sample_novel'),
            ],
          ),
        ],
      ).toJson(),
      headingNode(level: 2, text: 'Scenes & Chapters Tracker').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.gridType,
        parentRef: 'wh_home',
        viewRef: 'db_wh_scenes',
      ),
      headingNode(level: 2, text: 'Story Projects Gallery').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.gridType,
        parentRef: 'wh_home',
        viewRef: 'lv_wh_gallery',
      ),
    ];

    return TemplateBundle(
      id: 'writing_hub',
      name: 'Writing Hub',
      icon: '🎬',
      category: 'Writing',
      isBuiltIn: true,
      description:
          'Screenplay & Novel command center with dedicated row templates opening Screenplay or Manuscript editors.',
      rootRef: 'wh_home',
      pages: [
        TemplatePageSpec(
          refId: 'wh_home',
          title: 'Writing Hub',
          icon: '🎬',
          fullWidth: true,
          documentNodes: homeNodes,
        ),
        TemplatePageSpec(
          refId: 'page_sample_script',
          parentRef: 'wh_home',
          title: 'Pilot — Act I (Screenplay)',
          icon: '🎬',
          documentNodes: screenplayDocNodes,
        ),
        TemplatePageSpec(
          refId: 'page_sample_novel',
          parentRef: 'wh_home',
          title: 'Chapter 1 — Opening (Novel)',
          icon: '📖',
          documentNodes: novelDocNodes,
        ),
      ],
      databases: [
        TemplateDatabaseSpec(
          refId: 'db_wh_scenes',
          parentPageRef: 'wh_home',
          title: 'Scenes & Chapters',
          icon: '📝',
          defaultLayout: DatabaseLayoutPB.Grid.value,
          fields: [
            TemplateFieldSpec(
              refId: 'f_wh_title',
              name: 'Scene / Chapter',
              fieldType: FieldType.RichText.value,
              isPrimary: true,
            ),
            TemplateFieldSpec(
              refId: 'f_wh_format',
              name: 'Format',
              fieldType: FieldType.SingleSelect.value,
              options: const [
                TemplateSelectOptionSpec(name: 'Screenplay', colorIndex: 4),
                TemplateSelectOptionSpec(name: 'Novel', colorIndex: 7),
                TemplateSelectOptionSpec(name: 'Outline', colorIndex: 2),
              ],
            ),
            TemplateFieldSpec(
              refId: 'f_wh_stage',
              name: 'Draft Stage',
              fieldType: FieldType.Status.value,
              options: const [
                TemplateSelectOptionSpec(
                  name: 'Beat Sheet',
                ),
                TemplateSelectOptionSpec(
                  name: 'First Draft',
                  colorIndex: 3,
                  statusGroup: 1,
                ),
                TemplateSelectOptionSpec(
                  name: 'Polished',
                  colorIndex: 6,
                  statusGroup: 2,
                ),
              ],
            ),
            TemplateFieldSpec(
              refId: 'f_wh_words',
              name: 'Target Words',
              fieldType: FieldType.Number.value,
            ),
          ],
          linkedViews: const [
            TemplateLinkedViewSpec(
              refId: 'lv_wh_gallery',
              parentPageRef: 'wh_home',
              name: 'Manuscript & Script Cards',
              layout: 3, // Gallery
            ),
          ],
          rowTemplates: const [
            DatabaseRowTemplate(
              id: 'wh_screenplay_scene',
              name: 'Screenplay Scene',
              icon: '🎬',
              defaultTitle: 'INT. LOCATION - DAY',
              bodyKind: DatabaseRowBodyKind.screenplay,
              isDefault: true,
            ),
            DatabaseRowTemplate(
              id: 'wh_novel_chapter',
              name: 'Novel Chapter',
              icon: '📖',
              defaultTitle: 'Chapter ',
              bodyKind: DatabaseRowBodyKind.novel,
            ),
          ],
          rows: const [
            TemplateRowSpec(
              refId: 'row_wh_1',
              icon: '🎬',
              cells: {
                'primary': 'Scene 1 — Cold Open',
                'f_wh_format': 'Screenplay',
                'f_wh_stage': 'First Draft',
                'f_wh_words': '1200',
              },
              bodyKind: DatabaseRowBodyKind.screenplay,
            ),
            TemplateRowSpec(
              refId: 'row_wh_2',
              icon: '📖',
              cells: {
                'primary': 'Chapter 1 — The Signal',
                'f_wh_format': 'Novel',
                'f_wh_stage': 'Beat Sheet',
                'f_wh_words': '2500',
              },
              bodyKind: DatabaseRowBodyKind.novel,
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // (e) Finance Tracker (Income/Expenses, Categories, Budget vs Actual, Charts)
  // ---------------------------------------------------------------------------
  static TemplateBundle get financeTracker {
    final homeNodes = [
      breadcrumbsBlockNode().toJson(),
      calloutNode(
        emoji: EmojiIconData.emoji('💰'),
        delta: Delta()
          ..insert(
            'Finance Tracker — Track income & expenses, categories, and monthly budget vs actual spending locally.',
          ),
      ).toJson(),
      simpleColumnsNode(
        children: [
          simpleColumnNode(
            ratio: 0.5,
            children: [
              chartEmbedBlockNode(
                config: const ChartWidgetConfig(
                  id: 'fin_donut',
                  title: 'Spending by Category',
                  chartKind: NotelyChartKind.donut,
                  databaseViewId: '@ref:db_fin_tx',
                ),
              ),
            ],
          ),
          simpleColumnNode(
            ratio: 0.5,
            children: [
              chartEmbedBlockNode(
                config: const ChartWidgetConfig(
                  id: 'fin_line',
                  title: 'Monthly Cashflow Trend',
                  chartKind: NotelyChartKind.line,
                  databaseViewId: '@ref:db_fin_tx',
                ),
              ),
            ],
          ),
        ],
      ).toJson(),
      headingNode(level: 2, text: 'Transactions Ledger').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.gridType,
        parentRef: 'fin_home',
        viewRef: 'db_fin_tx',
      ),
      headingNode(level: 2, text: 'Category Budgets').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.gridType,
        parentRef: 'fin_home',
        viewRef: 'db_fin_budget',
      ),
    ];

    return TemplateBundle(
      id: 'finance_tracker',
      name: 'Finance Tracker',
      icon: '💰',
      category: 'Finance',
      isBuiltIn: true,
      description:
          'Income & expenses ledger, monthly category budgets with Budget vs Actual comparison, plus Donut & Line charts.',
      rootRef: 'fin_home',
      pages: [
        TemplatePageSpec(
          refId: 'fin_home',
          title: 'Finance Tracker',
          icon: '💰',
          fullWidth: true,
          documentNodes: homeNodes,
        ),
      ],
      databases: [
        TemplateDatabaseSpec(
          refId: 'db_fin_budget',
          parentPageRef: 'fin_home',
          title: 'Monthly Budgets',
          icon: '📊',
          defaultLayout: DatabaseLayoutPB.Grid.value,
          fields: [
            TemplateFieldSpec(
              refId: 'f_fin_b_cat',
              name: 'Category',
              fieldType: FieldType.RichText.value,
              isPrimary: true,
            ),
            TemplateFieldSpec(
              refId: 'f_fin_b_limit',
              name: 'Monthly Budget',
              fieldType: FieldType.Number.value,
            ),
            TemplateFieldSpec(
              refId: 'f_fin_b_actual',
              name: 'Actual Spent',
              fieldType: FieldType.Number.value,
            ),
          ],
          rows: const [
            TemplateRowSpec(
              refId: 'row_fin_b1',
              cells: {
                'primary': 'Housing & Utilities',
                'f_fin_b_limit': '1800',
                'f_fin_b_actual': '1650',
              },
            ),
            TemplateRowSpec(
              refId: 'row_fin_b2',
              cells: {
                'primary': 'Groceries & Dining',
                'f_fin_b_limit': '600',
                'f_fin_b_actual': '485',
              },
            ),
            TemplateRowSpec(
              refId: 'row_fin_b3',
              cells: {
                'primary': 'Software & Subscriptions',
                'f_fin_b_limit': '150',
                'f_fin_b_actual': '119',
              },
            ),
          ],
        ),
        TemplateDatabaseSpec(
          refId: 'db_fin_tx',
          parentPageRef: 'fin_home',
          title: 'Transactions',
          icon: '💳',
          defaultLayout: DatabaseLayoutPB.Grid.value,
          fields: [
            TemplateFieldSpec(
              refId: 'f_fin_title',
              name: 'Description',
              fieldType: FieldType.RichText.value,
              isPrimary: true,
            ),
            TemplateFieldSpec(
              refId: 'f_fin_type',
              name: 'Type',
              fieldType: FieldType.SingleSelect.value,
              options: const [
                TemplateSelectOptionSpec(name: 'Income', colorIndex: 6),
                TemplateSelectOptionSpec(name: 'Expense', colorIndex: 1),
              ],
            ),
            TemplateFieldSpec(
              refId: 'f_fin_cat',
              name: 'Category',
              fieldType: FieldType.SingleSelect.value,
              options: const [
                TemplateSelectOptionSpec(name: 'Salary', colorIndex: 6),
                TemplateSelectOptionSpec(name: 'Housing', colorIndex: 4),
                TemplateSelectOptionSpec(name: 'Groceries', colorIndex: 3),
                TemplateSelectOptionSpec(name: 'Software', colorIndex: 7),
              ],
            ),
            TemplateFieldSpec(
              refId: 'f_fin_amt',
              name: 'Amount',
              fieldType: FieldType.Number.value,
            ),
            TemplateFieldSpec(
              refId: 'f_fin_date',
              name: 'Date',
              fieldType: FieldType.DateTime.value,
            ),
            TemplateFieldSpec(
              refId: 'f_fin_month',
              name: 'Month',
              fieldType: FieldType.RichText.value,
            ),
          ],
          rows: const [
            TemplateRowSpec(
              refId: 'row_fin_1',
              icon: '💵',
              cells: {
                'primary': 'Monthly Paycheck',
                'f_fin_type': 'Income',
                'f_fin_cat': 'Salary',
                'f_fin_amt': '4500',
                'f_fin_month': '2026-06',
              },
            ),
            TemplateRowSpec(
              refId: 'row_fin_2',
              icon: '🏠',
              cells: {
                'primary': 'Rent & Fiber',
                'f_fin_type': 'Expense',
                'f_fin_cat': 'Housing',
                'f_fin_amt': '1650',
                'f_fin_month': '2026-06',
              },
            ),
            TemplateRowSpec(
              refId: 'row_fin_3',
              icon: '🛒',
              cells: {
                'primary': 'Weekly Market',
                'f_fin_type': 'Expense',
                'f_fin_cat': 'Groceries',
                'f_fin_amt': '185',
                'f_fin_month': '2026-06',
              },
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // (f) CRM (Contacts, Companies, Deals Pipeline Board, Activities & Dashboard)
  // ---------------------------------------------------------------------------
  static TemplateBundle get crm {
    final homeNodes = [
      breadcrumbsBlockNode().toJson(),
      calloutNode(
        emoji: EmojiIconData.emoji('🤝'),
        delta: Delta()
          ..insert(
            'CRM Hub — Manage contacts, client companies, deals pipeline board, follow-up reminders, and activity logs.',
          ),
      ).toJson(),
      simpleColumnsNode(
        children: [
          simpleColumnNode(
            ratio: 0.5,
            children: [
              chartEmbedBlockNode(
                config: const ChartWidgetConfig(
                  id: 'crm_kpi',
                  title: 'Open Pipeline Deals',
                  chartKind: NotelyChartKind.kpi,
                  databaseViewId: '@ref:db_crm_deals',
                ),
              ),
            ],
          ),
          simpleColumnNode(
            ratio: 0.5,
            children: [
              chartEmbedBlockNode(
                config: const ChartWidgetConfig(
                  id: 'crm_bar',
                  title: 'Deals by Stage',
                  databaseViewId: '@ref:db_crm_deals',
                ),
              ),
            ],
          ),
        ],
      ).toJson(),
      headingNode(level: 2, text: 'Deals Pipeline').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.boardType,
        parentRef: 'crm_home',
        viewRef: 'db_crm_deals',
      ),
      headingNode(level: 2, text: 'Contacts & Companies').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.gridType,
        parentRef: 'crm_home',
        viewRef: 'db_crm_contacts',
      ),
    ];

    return TemplateBundle(
      id: 'crm',
      name: 'Personal & Client CRM',
      icon: '🤝',
      category: 'Work',
      isBuiltIn: true,
      description:
          'Track contacts, companies, Kanban deals pipeline, follow-up reminder dates, and pipeline metrics.',
      rootRef: 'crm_home',
      pages: [
        TemplatePageSpec(
          refId: 'crm_home',
          title: 'CRM',
          icon: '🤝',
          fullWidth: true,
          documentNodes: homeNodes,
        ),
      ],
      databases: [
        TemplateDatabaseSpec(
          refId: 'db_crm_contacts',
          parentPageRef: 'crm_home',
          title: 'Contacts & Companies',
          icon: '👤',
          defaultLayout: DatabaseLayoutPB.Grid.value,
          fields: [
            TemplateFieldSpec(
              refId: 'f_crm_name',
              name: 'Contact Name',
              fieldType: FieldType.RichText.value,
              isPrimary: true,
            ),
            TemplateFieldSpec(
              refId: 'f_crm_company',
              name: 'Company',
              fieldType: FieldType.RichText.value,
            ),
            TemplateFieldSpec(
              refId: 'f_crm_email',
              name: 'Email',
              fieldType: FieldType.Email.value,
            ),
            TemplateFieldSpec(
              refId: 'f_crm_followup',
              name: 'Follow-up Date',
              fieldType: FieldType.DateTime.value,
            ),
          ],
          rows: const [
            TemplateRowSpec(
              refId: 'row_crm_c1',
              icon: '👤',
              cells: {
                'primary': 'Maya Lin',
                'f_crm_company': 'Northstar Studio',
                'f_crm_email': 'maya@northstar.example',
              },
            ),
            TemplateRowSpec(
              refId: 'row_crm_c2',
              icon: '🏢',
              cells: {
                'primary': 'Devon Brooks',
                'f_crm_company': 'Harbor Systems',
                'f_crm_email': 'devon@harbor.example',
              },
            ),
          ],
        ),
        TemplateDatabaseSpec(
          refId: 'db_crm_deals',
          parentPageRef: 'crm_home',
          title: 'Deals Pipeline',
          icon: '💼',
          defaultLayout: DatabaseLayoutPB.Board.value,
          fields: [
            TemplateFieldSpec(
              refId: 'f_crm_deal',
              name: 'Deal',
              fieldType: FieldType.RichText.value,
              isPrimary: true,
            ),
            TemplateFieldSpec(
              refId: 'f_crm_stage',
              name: 'Stage',
              fieldType: FieldType.Status.value,
              options: const [
                TemplateSelectOptionSpec(name: 'Lead'),
                TemplateSelectOptionSpec(
                  name: 'Proposal Sent',
                  colorIndex: 3,
                  statusGroup: 1,
                ),
                TemplateSelectOptionSpec(
                  name: 'Closed Won',
                  colorIndex: 6,
                  statusGroup: 2,
                ),
              ],
            ),
            TemplateFieldSpec(
              refId: 'f_crm_value',
              name: 'Value',
              fieldType: FieldType.Number.value,
            ),
            TemplateFieldSpec(
              refId: 'f_crm_activity',
              name: 'Last Activity Note',
              fieldType: FieldType.RichText.value,
            ),
            TemplateFieldSpec(
              refId: 'f_crm_contact_rel',
              name: 'Primary Contact',
              fieldType: FieldType.Relation.value,
              relationTargetDbRef: 'db_crm_contacts',
            ),
          ],
          rows: const [
            TemplateRowSpec(
              refId: 'row_crm_d1',
              icon: '💼',
              cells: {
                'primary': 'Design Retainer Q3',
                'f_crm_stage': 'Proposal Sent',
                'f_crm_value': '8500',
                'f_crm_activity': 'Sent revised scope PDF',
              },
              relationLinks: {
                'f_crm_contact_rel': ['row_crm_c1'],
              },
            ),
            TemplateRowSpec(
              refId: 'row_crm_d2',
              icon: '🚀',
              cells: {
                'primary': 'Systems Audit',
                'f_crm_stage': 'Lead',
                'f_crm_value': '4200',
                'f_crm_activity': 'Discovery call scheduled',
              },
              relationLinks: {
                'f_crm_contact_rel': ['row_crm_c2'],
              },
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // (g) Habit Tracker
  // ---------------------------------------------------------------------------
  static TemplateBundle get habitTracker {
    final homeNodes = [
      breadcrumbsBlockNode().toJson(),
      calloutNode(
        emoji: EmojiIconData.emoji('✅'),
        delta: Delta()
          ..insert(
            'Habit Tracker — Daily consistency tracker with streaks, recurring check-ins, and weekly progress review.',
          ),
      ).toJson(),
      headingNode(level: 2, text: 'Daily Habit Log').toJson(),
      _dbEmbed(
        type: DatabaseBlockKeys.gridType,
        parentRef: 'hab_home',
        viewRef: 'db_habits',
      ),
    ];

    return TemplateBundle(
      id: 'habit_tracker',
      name: 'Habit Tracker',
      icon: '✅',
      category: 'Personal',
      isBuiltIn: true,
      description:
          'Track daily habits, check-in checkboxes, streaks, and notes with recurring row templates.',
      rootRef: 'hab_home',
      pages: [
        TemplatePageSpec(
          refId: 'hab_home',
          title: 'Habit Tracker',
          icon: '✅',
          fullWidth: true,
          documentNodes: homeNodes,
        ),
      ],
      databases: [
        TemplateDatabaseSpec(
          refId: 'db_habits',
          parentPageRef: 'hab_home',
          title: 'Habits',
          icon: '🌱',
          defaultLayout: DatabaseLayoutPB.Grid.value,
          fields: [
            TemplateFieldSpec(
              refId: 'f_hab_name',
              name: 'Habit / Date',
              fieldType: FieldType.RichText.value,
              isPrimary: true,
            ),
            TemplateFieldSpec(
              refId: 'f_hab_deepwork',
              name: 'Deep Work (60m)',
              fieldType: FieldType.Checkbox.value,
            ),
            TemplateFieldSpec(
              refId: 'f_hab_move',
              name: 'Exercise / Walk',
              fieldType: FieldType.Checkbox.value,
            ),
            TemplateFieldSpec(
              refId: 'f_hab_read',
              name: 'Read 20 Pages',
              fieldType: FieldType.Checkbox.value,
            ),
            TemplateFieldSpec(
              refId: 'f_hab_note',
              name: 'Notes',
              fieldType: FieldType.RichText.value,
            ),
          ],
          rowTemplates: const [
            DatabaseRowTemplate(
              id: 'hab_daily_tpl',
              name: 'Daily Check-In',
              icon: '✅',
              defaultTitle: 'Today Check-In',
              recurrence: TemplateRecurrence.daily,
              isDefault: true,
            ),
          ],
          rows: const [
            TemplateRowSpec(
              refId: 'row_hab_1',
              icon: '✅',
              cells: {
                'primary': 'Day 1 Baseline',
                'f_hab_deepwork': 'Yes',
                'f_hab_move': 'Yes',
                'f_hab_read': 'No',
                'f_hab_note': 'Strong morning focus session.',
              },
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // (e2) Finance Sheet & Bound Charts (Spreadsheet + Live shadcn Charts)
  // ---------------------------------------------------------------------------
  static TemplateBundle get financeSpreadsheet {
    final sheetDoc = NotelySheetDocument(
      id: '@ref:fin_sheet_main',
      title: 'Monthly Budget Ledger',
      activeTabId: 'budget_tab',
      tabs: const [
        NotelySheetTab(
          id: 'budget_tab',
          name: 'Budget',
          rowCount: 16,
          colCount: 6,
          frozenRows: 1,
          cells: {
            '0,0': NotelySheetCell(raw: 'Category'),
            '0,1': NotelySheetCell(raw: 'Budget'),
            '0,2': NotelySheetCell(raw: 'Actual'),
            '0,3': NotelySheetCell(raw: 'Remaining'),
            '1,0': NotelySheetCell(raw: 'Housing'),
            '1,1': NotelySheetCell(raw: '1500', format: SheetCellFormat.currency),
            '1,2': NotelySheetCell(raw: '1450', format: SheetCellFormat.currency),
            '1,3': NotelySheetCell(raw: '=B2-C2', format: SheetCellFormat.currency),
            '2,0': NotelySheetCell(raw: 'Groceries'),
            '2,1': NotelySheetCell(raw: '550', format: SheetCellFormat.currency),
            '2,2': NotelySheetCell(raw: '480', format: SheetCellFormat.currency),
            '2,3': NotelySheetCell(raw: '=B3-C3', format: SheetCellFormat.currency),
            '3,0': NotelySheetCell(raw: 'Utilities'),
            '3,1': NotelySheetCell(raw: '240', format: SheetCellFormat.currency),
            '3,2': NotelySheetCell(raw: '215', format: SheetCellFormat.currency),
            '3,3': NotelySheetCell(raw: '=B4-C4', format: SheetCellFormat.currency),
            '4,0': NotelySheetCell(raw: 'Savings'),
            '4,1': NotelySheetCell(raw: '600', format: SheetCellFormat.currency),
            '4,2': NotelySheetCell(raw: '650', format: SheetCellFormat.currency),
            '4,3': NotelySheetCell(raw: '=B5-C5', format: SheetCellFormat.currency),
            '5,0': NotelySheetCell(raw: 'Total'),
            '5,1': NotelySheetCell(
              raw: '=SUM(B2:B5)',
              format: SheetCellFormat.currency,
            ),
            '5,2': NotelySheetCell(
              raw: '=SUM(C2:C5)',
              format: SheetCellFormat.currency,
            ),
            '5,3': NotelySheetCell(
              raw: '=SUM(D2:D5)',
              format: SheetCellFormat.currency,
            ),
          },
        ),
      ],
    );

    final homeNodes = [
      breadcrumbsBlockNode().toJson(),
      calloutNode(
        emoji: EmojiIconData.emoji('📊'),
        delta: Delta()
          ..insert(
            'Monthly Budget Spreadsheet & Live Charts — Edit any cell below and both charts recalculate live.',
          ),
      ).toJson(),
      simpleColumnsNode(
        children: [
          simpleColumnNode(
            ratio: 0.55,
            children: [
              chartEmbedBlockNode(
                config: const ChartWidgetConfig(
                  id: 'fin_sheet_bar',
                  title: 'Budget vs Actual',
                  dataSource: ChartDataSource.sheet,
                  sheetId: '@ref:fin_sheet_main',
                  sheetRange: 'Budget!A1:C5',
                ),
              ),
            ],
          ),
          simpleColumnNode(
            ratio: 0.45,
            children: [
              chartEmbedBlockNode(
                config: const ChartWidgetConfig(
                  id: 'fin_sheet_donut',
                  title: 'Actual Spend Share',
                  chartKind: NotelyChartKind.donut,
                  dataSource: ChartDataSource.sheet,
                  sheetId: '@ref:fin_sheet_main',
                  sheetRange: 'Budget!A1:B5',
                ),
              ),
            ],
          ),
        ],
      ).toJson(),
      headingNode(level: 2, text: 'Budget Sheet').toJson(),
      sheetBlockNode(initialData: sheetDoc, heightPx: 380).toJson(),
    ];

    return TemplateBundle(
      id: 'finance_spreadsheet',
      name: 'Budget Sheet & Charts',
      icon: '📊',
      category: 'Finance',
      isBuiltIn: true,
      description:
          'Interactive formula spreadsheet (Budget vs Actual with =SUM) linked live to Bar & Donut charts.',
      rootRef: 'fin_sheet_root',
      pages: [
        TemplatePageSpec(
          refId: 'fin_sheet_root',
          title: 'Budget Sheet & Charts',
          icon: '📊',
          fullWidth: true,
          documentNodes: homeNodes,
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // (h) Blank
  // ---------------------------------------------------------------------------
  static TemplateBundle get blank {
    return TemplateBundle(
      id: 'blank',
      name: 'Blank Page',
      isBuiltIn: true,
      description: 'Clean blank page ready for notes, blocks, or databases.',
      rootRef: 'blank_root',
      pages: [
        TemplatePageSpec(
          refId: 'blank_root',
          title: 'Untitled',
          documentNodes: [
            paragraphNode().toJson(),
          ],
        ),
      ],
    );
  }
}
