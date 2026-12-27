import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/landscape_mode_provider.dart';
import '../../../core/providers/navigation_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/format_utils.dart';
import '../../../core/widgets/frosted_app_bar.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/refresh_action_button.dart';
import '../../../core/widgets/responsive_two_column_grid.dart';
import '../../../core/widgets/state_views.dart';
import '../models/storage_models.dart';
import '../providers/storage_provider.dart';
import 'widgets/storage_detail_sheets.dart';

enum _DiskSortMode { name, temperature, size }

const _tabularFigures = [FontFeature.tabularFigures()];

/// Strictly READ-ONLY Storage & Datasets screen (no pool, dataset, or snapshot mutations).
class StorageScreen extends ConsumerStatefulWidget {
  const StorageScreen({super.key});

  @override
  ConsumerState<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends ConsumerState<StorageScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _diskSearchController = TextEditingController();
  final TextEditingController _datasetSearchController = TextEditingController();

  String _diskQuery = '';
  _DiskSortMode _diskSortMode = _DiskSortMode.name;
  String _datasetQuery = '';
  final Set<String> _collapsedDatasets = {};

  @override
  void initState() {
    super.initState();
    final initialIndex = ref.read(storageTabIndexProvider).clamp(0, 2);
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: initialIndex,
    );
    _tabController.addListener(_onTabChanged);
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    final currentProviderIndex = ref.read(storageTabIndexProvider);
    if (currentProviderIndex != _tabController.index) {
      ref.read(storageTabIndexProvider.notifier).state = _tabController.index;
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _diskSearchController.dispose();
    _datasetSearchController.dispose();
    super.dispose();
  }

  List<PhysicalDisk> _filterAndSortDisks(List<PhysicalDisk> disks) {
    final query = _diskQuery.trim().toLowerCase();
    final filtered = query.isEmpty
        ? List<PhysicalDisk>.of(disks)
        : disks.where((d) {
            return d.name.toLowerCase().contains(query) ||
                d.model.toLowerCase().contains(query) ||
                (d.serial?.toLowerCase().contains(query) ?? false);
          }).toList();

    filtered.sort((a, b) {
      switch (_diskSortMode) {
        case _DiskSortMode.name:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case _DiskSortMode.temperature:
          final ta = a.temperature;
          final tb = b.temperature;
          if (ta == null && tb == null) {
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          }
          if (ta == null) return 1;
          if (tb == null) return -1;
          return tb.compareTo(ta); // hottest first
        case _DiskSortMode.size:
          return b.size.compareTo(a.size); // largest first
      }
    });

    return filtered;
  }

  Set<String> _computeParentIds(List<ZfsDataset> datasets) {
    final parents = <String>{};
    final allIds = datasets.map((d) => d.id).toSet();
    for (final ds in datasets) {
      final slashIndex = ds.id.lastIndexOf('/');
      if (slashIndex > 0) {
        final parentId = ds.id.substring(0, slashIndex);
        if (allIds.contains(parentId)) {
          parents.add(parentId);
        }
      }
    }
    return parents;
  }

  bool _hasCollapsedAncestor(String id) {
    var slashIndex = id.lastIndexOf('/');
    while (slashIndex > 0) {
      final ancestor = id.substring(0, slashIndex);
      if (_collapsedDatasets.contains(ancestor)) return true;
      slashIndex = ancestor.lastIndexOf('/');
    }
    return false;
  }

  List<ZfsDataset> _filterDatasets(List<ZfsDataset> datasets) {
    final query = _datasetQuery.trim().toLowerCase();
    if (query.isNotEmpty) {
      return datasets.where((ds) {
        return ds.id.toLowerCase().contains(query) ||
            ds.name.toLowerCase().contains(query) ||
            ds.mountpoint.toLowerCase().contains(query) ||
            (ds.comments?.toLowerCase().contains(query) ?? false);
      }).toList();
    }
    return datasets.where((ds) => !_hasCollapsedAncestor(ds.id)).toList();
  }

