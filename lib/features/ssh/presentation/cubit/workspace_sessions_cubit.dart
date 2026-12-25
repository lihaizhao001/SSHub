import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:sshub/features/settings/presentation/cubit/settings_cubit.dart';
import 'package:sshub/features/sftp/domain/entities/remote_file.dart';
import 'package:sshub/features/sftp/domain/usecases/open_sftp_session.dart';
import 'package:sshub/features/sftp/presentation/cubit/file_viewer_cubit.dart';
import 'package:sshub/features/sftp/presentation/cubit/sftp_cubit.dart';
import 'package:sshub/features/ssh/domain/entities/ssh_server.dart';
import 'package:sshub/features/ssh/domain/usecases/connect_to_server.dart';
import 'package:sshub/features/ssh/presentation/cubit/terminal_cubit.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_session.dart';

part 'workspace_sessions_state.dart';

// Owns every open tab, terminal or file browser. Sessions are created here
// rather than by a route so they survive tab switches and popping back to Home;
// that also makes closing them this cubit's job.
class WorkspaceSessionsCubit extends Cubit<WorkspaceSessionsState> {
  final ConnectToServer _connectToServer;
  final OpenSftpSession _openSftpSession;
  final SettingsCubit _settings;

  WorkspaceSessionsCubit(
    this._connectToServer,
    this._openSftpSession,
    this._settings,
  ) : super(const WorkspaceSessionsState());

  // Each session is a live connection with its own keepalive, so the tab count
  // is capped rather than left unbounded.
  static const maxSessions = 10;

  bool get isFull => state.sessions.length >= maxSessions;

  // Opens a terminal tab. [focusExisting] reuses an open terminal for the same
  // server, which is what tapping the server in the list means; the "+" button
  // passes false to stack a second one on purpose.
  void openTerminal(SshServer server, {bool focusExisting = true}) {
    if (focusExisting && _focus(server, WorkspaceKind.terminal)) {
      return;
    }
    if (isFull) return;
    final scrollback = _settings.state.settings.terminalScrollback;
    _add(
      TerminalWorkspaceSession(
        TerminalCubit(_connectToServer, server, scrollback: scrollback),
        () => SftpCubit(_openSftpSession, server, _settings),
      ),
    );
  }

  // Nested shells and the inline editor belong to the server tab.
  void _changed() => emit(state.copyWith(revision: state.revision + 1));
  void addShell(TerminalWorkspaceSession owner) {
    if (owner.shells.length >= maxSessions) return;
    owner.shells.add(
      ShellTab(
        owner.nextNumber++,
        TerminalCubit(
          _connectToServer,
          owner.server,
          scrollback: _settings.state.settings.terminalScrollback,
        ),
      ),
    );
    selectShell(owner, owner.shells.last);
  }

  void selectShell(TerminalWorkspaceSession owner, ShellTab tab) {
    final i = owner.shells.indexOf(tab);
    if (i < 0) return;
    owner.selectedShell = i;
    _changed();
  }

  void closeShell(TerminalWorkspaceSession owner, ShellTab tab) {
    final i = owner.shells.indexOf(tab);
    if (i < 0 || owner.shells.length == 1) return;
    owner.shells.removeAt(i).close();
    if (i < owner.selectedShell || owner.selectedShell == owner.shells.length) {
      owner.selectedShell--;
    }
    _changed();
  }

  void setEditor(TerminalWorkspaceSession owner, RemoteFile? file) {
    if (!state.sessions.contains(owner)) return;
    final source = owner.openedFiles?.session;
    if (file != null && source == null) return;
    owner.editor?.close();
    owner.editor = file == null
        ? null
        : FileViewerCubit(
            source!,
            file,
            maxBytes: _settings.state.settings.fileViewerMaxMb * 1024 * 1024,
          );
    _changed();
  }

  void toggleSplit(TerminalWorkspaceSession session) {
    final old = session.split;
    if (old == null) {
      session.current.split = TerminalCubit(
        _connectToServer,
        session.server,
        scrollback: _settings.state.settings.terminalScrollback,
      );
    } else {
      session.current.split = null;
      old.close();
    }
    _changed();
  }

  SftpCubit? _browser(WorkspaceSession session) => switch (session) {
    TerminalWorkspaceSession() => session.openedFiles,
    FileWorkspaceSession() => session.cubit,
    _ => null,
  };

