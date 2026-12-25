part of 'workspace_sessions_cubit.dart';

class WorkspaceSessionsState extends Equatable {
  final List<WorkspaceSession> sessions;
  final int activeIndex;
  final int revision;

  const WorkspaceSessionsState({
    this.sessions = const [],
    this.activeIndex = 0,
    this.revision = 0,
  });

  bool get isEmpty => sessions.isEmpty;

  WorkspaceSession? get active =>
      activeIndex >= 0 && activeIndex < sessions.length
      ? sessions[activeIndex]
      : null;

  WorkspaceSessionsState copyWith({
    List<WorkspaceSession>? sessions,
    int? activeIndex,
    int? revision,
  }) => WorkspaceSessionsState(
    revision: revision ?? this.revision,
    sessions: sessions ?? this.sessions,
    activeIndex: activeIndex ?? this.activeIndex,
  );

  @override
  List<Object?> get props => [sessions, activeIndex, revision];
}