  Widget _buildPoolCard(
    BuildContext context,
    ZfsPool pool,
    ColorScheme colorScheme,
  ) {
    final ratio = pool.usableSize > 0
        ? (pool.usableAllocated / pool.usableSize).clamp(0.0, 1.0)
        : 0.0;
    final usedPct = pool.usableSize > 0
        ? (pool.usableAllocated / pool.usableSize) * 100
        : null;

    return GlassCard(
      onTap: () => showPoolDetailSheet(context, pool),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.pie_chart, color: colorScheme.primary, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pool.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      pool.topologySummary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.primary,
                        fontFeatures: _tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: pool.healthy
                      ? AppColors.healthy.withValues(alpha: 0.15)
                      : AppColors.critical.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  pool.status,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: pool.healthy ? AppColors.healthy : AppColors.critical,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: ratio,
              backgroundColor: colorScheme.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation(
                ratio >= 0.90
                    ? AppColors.critical
                    : (ratio >= 0.80 ? AppColors.warning : colorScheme.primary),
              ),
              minHeight: 10,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                'Used: ${FormatUtils.formatBytes(pool.usableAllocated)} (${FormatUtils.formatPercent(usedPct)})',
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                  fontFeatures: _tabularFigures,
                ),
              ),
              Text(
                'Free: ${FormatUtils.formatBytes(pool.usableFree)}',
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                  fontFeatures: _tabularFigures,
                ),
              ),
              Text(
                'Usable: ${FormatUtils.formatBytes(pool.usableSize)}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                  fontFeatures: _tabularFigures,
                ),
              ),
            ],
          ),
          if (pool.diskNames.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: pool.diskNames.map((d) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    d,
                    style: TextStyle(
                      fontSize: 10,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
          if (pool.scanFunction != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Last scan: ${pool.scanFunction} (${FormatUtils.formatPercent(pool.scanPercentage ?? 100)})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                      fontFeatures: _tabularFigures,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDiskCard(
    BuildContext context,
    PhysicalDisk disk,
    ColorScheme colorScheme,
  ) {
    final isSsd = disk.type.toUpperCase() == 'SSD';
    final temp = disk.temperature;

    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () => showDiskDetailSheet(context, disk),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isSsd
                  ? AppColors.secondary.withValues(alpha: 0.15)
                  : colorScheme.primary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              isSsd ? Icons.flash_on : Icons.storage,
              color: isSsd ? AppColors.secondary : colorScheme.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        disk.name.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        disk.type.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: isSsd
                              ? AppColors.secondary
                              : colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${disk.model} • ${FormatUtils.formatBytes(disk.size)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant,
                    fontFeatures: _tabularFigures,
                  ),
                ),
                if (disk.poolName != null && disk.poolName!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Pool: ${disk.poolName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (temp != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: temp >= 50
                    ? AppColors.critical.withValues(alpha: 0.15)
                    : (temp >= 45
                        ? AppColors.warning.withValues(alpha: 0.15)
                        : AppColors.healthy.withValues(alpha: 0.15)),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                FormatUtils.formatTempC(temp),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: temp >= 50
                      ? AppColors.critical
                      : (temp >= 45 ? AppColors.warning : AppColors.healthy),
                  fontFeatures: _tabularFigures,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDatasetCard(
    BuildContext context,
    ZfsDataset ds, {
    required bool isParent,
    required bool isCollapsed,
    required bool isSearching,
    required ColorScheme colorScheme,
  }) {
    final depth = isSearching ? 0 : (ds.id.split('/').length - 1);
    final leftIndent = (depth * 14.0).clamp(0.0, 48.0);

    return Padding(
      padding: EdgeInsets.only(left: leftIndent),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        borderRadius: 16,
        onTap: () => showDatasetDetailSheet(context, ds),
        child: Row(
          children: [
            if (isParent && !isSearching)
              SizedBox(
                width: 28,
                height: 28,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: isCollapsed ? 'Expand dataset' : 'Collapse dataset',
                  icon: Icon(
                    isCollapsed
                        ? Icons.chevron_right_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () {
                    setState(() {
                      if (isCollapsed) {
                        _collapsedDatasets.remove(ds.id);
                      } else {
                        _collapsedDatasets.add(ds.id);
                      }
                    });
                  },
                ),
              )
            else
              const SizedBox(width: 4),
            Icon(
              ds.id.contains('/')
                  ? Icons.folder_outlined
                  : Icons.folder_special_outlined,
              size: 18,
              color: !ds.id.contains('/')
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ds.id,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Used: ${FormatUtils.formatBytes(ds.used)} • Free: ${FormatUtils.formatBytes(ds.available)} • ${ds.compression} (${ds.compressRatio})',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                      fontFeatures: _tabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            if (ds.snapshotCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${ds.snapshotCount}',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: colorScheme.onSurfaceVariant,
                    fontFeatures: _tabularFigures,
                  ),
                ),
              ),
            ],
            if (ds.encrypted) ...[
              const SizedBox(width: 6),
              const Tooltip(
                message: 'Encrypted',
                child: Icon(
                  Icons.lock_outline_rounded,
                  size: 16,
                  color: AppColors.warning,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDiskSearchSortBar(ColorScheme colorScheme) {
    final sortOptions = <(_DiskSortMode, String)>[
      (_DiskSortMode.name, 'Name'),
      (_DiskSortMode.temperature, 'Temp'),
      (_DiskSortMode.size, 'Size'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _diskSearchController,
          onChanged: (val) => setState(() => _diskQuery = val),
          decoration: InputDecoration(
            hintText: 'Filter by name, model, or serial...',
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _diskQuery.isNotEmpty
                ? IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      _diskSearchController.clear();
                      setState(() => _diskQuery = '');
                    },
                  )
                : null,
            filled: true,
            fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            isDense: true,
          ),
          style: const TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Text(
                'Sort:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 8),
              ...sortOptions.map((entry) {
                final selected = _diskSortMode == entry.$1;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(entry.$2, style: const TextStyle(fontSize: 12)),
                    selected: selected,
                    onSelected: (_) => setState(() => _diskSortMode = entry.$1),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDatasetSearchBar(
    List<ZfsDataset> datasets,
    Set<String> parentIds,
    ColorScheme colorScheme,
  ) {
    final allCollapsed =
        parentIds.isNotEmpty && _collapsedDatasets.length >= parentIds.length;

    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _datasetSearchController,
            onChanged: (val) => setState(() => _datasetQuery = val),
            decoration: InputDecoration(
              hintText: 'Search datasets or mountpoints...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _datasetQuery.isNotEmpty
                  ? IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _datasetSearchController.clear();
                        setState(() => _datasetQuery = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor:
                  colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              isDense: true,
            ),
            style: const TextStyle(fontSize: 13),
          ),
        ),
        if (parentIds.isNotEmpty && _datasetQuery.trim().isEmpty) ...[
          const SizedBox(width: 8),
          IconButton(
            tooltip: allCollapsed ? 'Expand all' : 'Collapse all',
            icon: Icon(
              allCollapsed
                  ? Icons.unfold_more_rounded
                  : Icons.unfold_less_rounded,
              color: colorScheme.onSurfaceVariant,
            ),
            onPressed: () {
              setState(() {
                if (allCollapsed) {
                  _collapsedDatasets.clear();
                } else {
                  _collapsedDatasets
                    ..clear()
                    ..addAll(parentIds);
                }
              });
            },
          ),
        ],
      ],
    );
  }

  Widget _buildEmptyScrollable({
    required EdgeInsets padding,
    required Widget child,
  }) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      children: [
        const SizedBox(height: 36),
        child,
      ],
    );
  }

  Widget _buildPoolsTab({
    required StorageState data,
    required bool isLandscape,
    required EdgeInsets listPadding,
    required double refreshOffset,
    required ColorScheme colorScheme,
    required Future<void> Function() onRefresh,
  }) {
    if (data.pools.isEmpty) {
      return RefreshIndicator(
        edgeOffset: refreshOffset,
        onRefresh: onRefresh,
        child: _buildEmptyScrollable(
          padding: listPadding,
          child: const AppEmptyState(
            icon: Icons.pie_chart_outline_rounded,
            title: 'No ZFS pools found',
            subtitle: 'Pools reported by TrueNAS will appear here.',
          ),
        ),
      );
    }

    return RefreshIndicator(
      edgeOffset: refreshOffset,
      onRefresh: onRefresh,
      child: isLandscape && data.pools.length > 1
          ? UniformTwoColumnGrid(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: listPadding,
              itemCount: data.pools.length,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              itemBuilder: (context, index) =>
                  _buildPoolCard(context, data.pools[index], colorScheme),
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: listPadding,
              itemCount: data.pools.length,
              separatorBuilder: (_, _) => const SizedBox(height: 14),
              itemBuilder: (context, index) =>
                  _buildPoolCard(context, data.pools[index], colorScheme),
            ),
    );
  }

  Widget _buildDisksTab({
    required StorageState data,
    required bool isLandscape,
    required double topPadding,
    required double bottomPadding,
    required double refreshOffset,
    required ColorScheme colorScheme,
    required Future<void> Function() onRefresh,
  }) {
    if (data.disks.isEmpty) {
      return RefreshIndicator(
        edgeOffset: refreshOffset,
        onRefresh: onRefresh,
        child: _buildEmptyScrollable(
          padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
          child: const AppEmptyState(
            icon: Icons.storage_rounded,
            title: 'No physical disks detected',
            subtitle: 'Drives reported by TrueNAS will appear here.',
          ),
        ),
      );
    }

    final disks = _filterAndSortDisks(data.disks);
    final rowCount = isLandscape ? (disks.length + 1) ~/ 2 : disks.length;

    return RefreshIndicator(
      edgeOffset: refreshOffset,
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, topPadding, 16, 12),
            sliver: SliverToBoxAdapter(
              child: _buildDiskSearchSortBar(colorScheme),
            ),
          ),
          if (disks.isEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 24, 16, bottomPadding),
              sliver: SliverToBoxAdapter(
                child: AppEmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No matching disks',
                  subtitle: 'Try a different name, model, or serial filter.',
                  actionLabel: 'Clear search',
                  actionIcon: Icons.clear_rounded,
                  onAction: () {
                    _diskSearchController.clear();
                    setState(() => _diskQuery = '');
                  },
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPadding),
              sliver: SliverList.separated(
                itemCount: rowCount,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, rowIndex) {
                  if (!isLandscape) {
                    return _buildDiskCard(
                      context,
                      disks[rowIndex],
                      colorScheme,
                    );
                  }
                  final leftIndex = rowIndex * 2;
                  final rightIndex = leftIndex + 1;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _buildDiskCard(
                          context,
                          disks[leftIndex],
                          colorScheme,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: rightIndex < disks.length
                            ? _buildDiskCard(
                                context,
                                disks[rightIndex],
                                colorScheme,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDatasetsTab({
    required StorageState data,
    required double topPadding,
    required double bottomPadding,
    required double refreshOffset,
    required ColorScheme colorScheme,
    required Future<void> Function() onRefresh,
  }) {
    if (data.datasets.isEmpty) {
      return RefreshIndicator(
        edgeOffset: refreshOffset,
        onRefresh: onRefresh,
        child: _buildEmptyScrollable(
          padding: EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding),
          child: const AppEmptyState(
            icon: Icons.folder_outlined,
            title: 'No datasets available',
            subtitle: 'ZFS datasets reported by TrueNAS will appear here.',
          ),
        ),
      );
    }

    final parentIds = _computeParentIds(data.datasets);
    final isSearching = _datasetQuery.trim().isNotEmpty;
    final visible = _filterDatasets(data.datasets);

    return RefreshIndicator(
      edgeOffset: refreshOffset,
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, topPadding, 16, 12),
            sliver: SliverToBoxAdapter(
              child: _buildDatasetSearchBar(
                data.datasets,
                parentIds,
                colorScheme,
              ),
            ),
          ),
          if (visible.isEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 24, 16, bottomPadding),
              sliver: SliverToBoxAdapter(
                child: AppEmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No matching datasets',
                  subtitle: 'Try a different dataset name or mountpoint.',
                  actionLabel: 'Clear search',
                  actionIcon: Icons.clear_rounded,
                  onAction: () {
                    _datasetSearchController.clear();
                    setState(() => _datasetQuery = '');
                  },
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPadding),
              sliver: SliverList.separated(
                itemCount: visible.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final ds = visible[index];
                  return _buildDatasetCard(
                    context,
                    ds,
                    isParent: parentIds.contains(ds.id),
                    isCollapsed: _collapsedDatasets.contains(ds.id),
                    isSearching: isSearching,
                    colorScheme: colorScheme,
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(storageTabIndexProvider, (_, next) {
      final target = next.clamp(0, 2);
      if (_tabController.index != target) {
        _tabController.animateTo(target);
      }
    });

    final storageState = ref.watch(storageProvider);
    final isLandscapeLocked = ref.watch(landscapeModeProvider);
    final isLandscape = isLandscapeLocked ||
        MediaQuery.of(context).orientation == Orientation.landscape;
    final colorScheme = Theme.of(context).colorScheme;
    final appBarBottomHeight = MediaQuery.of(context).padding.top +
        kToolbarHeight +
        kTextTabBarHeight;
    final topPadding = appBarBottomHeight + 12;
    final bottomPadding = isLandscape ? 24.0 : 96.0;
    final listPadding = EdgeInsets.fromLTRB(16, topPadding, 16, bottomPadding);

    Future<void> onRefresh() =>
        ref.read(storageProvider.notifier).fetchStorage();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: FrostedAppBar(
        title: const Text('Storage & Datasets'),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: colorScheme.primary,
          labelColor: colorScheme.primary,
          unselectedLabelColor: colorScheme.onSurfaceVariant,
          tabs: const [
            Tab(text: 'Pools & VDEVs'),
            Tab(text: 'Physical Disks'),
            Tab(text: 'Datasets Tree'),
          ],
        ),
        actions: [
          RefreshActionButton(onRefresh: onRefresh),
        ],
      ),
      body: storageState.when(
        loading: () => SkeletonList(
          itemCount: 4,
          linesPerCard: 3,
          padding: listPadding,
        ),
        error: (err, _) => AppErrorState(
          title: 'Failed to load storage',
          message: err.toString(),
          onRetry: onRefresh,
          padding: EdgeInsets.fromLTRB(24, topPadding, 24, bottomPadding),
        ),
        data: (data) {
          return TabBarView(
            controller: _tabController,
            children: [
              _buildPoolsTab(
                data: data,
                isLandscape: isLandscape,
                listPadding: listPadding,
                refreshOffset: appBarBottomHeight,
                colorScheme: colorScheme,
                onRefresh: onRefresh,
              ),
              _buildDisksTab(
                data: data,
                isLandscape: isLandscape,
                topPadding: topPadding,
                bottomPadding: bottomPadding,
                refreshOffset: appBarBottomHeight,
                colorScheme: colorScheme,
                onRefresh: onRefresh,
              ),
              _buildDatasetsTab(
                data: data,
                topPadding: topPadding,
                bottomPadding: bottomPadding,
                refreshOffset: appBarBottomHeight,
                colorScheme: colorScheme,
                onRefresh: onRefresh,
              ),
            ],
          );
        },
      ),
    );
  }
}
