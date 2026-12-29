import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/role_model.dart';
import '../../repositories/catalog_repository.dart';
import '../../theme/app_theme.dart';
import '../../viewmodels/progress_viewmodel.dart';
import '../../viewmodels/roleplay_viewmodel.dart';
import '../../widgets/app_top_bar.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/role_avatar.dart';
import 'roleplay_session_screen.dart';

class RoleplayListScreen extends StatelessWidget {
  const RoleplayListScreen({super.key});

  Future<void> _open(BuildContext context, RoleModel role) async {
    final progress = context.read<ProgressViewModel>();
    context.read<RoleListViewModel>().select(role.id);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RoleplaySessionScreen(role: role),
      ),
    );
    await progress.load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final vm = context.watch<RoleListViewModel>();
    final selected =
        vm.selectedId ?? (vm.roles.isEmpty ? null : vm.roles.first.id);
    return Column(
      children: [
        const AppTopBar(),
        Expanded(
          child: RefreshIndicator(
            onRefresh: vm.load,
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: vm.roles.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Choose a Character',
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Tap any role to start speaking',
                          style: TextStyle(color: p.textMuted, fontSize: 13),
                        ),
                      ],
                    ),
                  );
                }
                final role = vm.roles[i - 1];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GlassCard(
                    selected: role.id == selected,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                    onTap: () => _open(context, role),
                    child: Row(
                      children: [
                        RoleAvatar(roleId: role.id),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            role.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: p.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: p.surfaceElevated,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: p.border),
                          ),
                          child: Text(
                            roleVoiceLabel(role),
                            style: TextStyle(
                              color: p.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
