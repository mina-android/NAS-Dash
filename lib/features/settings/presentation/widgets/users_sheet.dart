import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../../../core/widgets/glass_card.dart';
import '../../../../core/widgets/state_views.dart';

class UsersSheet extends StatefulWidget {
  final List<Map<String, dynamic>> users;

  const UsersSheet({super.key, required this.users});

  @override
  State<UsersSheet> createState() => _UsersSheetState();
}

class _UsersSheetState extends State<UsersSheet> {
  bool _showSystemUsers = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final displayedUsers = widget.users.where((u) {
      if (_showSystemUsers) return true;
      final builtin = u['builtin'] as bool? ?? false;
      final uid = (u['uid'] as num?)?.toInt() ?? 0;
      return !builtin && uid >= 1000;
    }).toList(growable: false);

    return AppModalSheet(
      title: 'User Accounts',
      subtitle: 'Showing ${displayedUsers.length} account(s)',
      icon: Icons.manage_accounts_outlined,
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Include built-in & system accounts',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                value: _showSystemUsers,
                onChanged: (val) => setState(() => _showSystemUsers = val),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Flexible(
            child: displayedUsers.isEmpty
                ? AppEmptyState(
                    icon: Icons.person_off_outlined,
                    title: 'No matching users',
                    subtitle: _showSystemUsers
                        ? 'No user accounts were returned by TrueNAS.'
                        : 'No non-system created users found. Toggle system accounts to view built-in entries.',
                    actionLabel: _showSystemUsers ? null : 'Show system accounts',
                    onAction: _showSystemUsers
                        ? null
                        : () => setState(() => _showSystemUsers = true),
                    padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: displayedUsers.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final u = displayedUsers[index];
                      final username = u['username']?.toString() ?? 'user';
                      final fullName = u['full_name']?.toString() ?? '';
                      final uid = u['uid']?.toString() ?? '—';
                      final sudo = u['sudo'] as bool? ?? false;
                      final locked = u['locked'] as bool? ?? false;
                      final shell = u['shell']?.toString() ?? '/bin/sh';
                      final builtin = u['builtin'] as bool? ?? false;

                      return GlassCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHighest,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                locked
                                    ? Icons.lock_person_outlined
                                    : (sudo
                                        ? Icons.admin_panel_settings_outlined
                                        : Icons.person_outline),
                                size: 20,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        username,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: colorScheme.onSurface,
                                        ),
                                      ),
                                      if (sudo)
                                        _badge('SUDO', AppColors.warning),
                                      if (builtin)
                                        _badge('BUILTIN', colorScheme.onSurfaceVariant),
                                      if (locked)
                                        _badge('LOCKED', AppColors.critical),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${fullName.isNotEmpty ? "$fullName • " : ""}UID: $uid • Shell: $shell',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _badge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
