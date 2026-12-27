import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../../../core/widgets/glass_card.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../system/providers/system_provider.dart';

class SmbAclBottomSheet extends StatefulWidget {
  final String shareName;
  final String sharePath;
  final SystemNotifier systemNotifier;
  final List<Map<String, dynamic>> users;
  final List<Map<String, dynamic>> groups;

  const SmbAclBottomSheet({
    super.key,
    required this.shareName,
    required this.sharePath,
    required this.systemNotifier,
    this.users = const [],
    this.groups = const [],
  });

  @override
  State<SmbAclBottomSheet> createState() => _SmbAclBottomSheetState();
}

class _SmbAclBottomSheetState extends State<SmbAclBottomSheet> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _aclData;

  @override
  void initState() {
    super.initState();
    _loadAcl();
  }

  Future<void> _loadAcl() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final data = await widget.systemNotifier.getFilesystemAcl(widget.sharePath);
      if (!mounted) return;

      if (data == null) {
        setState(() {
          _loading = false;
          _error =
              'Unable to fetch ACL for this share path. TrueNAS filesystem permissions may be POSIX or restricted.';
        });
      } else {
        setState(() {
          _loading = false;
          _aclData = data;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Failed to fetch ACL: $e';
      });
    }
  }

  String _resolveUserName(dynamic rawId, Map<String, String> uidMap) {
    if (rawId == null) return 'N/A';
    final key = rawId.toString();
    final name = uidMap[key];
    if (name != null && name.isNotEmpty) {
      return '$name ($key)';
    }
    if (key == '0') return 'root (0)';
    return key;
  }

  String _resolveGroupName(dynamic rawId, Map<String, String> gidMap) {
    if (rawId == null) return 'N/A';
    final key = rawId.toString();
    final name = gidMap[key];
    if (name != null && name.isNotEmpty) {
      return '$name ($key)';
    }
    if (key == '0') return 'root / wheel (0)';
    if (key == '544') return 'builtin_administrators (544)';
    if (key == '545') return 'builtin_users (545)';
    return key;
  }

  String _formatAclIdentity({
    required String tag,
    required String? who,
    required String id,
    required String ownerUser,
    required String ownerGroup,
    required Map<String, String> uidMap,
    required Map<String, String> gidMap,
  }) {
    final cleanWho =
        (who != null && who.trim().isNotEmpty && who != 'null') ? who.trim() : null;
    final cleanId = (id.isNotEmpty && id != 'null' && id != '-1') ? id : '';
    final upperTag = tag.toUpperCase();

    if (cleanWho != null) {
      if (cleanId.isNotEmpty && !cleanWho.contains(cleanId)) {
        return '$tag: $cleanWho ($cleanId)';
      }
      return '$tag: $cleanWho';
    }

    if (tag == 'owner@' || upperTag == 'USER_OBJ') {
      return 'Owner ($ownerUser)';
    }
    if (tag == 'group@' || upperTag == 'GROUP_OBJ') {
      return 'Owner Group ($ownerGroup)';
    }
    if (tag == 'everyone@' || upperTag == 'OTHER') {
      return 'Everyone (everyone@)';
    }

    if (upperTag.contains('USER') && cleanId.isNotEmpty) {
      final resolved = uidMap[cleanId] ?? (cleanId == '0' ? 'root' : null);
      if (resolved != null) {
        return '$tag: $resolved ($cleanId)';
      }
      return '$tag ($cleanId)';
    }

    if (upperTag.contains('GROUP') && cleanId.isNotEmpty) {
      final resolved = gidMap[cleanId] ??
          (cleanId == '0'
              ? 'wheel'
              : cleanId == '544'
                  ? 'builtin_administrators'
                  : cleanId == '545'
                      ? 'builtin_users'
                      : null);
      if (resolved != null) {
        return '$tag: $resolved ($cleanId)';
      }
      return '$tag ($cleanId)';
    }

    return cleanId.isNotEmpty ? '$tag ($cleanId)' : tag;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AppModalSheet(
      title: 'SMB ACL: ${widget.shareName}',
      subtitle: widget.sharePath,
      icon: Icons.security_outlined,
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      actions: [
        IconButton(
          tooltip: 'Refresh ACL',
          icon: const Icon(Icons.refresh_rounded, size: 20),
          color: colorScheme.onSurfaceVariant,
          onPressed: _loading ? null : _loadAcl,
        ),
      ],
      child: _buildBody(colorScheme),
    );
  }

  Widget _buildBody(ColorScheme colorScheme) {
    if (_loading) {
      return const SkeletonList(
        itemCount: 3,
        linesPerCard: 2,
        showLeading: false,
        shrinkWrap: true,
        padding: EdgeInsets.symmetric(vertical: 4),
      );
    }

    if (_error != null) {
      return AppErrorState(
        title: 'Unable to load ACL',
        message: _error,
        onRetry: _loadAcl,
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      );
    }

    final acl = _aclData?['acl'] as List? ?? const [];
    final aclType = _aclData?['acltype']?.toString() ?? 'NFSv4 / POSIX';

    final uidMap = <String, String>{};
    for (final u in widget.users) {
      final uid = u['uid']?.toString();
      final username = u['username']?.toString();
      if (uid != null && username != null && username.isNotEmpty) {
        uidMap[uid] = username;
      }
    }

    final gidMap = <String, String>{};
    for (final g in widget.groups) {
      final gid = g['gid']?.toString();
      final groupName = (g['group'] ?? g['name'])?.toString();
      if (gid != null && groupName != null && groupName.isNotEmpty) {
        gidMap[gid] = groupName;
      }
    }

    final ownerUser = _resolveUserName(_aclData?['uid'], uidMap);
    final ownerGroup = _resolveGroupName(_aclData?['gid'], gidMap);

    return ListView(
      shrinkWrap: true,
      children: [
        GlassCard(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              _summaryItem(colorScheme, 'ACL Type', aclType),
              _summaryItem(colorScheme, 'Owner User', ownerUser),
              _summaryItem(colorScheme, 'Owner Group', ownerGroup),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'ACCESS CONTROL ENTRIES (${acl.length})',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        if (acl.isEmpty)
          const AppEmptyState(
            icon: Icons.lock_open_outlined,
            title: 'No explicit ACL entries',
            subtitle: 'No custom access control entries were reported for this path.',
            padding: EdgeInsets.symmetric(vertical: 20, horizontal: 12),
          )
        else
          ...acl.whereType<Map>().map((rawEntry) {
            final entry = Map<String, dynamic>.from(rawEntry);
            final tag = entry['tag']?.toString() ?? 'USER';
            final who = entry['who']?.toString();
            final id = entry['id']?.toString() ?? '';
            final type = entry['type']?.toString().toUpperCase() ?? 'ALLOW';
            final isAllow = type == 'ALLOW';
            final badgeColor = isAllow ? AppColors.healthy : AppColors.critical;
            final perms = entry['perms'] is Map
                ? Map<String, dynamic>.from(entry['perms'] as Map)
                : null;

            final identityLabel = _formatAclIdentity(
              tag: tag,
              who: who,
              id: id,
              ownerUser: ownerUser,
              ownerGroup: ownerGroup,
              uidMap: uidMap,
              gidMap: gidMap,
            );

            final activePerms = perms?.entries
                    .where((e) => e.value == true)
                    .map((e) => e.key.toUpperCase())
                    .toList(growable: false) ??
                const <String>[];

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: badgeColor.withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        tag.toUpperCase().contains('GROUP')
                            ? Icons.group_outlined
                            : Icons.person_outline,
                        size: 16,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          identityLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          type,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: badgeColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (activePerms.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: activePerms.map((p) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            p,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        );
                      }).toList(growable: false),
                    ),
                  ],
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _summaryItem(ColorScheme colorScheme, String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
