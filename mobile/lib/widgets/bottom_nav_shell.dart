import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../models/session_model.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../viewmodels/history_viewmodel.dart';
import '../viewmodels/practice_viewmodel.dart';
import '../viewmodels/progress_viewmodel.dart';
import '../viewmodels/roleplay_viewmodel.dart';
import '../views/history/history_screen.dart';
import '../views/practice/practice_screen.dart';
import '../views/progress/progress_screen.dart';
import '../views/roleplay/roleplay_list_screen.dart';
import '../views/roleplay/roleplay_session_screen.dart';
import 'nav_icons.dart';
import 'learn_icon_painter.dart';

/// Set after a language or level change, so the app lands on Practice.
final ValueNotifier<bool> openPracticeRequest = ValueNotifier(false);

/// Owns the per-user view models, so logging out discards them.
class BottomNavShell extends StatelessWidget {
  const BottomNavShell({super.key});

  @override
  Widget build(BuildContext context) {
    final services = context.read<AppServices>();
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) =>
              ProgressViewModel(services.progress, services.history)..load(),
        ),
        ChangeNotifierProvider(
          create: (_) => HistoryViewModel(services.history)..load(),
        ),
        ChangeNotifierProvider(
          create: (context) => services.createPracticeViewModel(context.read()),
        ),
        ChangeNotifierProvider(
          create: (_) => RoleListViewModel(services.catalog)..load(),
        ),
      ],
      child: const _Tabs(),
    );
  }
}

class _Tabs extends StatefulWidget {
  const _Tabs();

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> {
  static const _history = 0, _practice = 1, _progress = 3;
  int _index = _history;

  @override
  void initState() {
    super.initState();
    if (openPracticeRequest.value) {
      openPracticeRequest.value = false;
      _index = _practice;
    }
    openPracticeRequest.addListener(_onPracticeRequest);
  }

  @override
  void dispose() {
    openPracticeRequest.removeListener(_onPracticeRequest);
    super.dispose();
  }

  void _onPracticeRequest() {
    if (!openPracticeRequest.value) return;
    // After the frame: the root gate may be about to replace this shell.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !openPracticeRequest.value) return;
      openPracticeRequest.value = false;
      unawaited(_newSession());
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _select(int index) {
    if (_index == _practice && index != _practice) {
      unawaited(context.read<PracticeViewModel>().pause());
    }
    if (index == _history) context.read<HistoryViewModel>().load();
    if (index == _progress) context.read<ProgressViewModel>().load();
    setState(() => _index = index);
  }

  Future<void> _newSession() async {
    final practice = context.read<PracticeViewModel>();
    _select(_practice);
    await practice.reset();
  }

  Future<void> _resume(SessionDetail detail) async {
    final summary = detail.summary;
    if (!summary.isRoleplay) {
      final practice = context.read<PracticeViewModel>();
      _select(_practice);
      await practice.resume(detail);
      return;
    }
    final roles = context.read<RoleListViewModel>().roles;
    final matches = roles.where((r) => r.id == summary.roleId);
    if (matches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This role is no longer available.')),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RoleplaySessionScreen(
          role: matches.first,
          resume: detail,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      HistoryScreen(onNewSession: _newSession, onResume: _resume),
      const PracticeScreen(),
      const RoleplayListScreen(),
      const ProgressScreen(),
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: _index,
          children: [
            for (var i = 0; i < screens.length; i++)
              TickerMode(enabled: i == _index, child: screens[i]),
          ],
        ),
      ),
      bottomNavigationBar: AuralBottomNav(index: _index, onSelect: _select),
    );
  }
}

class AuralBottomNav extends StatelessWidget {
  const AuralBottomNav({
    super.key,
    required this.index,
    required this.onSelect,
  });

  final int index;
  final ValueChanged<int> onSelect;

  static const labels = ['History', 'Learn', 'Roleplay', 'Progress'];

  Widget _icon(int i, Color color) => switch (i) {
        0 => CustomPaint(
            size: const Size.square(24),
            painter: HistoryIconPainter(color),
          ),
        1 => CustomPaint(
            size: const Size.square(24),
            painter: LearnIconPainter(color),
          ),
        2 => Icon(Icons.forum_outlined, size: 24, color: color),
        _ => CustomPaint(
            size: const Size.square(24),
            painter: ProgressIconPainter(color),
          ),
      };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.isDark ? AppColors.navBarDark : p.surface,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            for (var i = 0; i < labels.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  child: InkWell(
                    onTap: () => onSelect(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _icon(
                            i,
                            i == index ? p.textPrimary : AppColors.navInactive,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            labels[i],
                            style: TextStyle(
                              fontSize: 11,
                              color: i == index
                                  ? p.textPrimary
                                  : AppColors.navInactive,
                              fontWeight:
                                  i == index ? FontWeight.w600 : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
