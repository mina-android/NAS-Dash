import 'package:flutter_riverpod/legacy.dart';

/// Top-level app shell tab index:
/// 0 = Dashboard, 1 = Storage, 2 = Apps, 3 = Settings.
final appTabIndexProvider = StateProvider<int>((ref) => 0);

/// Sub-tab index within StorageScreen:
/// 0 = Pools, 1 = Disks, 2 = Datasets.
final storageTabIndexProvider = StateProvider<int>((ref) => 0);
