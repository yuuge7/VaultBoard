import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/storage.dart';
import '../data/updater.dart';
import 'providers.dart';

enum UpdateStage { idle, checking, upToDate, available, downloading, ready }

class UpdateState {
  final UpdateStage stage;
  final AvailableUpdate? update;

  /// False when the update has to be installed by hand or a package manager.
  final bool installable;
  final double progress;
  final String? error;
  final bool automatic;

  const UpdateState({
    this.stage = UpdateStage.idle,
    this.update,
    this.installable = false,
    this.progress = 0,
    this.error,
    required this.automatic,
  });

  /// [error] is dropped unless given, so it never outlives the next step.
  UpdateState copyWith({
    UpdateStage? stage,
    AvailableUpdate? update,
    bool? installable,
    double? progress,
    String? error,
    bool? automatic,
  }) => UpdateState(
    stage: stage ?? this.stage,
    update: update ?? this.update,
    installable: installable ?? this.installable,
    progress: progress ?? this.progress,
    error: error,
    automatic: automatic ?? this.automatic,
  );
}

class UpdateNotifier extends StateNotifier<UpdateState> {
  final UpdateService _service;
  final Ref _ref;
  Directory? _downloaded;

  UpdateNotifier(this._service, this._ref)
    : super(UpdateState(automatic: VaultStorage.loadAutomaticUpdateCheck())) {
    if (_service.current != null && state.automatic) check(quiet: true);
  }

  void setAutomatic(bool value) {
    state = state.copyWith(automatic: value, error: state.error);
    VaultStorage.saveAutomaticUpdateCheck(value).ignore();
  }

  /// [quiet] checks say nothing when they fail: being offline is normal.
  Future<void> check({bool quiet = false}) async {
    if (state.stage != UpdateStage.idle &&
        state.stage != UpdateStage.upToDate) {
      return;
    }
    state = state.copyWith(stage: UpdateStage.checking);
    try {
      final update = await _service.check();
      final installable = update != null && await _service.canInstall();
      if (!mounted) return;
      state = state.copyWith(
        stage: update == null ? UpdateStage.upToDate : UpdateStage.available,
        update: update,
        installable: installable,
      );
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        stage: UpdateStage.idle,
        error: quiet
            ? null
            : 'Could not check for updates. Check your connection and try '
                  'again.',
      );
    }
  }

  Future<void> download() async {
    final update = state.update;
    if (state.stage != UpdateStage.available || update == null) return;
    state = state.copyWith(stage: UpdateStage.downloading, progress: 0);
    try {
      _downloaded = await _service.download(
        update,
        onProgress: (progress) {
          // Whole percents only, to avoid a rebuild for every packet.
          if (mounted && progress - state.progress >= 0.01) {
            state = state.copyWith(progress: progress);
          }
        },
      );
      if (mounted) state = state.copyWith(stage: UpdateStage.ready);
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        stage: UpdateStage.available,
        error: 'Could not download the update. Please try again.',
      );
    }
  }

  /// Saves everything, hands over to the new version and exits.
  Future<void> restart() async {
    final downloaded = _downloaded;
    if (state.stage != UpdateStage.ready || downloaded == null) return;
    try {
      // An earlier save may have failed, so do not rely on what is on disk.
      await VaultStorage.saveBoards(_ref.read(boardsProvider));
      await _service.startInstaller(downloaded);
    } catch (_) {
      if (!mounted) return;
      state = state.copyWith(
        error: 'Could not start the update. Your boards are unchanged.',
      );
      return;
    }
    try {
      await VaultStorage.close();
    } finally {
      exit(0);
    }
  }
}

final updateServiceProvider = Provider<UpdateService>((_) => UpdateService());

final updateProvider = StateNotifierProvider<UpdateNotifier, UpdateState>(
  (ref) => UpdateNotifier(ref.read(updateServiceProvider), ref),
);
