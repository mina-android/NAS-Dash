import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/format_utils.dart';
import '../../../../core/widgets/app_modal_sheet.dart';
import '../../../../core/widgets/glass_card.dart';
import '../../models/storage_models.dart';

const _tabularFigures = [FontFeature.tabularFigures()];

Future<void> showPoolDetailSheet(BuildContext context, ZfsPool pool) {
  return showAppModalSheet<void>(
    context: context,
    builder: (_) => PoolDetailSheet(pool: pool),
  );
}

Future<void> showDiskDetailSheet(BuildContext context, PhysicalDisk disk) {
  return showAppModalSheet<void>(
    context: context,
    builder: (_) => DiskDetailSheet(disk: disk),
  );
}

Future<void> showDatasetDetailSheet(BuildContext context, ZfsDataset dataset) {
  return showAppModalSheet<void>(
    context: context,
    builder: (_) => DatasetDetailSheet(dataset: dataset),
  );
}

Color _statusColor(String status, ColorScheme colorScheme) {
  final upper = status.toUpperCase();
  if (upper == 'ONLINE' || upper == 'FINISHED' || upper == 'HEALTHY') {
    return AppColors.healthy;
  }
  if (upper == 'DEGRADED' ||
      upper == 'SCANNING' ||
      upper == 'RESILVERING' ||
      upper == 'CANCELED') {
    return AppColors.warning;
  }
  if (upper == 'FAULTED' || upper == 'UNAVAIL' || upper == 'OFFLINE') {
    return AppColors.critical;
  }
  return colorScheme.onSurfaceVariant;
}

class _StatusPill extends StatelessWidget {
  final String label;
  final Color color;

  const _StatusPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
          fontFeatures: _tabularFigures,
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final IconData icon;

