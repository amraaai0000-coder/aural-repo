import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_config.dart';
import '../../viewmodels/practice_viewmodel.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/choose_voice_sheet.dart';
import '../../widgets/voice_session_body.dart';

class PracticeScreen extends StatefulWidget {
  const PracticeScreen({super.key});

  @override
  State<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends State<PracticeScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      unawaited(context.read<PracticeViewModel>().pause());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.read<PracticeViewModel>();
    return Column(
      children: [
        AppTopBar(beforeLeaving: () => unawaited(vm.pause())),
        Expanded(
          child: VoiceSessionBody(
            viewModel: vm,
            showStartLabel: true,
            showEndButton: true,
            onPickVoice: () => pickVoice(
              context,
              session: vm,
              defaultVoiceId: AppConfig.defaultPracticeVoiceId,
              mode: 'practice',
            ),
          ),
        ),
      ],
    );
  }
}
