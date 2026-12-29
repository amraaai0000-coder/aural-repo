import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../models/session_model.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../viewmodels/history_viewmodel.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/glass_card.dart';
import 'history_detail_screen.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({
    super.key,
    required this.onNewSession,
    required this.onResume,
  });

  final VoidCallback onNewSession;
  final ValueChanged<SessionDetail> onResume;

  Future<void> _open(BuildContext context, SessionSummary session) async {
    final vm = context.read<HistoryViewModel>();
    try {
      final detail = await vm.detail(session);
      if (!context.mounted) return;
      final resume = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => HistoryDetailScreen(
            title: session.title,
            detail: detail,
          ),
        ),
      );
      if (resume == true) onResume(detail);
    } on ApiException catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _rename(BuildContext context, SessionSummary session) async {
    final vm = context.read<HistoryViewModel>();
    final title = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initial: session.title),
    );
    if (title == null) return;
    final ok = await vm.rename(session.id, title);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(vm.error ?? 'Could not rename the session.')),
      );
    }
  }

  Future<void> _delete(BuildContext context, SessionSummary session) async {
    final vm = context.read<HistoryViewModel>();
    final ok = await vm.delete(session.id);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(vm.error ?? 'Could not delete the session.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final vm = context.watch<HistoryViewModel>();
    final sessions = vm.visible;

    return Stack(
      children: [
        Column(
          children: [
            const AppTopBar(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: TextField(
                onChanged: vm.setQuery,
                decoration: InputDecoration(
                  hintText: 'Search sessions...',
                  hintStyle: TextStyle(color: p.textMuted),
                  prefixIcon: Icon(Icons.search, color: p.textMuted),
                  filled: true,
                  fillColor: p.surface,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: p.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.cyan),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final (value, label) in const [
                    (HistoryFilter.all, 'All'),
                    (HistoryFilter.practice, 'Learn'),
                    (HistoryFilter.roleplay, 'Roleplay'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(label),
                        labelStyle: const TextStyle(color: Colors.white),
                        selected: vm.filter == value,
                        showCheckmark: false,
                        shape: const StadiumBorder(),
                        // Light theme needs a dark fill behind white text.
                        backgroundColor:
                            p.isDark ? p.surface : const Color(0xFF39505E),
                        selectedColor: p.isDark
                            ? p.surfaceElevated
                            : const Color(0xFF1C2630),
                        side: BorderSide(
                          color: vm.filter == value ? AppColors.cyan : p.border,
                        ),
                        onSelected: (_) => vm.setFilter(value),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: vm.load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 90),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    if (vm.loading && sessions.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (vm.error != null && sessions.isEmpty)
                      _Notice('${vm.error}\nPull down to try again.')
                    else if (sessions.isEmpty)
                      _Notice(
                        vm.query.isEmpty
                            ? 'No sessions yet. Tap + to start one.'
                            : 'No sessions match your search.',
                      ),
                    for (final s in sessions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _SessionCard(
                          session: s,
                          onTap: () => _open(context, s),
                          onRename: () => _rename(context, s),
                          onDelete: () => _delete(context, s),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        Positioned(
          right: 18,
          bottom: 16,
          child: Container(
            padding: const EdgeInsets.all(1.5),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: AppColors.accentGradient,
            ),
            child: FloatingActionButton(
              heroTag: null,
              tooltip: 'New session',
              elevation: 0,
              shape: const CircleBorder(),
              backgroundColor: p.surface,
              foregroundColor: p.textPrimary,
              onPressed: onNewSession,
              child: const Icon(Icons.add),
            ),
          ),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.palette.textMuted),
        ),
      );
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  final SessionSummary session;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final muted = TextStyle(color: p.textMuted, fontSize: 12);
    final verdict = session.isRoleplay ? null : session.verdict;
    final turns = session.turnCount;
    final badge = verdict != null
        ? '${verdict[0].toUpperCase()}${verdict.substring(1)}'
        : (turns == null ? null : '$turns ${turns == 1 ? 'turn' : 'turns'}');
    final badgeColor = switch (verdict?.toLowerCase()) {
      'correct' => const Color(0xFF4CC38A),
      'close' => AppColors.orange,
      null => AppColors.cyan,
      _ => AppColors.error,
    };

    return GlassCard(
      accent: true,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: p.surfaceElevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: Icon(Icons.forum_outlined, color: p.textSecondary, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        session.title,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Session options',
                      icon: Icon(
                        Icons.more_vert,
                        size: 20,
                        color: p.textSecondary,
                      ),
                      onSelected: (v) =>
                          v == 'rename' ? onRename() : onDelete(),
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'rename',
                          child: Row(
                            children: [
                              Icon(Icons.edit_outlined, size: 18),
                              SizedBox(width: 10),
                              Text('Rename'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: AppColors.error,
                              ),
                              SizedBox(width: 10),
                              Text(
                                'Delete',
                                style: TextStyle(color: AppColors.error),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Text(HistoryViewModel.languagePairLabel(session), style: muted),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        formatSessionTime(session.updatedAt),
                        style: muted,
                      ),
                    ),
                    if (badge != null)
                      Container(
                        margin: const EdgeInsets.only(right: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          badge,
                          style: TextStyle(color: badgeColor, fontSize: 11),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial});

  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = _controller.text.trim();
    if (value.isNotEmpty) Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Rename'),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 200,
          onSubmitted: (_) => _save(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}