  // Opens a file browser tab, focusing an open one for the same server first.
  void openFiles(SshServer server, {bool focusExisting = true}) {
    if (focusExisting && _focus(server, WorkspaceKind.files)) return;
    if (isFull) return;
    _add(FileWorkspaceSession(SftpCubit(_openSftpSession, server, _settings)));
  }

  // Opens a file from [source]'s browser as its own tab, borrowing that
  // connection. Reopening the same file focuses the existing tab.
  void openFileViewer(RemoteFile file, SftpCubit source) {
    final existing = state.sessions.indexWhere(
      (s) =>
          s is FileViewerWorkspaceSession &&
          s.source == source &&
          s.file.path == file.path,
    );
    if (existing != -1) {
      setActive(existing);
      return;
    }
    if (isFull) return;
    final session = source.session;
    if (session == null) return;
    final maxBytes = _settings.state.settings.fileViewerMaxMb * 1024 * 1024;
    _add(
      FileViewerWorkspaceSession(
        FileViewerCubit(session, file, maxBytes: maxBytes),
        source,
        file,
      ),
    );
  }

  bool _focus(SshServer server, WorkspaceKind kind) {
    final index = state.sessions.indexWhere(
      (s) => s.kind == kind && s.server.id == server.id,
    );
    if (index == -1) return false;
    setActive(index);
    return true;
  }

  void _add(WorkspaceSession session) => emit(
    WorkspaceSessionsState(
      sessions: [...state.sessions, session],
      activeIndex: state.sessions.length,
    ),
  );

  void setActive(int index) {
    if (index < 0 || index >= state.sessions.length) return;
    emit(state.copyWith(activeIndex: index));
  }

  void closeSession(int index) {
    if (index < 0 || index >= state.sessions.length) return;
    final target = state.sessions[index];
    // Closing a browser also closes the file viewers that borrowed it.
    final toClose = <WorkspaceSession>{target};
    final owner = _browser(target);
    if (owner != null) {
      for (final s in state.sessions) {
        if (s is FileViewerWorkspaceSession && s.source == owner) {
          toClose.add(s);
        }
      }
    }
    for (final s in toClose) {
      s.close();
    }
    final remaining = [
      for (final s in state.sessions)
        if (!toClose.contains(s)) s,
    ];
    if (remaining.isEmpty) {
      emit(const WorkspaceSessionsState());
      return;
    }
    // Keep the active tab if it survived; otherwise land near the closed one.
    final activeSession = state.active;
    final active = activeSession != null && remaining.contains(activeSession)
        ? remaining.indexOf(activeSession)
        : (index < remaining.length ? index : remaining.length - 1);
    emit(WorkspaceSessionsState(sessions: remaining, activeIndex: active));
  }

  // Closes every session except the one at [keepIndex], which becomes active.
  void closeOthers(int keepIndex) {
    if (keepIndex < 0 || keepIndex >= state.sessions.length) return;
    final kept = state.sessions[keepIndex];
    // A kept file viewer still needs the browser it borrowed.
    final keep = <WorkspaceSession>{kept};
    if (kept is FileViewerWorkspaceSession) {
      for (final s in state.sessions) {
        if (_browser(s) == kept.source) keep.add(s);
      }
    }
    for (final session in state.sessions) {
      if (!keep.contains(session)) session.close();
    }
    final remaining = [
      for (final s in state.sessions)
        if (keep.contains(s)) s,
    ];
    emit(
      WorkspaceSessionsState(
        sessions: remaining,
        activeIndex: remaining.indexOf(kept),
      ),
    );
  }

  // Closes everything. The empty state pops the workspace back to Home.
  void closeAll() {
    for (final session in state.sessions) {
      session.close();
    }
    emit(const WorkspaceSessionsState());
  }

  void next() {
    if (state.sessions.length < 2) return;
    setActive((state.activeIndex + 1) % state.sessions.length);
  }

  void previous() {
    if (state.sessions.length < 2) return;
    final length = state.sessions.length;
    setActive((state.activeIndex - 1 + length) % length);
  }

  @override
  Future<void> close() async {
    for (final session in state.sessions) {
      await session.close();
    }
    return super.close();
  }
}