  const _SectionHeader({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final bool tabular;
  final bool selectable;
  final Widget? trailing;

  const _DetailRow({
    required this.label,
    required this.value,
    this.tabular = false,
    this.selectable = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final valueStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: colorScheme.onSurface,
      fontFeatures: tabular ? _tabularFigures : null,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 124,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: selectable
                ? SelectableText(value, style: valueStyle)
                : Text(value, style: valueStyle),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}

class _ReadOnlyNotice extends StatelessWidget {
  const _ReadOnlyNotice();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.visibility_outlined,
          size: 14,
          color: colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            'Read-only inspection. Pool and dataset edits are disabled.',
            style: TextStyle(
              fontSize: 11,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// Strictly read-only Tier 2 detail sheet for a ZFS pool.
class PoolDetailSheet extends StatelessWidget {
  final ZfsPool pool;

  const PoolDetailSheet({super.key, required this.pool});

  Widget _buildVdevSection(
    BuildContext context,
    String title,
    IconData icon,
    List<VdevInfo> vdevs,
  ) {
    if (vdevs.isEmpty) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(title: '$title (${vdevs.length})', icon: icon),
          ...vdevs.map((vdev) {
            final vdevColor = _statusColor(vdev.status, colorScheme);
            final totalErr =
                vdev.readErrors + vdev.writeErrors + vdev.checksumErrors;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GlassCard(
                padding: const EdgeInsets.all(14),
                borderRadius: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${vdev.type} • ${vdev.name.isNotEmpty ? vdev.name : 'vdev'}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _StatusPill(label: vdev.status, color: vdevColor),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        if (vdev.size > 0)
                          Text(
                            'Size: ${FormatUtils.formatBytes(vdev.size)}',
                            style: TextStyle(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                              fontFeatures: _tabularFigures,
                            ),
                          ),
                        Text(
                          'Errors R:${vdev.readErrors} W:${vdev.writeErrors} C:${vdev.checksumErrors}',
                          style: TextStyle(
                            fontSize: 11,
                            color: totalErr > 0
                                ? AppColors.warning
                                : colorScheme.onSurfaceVariant,
                            fontFeatures: _tabularFigures,
                          ),
                        ),
                      ],
                    ),
                    if (vdev.children.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Divider(
                        height: 1,
                        color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                      ),
                      const SizedBox(height: 8),
                      ...vdev.children.map((member) {
                        final memberColor =
                            _statusColor(member.status, colorScheme);
                        final memberErr = member.readErrors +
                            member.writeErrors +
                            member.checksumErrors;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Icon(
                                Icons.subdirectory_arrow_right_rounded,
                                size: 15,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  member.name.toUpperCase(),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                              if (member.size > 0) ...[
                                Text(
                                  FormatUtils.formatBytes(member.size),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colorScheme.onSurfaceVariant,
                                    fontFeatures: _tabularFigures,
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              if (memberErr > 0) ...[
                                Text(
                                  '$memberErr err',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.warning,
                                    fontFeatures: _tabularFigures,
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                              _StatusPill(
                                label: member.status,
                                color: memberColor,
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ratio = pool.usableSize > 0
        ? (pool.usableAllocated / pool.usableSize).clamp(0.0, 1.0)
        : 0.0;
    final usedPct = pool.usableSize > 0
        ? (pool.usableAllocated / pool.usableSize) * 100
        : null;
    final poolColor =
        pool.healthy ? AppColors.healthy : _statusColor(pool.status, colorScheme);
    final scrubErrCount = pool.scrubErrors ?? 0;

    return AppModalSheet(
      title: pool.name,
      subtitle: pool.topologySummary,
      icon: Icons.pie_chart_outline_rounded,
      actions: [
        _StatusPill(label: pool.status, color: poolColor),
      ],
      scrollable: true,
      footer: const _ReadOnlyNotice(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (pool.statusDetail != null && pool.statusDetail!.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      pool.statusDetail!,
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          const _SectionHeader(
            title: 'Capacity Breakdown',
            icon: Icons.data_usage_rounded,
          ),
          GlassCard(
            padding: const EdgeInsets.all(14),
            borderRadius: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: ratio,
                    backgroundColor: colorScheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation(
                      ratio >= 0.90
                          ? AppColors.critical
                          : (ratio >= 0.80
                              ? AppColors.warning
                              : colorScheme.primary),
                    ),
                    minHeight: 10,
                  ),
                ),
                const SizedBox(height: 10),
                _DetailRow(
                  label: 'Used (Usable)',
                  value:
                      '${FormatUtils.formatBytes(pool.usableAllocated)} (${FormatUtils.formatPercent(usedPct)})',
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Free (Usable)',
                  value: FormatUtils.formatBytes(pool.usableFree),
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Total Usable',
                  value: FormatUtils.formatBytes(pool.usableSize),
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Raw Pool Size',
                  value: FormatUtils.formatBytes(pool.size),
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Fragmentation',
                  value: pool.fragmentation != null
                      ? '${pool.fragmentation}%'
                      : FormatUtils.placeholder,
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Topology',
                  value: pool.topologySummary,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _SectionHeader(
            title: 'Scrub & Scan',
            icon: Icons.verified_user_outlined,
          ),
          GlassCard(
            padding: const EdgeInsets.all(14),
            borderRadius: 16,
            child: Column(
              children: [
                _DetailRow(
                  label: 'Last Function',
                  value: pool.scanFunction ?? FormatUtils.placeholder,
                ),
                _DetailRow(
                  label: 'Scrub State',
                  value: pool.scrubState ?? FormatUtils.placeholder,
                  trailing: pool.scrubState != null
                      ? _StatusPill(
                          label: pool.scrubState!,
                          color: _statusColor(pool.scrubState!, colorScheme),
                        )
                      : null,
                ),
                _DetailRow(
                  label: 'Progress',
                  value: pool.scanPercentage != null
                      ? FormatUtils.formatPercent(pool.scanPercentage)
                      : FormatUtils.placeholder,
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Scrub Errors',
                  value: pool.scrubErrors != null
                      ? '${pool.scrubErrors}'
                      : FormatUtils.placeholder,
                  tabular: true,
                  trailing: scrubErrCount > 0
                      ? const Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: AppColors.warning,
                        )
                      : null,
                ),
                _DetailRow(
                  label: 'Last Completed',
                  value: pool.lastScrub != null
                      ? FormatUtils.formatDateTime(pool.lastScrub!.toLocal())
                      : FormatUtils.placeholder,
                  tabular: true,
                ),
              ],
            ),
          ),
          _buildVdevSection(
            context,
            'Data VDEVs',
            Icons.dns_outlined,
            pool.vdevs,
          ),
          _buildVdevSection(
            context,
            'Cache VDEVs (L2ARC)',
            Icons.memory_rounded,
            pool.cacheVdevs,
          ),
          _buildVdevSection(
            context,
            'Log VDEVs (SLOG)',
            Icons.receipt_long_outlined,
            pool.logVdevs,
          ),
          _buildVdevSection(
            context,
            'Spare VDEVs',
            Icons.shield_outlined,
            pool.spareVdevs,
          ),
          if (pool.vdevs.isEmpty && pool.diskNames.isNotEmpty) ...[
            const SizedBox(height: 16),
            const _SectionHeader(
              title: 'Member Disks',
              icon: Icons.storage_rounded,
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: pool.diskNames.map((name) {
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    name.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

/// Strictly read-only Tier 2 detail sheet for a physical disk (TrueNAS 25.10.8 fields only).
class DiskDetailSheet extends StatelessWidget {
  final PhysicalDisk disk;

  const DiskDetailSheet({super.key, required this.disk});

  String _mediaSpeedLabel() {
    final isSsd = disk.type.toUpperCase() == 'SSD';
    if (isSsd || disk.rotationRate == 0) {
      return 'Solid State (SSD)';
    }
    if (disk.rotationRate != null && disk.rotationRate! > 0) {
      return '${disk.rotationRate} RPM';
    }
    return FormatUtils.placeholder;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isSsd = disk.type.toUpperCase() == 'SSD';
    final temp = disk.temperature;

    return AppModalSheet(
      title: disk.name.toUpperCase(),
      subtitle: disk.model,
      icon: isSsd ? Icons.flash_on_rounded : Icons.storage_rounded,
      actions: [
        _StatusPill(
          label: disk.type.toUpperCase(),
          color: isSsd ? AppColors.secondary : colorScheme.primary,
        ),
        if (temp != null) ...[
          const SizedBox(width: 6),
          _StatusPill(
            label: FormatUtils.formatTempC(temp),
            color: temp >= 50
                ? AppColors.critical
                : (temp >= 45 ? AppColors.warning : AppColors.healthy),
          ),
        ],
      ],
      scrollable: true,
      footer: const _ReadOnlyNotice(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHeader(
            title: 'Hardware Information',
            icon: Icons.info_outline_rounded,
          ),
          GlassCard(
            padding: const EdgeInsets.all(14),
            borderRadius: 16,
            child: Column(
              children: [
                _DetailRow(
                  label: 'Device Name',
                  value: disk.name.toUpperCase(),
                  selectable: true,
                ),
                _DetailRow(
                  label: 'Model',
                  value: disk.model,
                  selectable: true,
                ),
                _DetailRow(
                  label: 'Serial Number',
                  value: disk.serial ?? FormatUtils.placeholder,
                  selectable: disk.serial != null,
                ),
                _DetailRow(
                  label: 'Capacity',
                  value: FormatUtils.formatBytes(disk.size),
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Temperature',
                  value: FormatUtils.formatTempC(temp),
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Type',
                  value: disk.type.toUpperCase(),
                ),
                _DetailRow(
                  label: 'Media / Speed',
                  value: _mediaSpeedLabel(),
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Bus',
                  value: disk.bus ?? FormatUtils.placeholder,
                ),
                if (disk.subsystem != null)
                  _DetailRow(
                    label: 'Subsystem',
                    value: disk.subsystem!,
                  ),
                _DetailRow(
                  label: 'Enclosure Slot',
                  value: disk.enclosureSlot != null
                      ? 'Slot ${disk.enclosureSlot}'
                      : FormatUtils.placeholder,
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Pool Membership',
                  value: disk.poolName ?? 'Unassigned',
                  trailing: disk.poolName != null
                      ? _StatusPill(
                          label: disk.poolName!,
                          color: colorScheme.primary,
                        )
                      : null,
                ),
                if (disk.description != null)
                  _DetailRow(
                    label: 'Description',
                    value: disk.description!,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Strictly read-only Tier 2 detail sheet for a ZFS dataset.
class DatasetDetailSheet extends StatelessWidget {
  final ZfsDataset dataset;

  const DatasetDetailSheet({super.key, required this.dataset});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final total = dataset.used + dataset.available;
    final ratio = total > 0 ? (dataset.used / total).clamp(0.0, 1.0) : 0.0;

    return AppModalSheet(
      title: dataset.id,
      subtitle: 'Pool: ${dataset.pool} • ${dataset.type}',
      icon: dataset.id.contains('/')
          ? Icons.folder_outlined
          : Icons.folder_special_outlined,
      actions: [
        if (dataset.encrypted)
          Tooltip(
            message: 'Encrypted',
            child: _StatusPill(
              label: 'Encrypted',
              color: AppColors.warning,
            ),
          ),
      ],
      scrollable: true,
      footer: const _ReadOnlyNotice(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHeader(
            title: 'Space Allocation',
            icon: Icons.data_usage_rounded,
          ),
          GlassCard(
            padding: const EdgeInsets.all(14),
            borderRadius: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (total > 0) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: ratio,
                      backgroundColor: colorScheme.surfaceContainerHighest,
                      valueColor: AlwaysStoppedAnimation(colorScheme.primary),
                      minHeight: 8,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                _DetailRow(
                  label: 'Used',
                  value: FormatUtils.formatBytes(dataset.used),
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Available',
                  value: FormatUtils.formatBytes(dataset.available),
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Quota',
                  value: dataset.quota != null
                      ? FormatUtils.formatBytes(dataset.quota)
                      : 'None',
                  tabular: dataset.quota != null,
                ),
                _DetailRow(
                  label: 'Reservation',
                  value: dataset.reservation != null
                      ? FormatUtils.formatBytes(dataset.reservation)
                      : 'None',
                  tabular: dataset.reservation != null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const _SectionHeader(
            title: 'Dataset Properties',
            icon: Icons.tune_rounded,
          ),
          GlassCard(
            padding: const EdgeInsets.all(14),
            borderRadius: 16,
            child: Column(
              children: [
                _DetailRow(
                  label: 'Mountpoint',
                  value: dataset.mountpoint.isNotEmpty
                      ? dataset.mountpoint
                      : FormatUtils.placeholder,
                  selectable: dataset.mountpoint.isNotEmpty,
                ),
                _DetailRow(
                  label: 'Recordsize',
                  value: dataset.recordsize ?? FormatUtils.placeholder,
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Compression',
                  value: '${dataset.compression} (${dataset.compressRatio})',
                  tabular: true,
                ),
                _DetailRow(
                  label: 'Sync',
                  value: dataset.sync ?? FormatUtils.placeholder,
                ),
                _DetailRow(
                  label: 'Encryption',
                  value: dataset.encrypted ? 'Encrypted' : 'Unencrypted',
                  trailing: dataset.encrypted
                      ? const Tooltip(
                          message: 'Encrypted',
                          child: Icon(
                            Icons.lock_outline_rounded,
                            size: 16,
                            color: AppColors.warning,
                          ),
                        )
                      : null,
                ),
                _DetailRow(
                  label: 'Snapshots',
                  value: '${dataset.snapshotCount}',
                  tabular: true,
                ),
                if (dataset.comments != null && dataset.comments!.isNotEmpty)
                  _DetailRow(
                    label: 'Comments',
                    value: dataset.comments!,
                    selectable: true,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
