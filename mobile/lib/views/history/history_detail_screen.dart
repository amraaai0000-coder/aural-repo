import 'package:flutter/material.dart';

import '../../models/session_model.dart';
import '../../widgets/transcript_overlay.dart';

/// Pops true when the user chooses to continue the conversation.
class HistoryDetailScreen extends StatelessWidget {
  const HistoryDetailScreen({
    super.key,
    required this.title,
    required this.detail,
  });

  final String title;
  final SessionDetail detail;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title, style: const TextStyle(fontSize: 17))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: detail.messages.isEmpty
                  ? const Center(child: Text('This session has no messages.'))
                  : TranscriptList(messages: detail.messages),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Continue conversation'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
