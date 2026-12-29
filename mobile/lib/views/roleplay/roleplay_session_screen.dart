import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../models/role_model.dart';
import '../../models/session_model.dart';
import '../../viewmodels/roleplay_viewmodel.dart';
import '../../viewmodels/settings_viewmodel.dart';
import '../../widgets/choose_voice_sheet.dart';
import '../../widgets/voice_session_body.dart';

class RoleplaySessionScreen extends StatefulWidget {
  const RoleplaySessionScreen({super.key, required this.role, this.resume});

  final RoleModel role;
  final SessionDetail? resume;

  @override
  State<RoleplaySessionScreen> createState() => _RoleplaySessionScreenState();
}

class _RoleplaySessionScreenState extends State<RoleplaySessionScreen>
    with WidgetsBindingObserver {
  late final RoleplayViewModel _vm;

  @override
  void initState() {
    super.initState();
    _vm = context.read<AppServices>().createRoleplayViewModel(
          widget.role,
          context.read<SettingsViewModel>(),
        );
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final saved = widget.resume;
      if (saved == null) {
        unawaited(_vm.start());
        return;
      }
      unawaited(_vm.resume(saved));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) unawaited(_vm.pause());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _vm.dispose();
    super.dispose();
  }

  Future<void> _newConversation() async {
    await _vm.reset();
    await _vm.start();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(
          widget.role.title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz),
            onSelected: (_) => _newConversation(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'new', child: Text('New conversation')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: VoiceSessionBody(
          viewModel: _vm,
          showEndButton: true,
          endingLabel: 'Ending roleplay...',
          // Hanging up closes the call screen.
          onEnded: () {
            if (ModalRoute.of(context)?.isCurrent ?? false) {
              Navigator.of(context).pop();
            }
          },
          onPickVoice: () => pickVoice(
            context,
            session: _vm,
            defaultVoiceId: widget.role.defaultVoiceId,
            mode: 'roleplay',
            role: widget.role,
          ),
        ),
      ),
    );
  }
}
