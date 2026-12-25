import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:sshub/core/logging/app_log.dart';
import 'package:sshub/features/ssh/data/datasources/reachability_checker.dart';
import 'package:sshub/features/ssh/domain/entities/ssh_server.dart';
import 'package:sshub/features/ssh/domain/repositories/ssh_repository.dart';

part 'server_list_state.dart';
part 'server_list_event.dart';

class ServerListBloc extends Bloc<ServerListEvent, ServerListState> {
  final SshRepository _repository;
  final ReachabilityChecker _checker;

  ServerListBloc(
    this._repository, {
    this._checker = const ReachabilityChecker(),
  }) : super(const ServerListState()) {
    // Persist edits, timestamps and hardware snapshots in order so an older
    // snapshot can never write back a previous host or credential.
    on<ServerListEvent>((event, emit) async {
      switch (event) {
        case ServerReachabilityRequested():
          return;
        case ServerListLoaded():
          await _onLoaded(event, emit);
        case ServerAdded():
          await _onAdded(event, emit);
        case ServerUpdated():
          await _onUpdated(event, emit);
        case ServerDeleted():
          await _onDeleted(event, emit);
        case ServerConnected():
          await _onConnected(event, emit);
        case ServerProfileReceived():
          final current = state.servers
              .where(
                (s) =>
                    s.id == event.source.id &&
                    s.host == event.source.host &&
                    s.port == event.source.port,
              )
              .firstOrNull;
          if (current != null && current.profile != event.profile) {
            await _onUpdated(
              ServerUpdated(current.copyWith(profile: event.profile)),
              emit,
            );
          }
      }
    }, transformer: (events, mapper) => events.asyncExpand(mapper));
    on<ServerReachabilityRequested>(_onReachabilityRequested);
  }

  Future<void> _onReachabilityRequested(
    ServerReachabilityRequested event,
    Emitter<ServerListState> emit,
  ) async {
    final initial = state;
    final servers = initial.servers
        .where(
          (s) =>
              (event.ids?.contains(s.id) ?? true) &&
              initial.reachability[s.id] != Reachability.checking,
        )
        .iterator;
    final checking = {...state.reachability};
    for (final s in state.servers) {
      if (event.ids?.contains(s.id) ?? true) {
        checking[s.id] = Reachability.checking;
      }
    }
    emit(state.copyWith(reachability: checking));
    Future<void> worker() async {
      while (!emit.isDone && servers.moveNext()) {
        final s = servers.current;
        final timer = Stopwatch()..start();
        final ok = await _checker.isReachable(s.host, s.port);
        timer.stop();
        if (emit.isDone ||
            !state.servers.any(
              (v) => v.id == s.id && v.host == s.host && v.port == s.port,
            )) {
          continue;
        }
        final latency = {...state.latency}..remove(s.id);
        if (ok) latency[s.id] = timer.elapsedMilliseconds;
        emit(
          state.copyWith(
            latency: latency,
            reachability: {
              ...state.reachability,
              s.id: ok ? Reachability.online : Reachability.offline,
            },
          ),
        );
      }
    }

    await Future.wait(List.generate(8, (_) => worker()));
  }

  Future<void> _onLoaded(
    ServerListLoaded event,
    Emitter<ServerListState> emit,
  ) async {
    emit(state.copyWith(status: ServerListStatus.loading));
    try {
      final servers = await _repository.getServers();
      emit(state.copyWith(status: ServerListStatus.success, servers: servers));
    } catch (e) {
      emit(state.copyWith(status: ServerListStatus.failure));
    }
  }

  Future<void> _onAdded(
    ServerAdded event,
    Emitter<ServerListState> emit,
  ) async {
    try {
      await _repository.addServer(event.server);
      emit(state.copyWith(servers: [...state.servers, event.server]));
      add(ServerReachabilityRequested({event.server.id}));
    } catch (e) {
      emit(state.copyWith(errorMessage: "Could not add server"));
    }
  }

  Future<void> _onUpdated(
    ServerUpdated event,
    Emitter<ServerListState> emit,
  ) async {
    try {
      final before = state.servers
          .where((s) => s.id == event.server.id)
          .firstOrNull;
      if (before == null) return;
      final moved =
          before.host != event.server.host || before.port != event.server.port;
      final updated = moved
          ? event.server
          : event.server.copyWith(
              profile: event.server.profile ?? before.profile,
              lastConnectedAt: before.lastConnectedAt,
            );
      await _repository.updateServer(updated);
      emit(
        state.copyWith(
          servers: [
            for (final s in state.servers)
              if (s.id == event.server.id) updated else s,
          ],
          reachability: moved
              ? ({...state.reachability}..remove(updated.id))
              : null,
          latency: moved ? ({...state.latency}..remove(updated.id)) : null,
        ),
      );
      if (moved) add(ServerReachabilityRequested({updated.id}));
    } catch (e) {
      emit(state.copyWith(errorMessage: "Could not update server"));
    }
  }

  Future<void> _onConnected(
    ServerConnected event,
    Emitter<ServerListState> emit,
  ) async {
    final current = state.servers.where((s) => s.id == event.id).firstOrNull;
    if (current == null) return;
    final stamped = current.copyWith(lastConnectedAt: DateTime.now());
    try {
      await _repository.updateServer(stamped);
      emit(
        state.copyWith(
          servers: [
            for (final s in state.servers)
              if (s.id == event.id) stamped else s,
          ],
        ),
      );
    } catch (e) {
      // A missing timestamp is not worth telling the user about.
      appLog("Could not stamp connect time", e);
    }
  }

  Future<void> _onDeleted(
    ServerDeleted event,
    Emitter<ServerListState> emit,
  ) async {
    try {
      await _repository.deleteServer(event.id);
      final reachability = {...state.reachability}..remove(event.id);
      emit(
        state.copyWith(
          servers: state.servers.where((s) => s.id != event.id).toList(),
          latency: {...state.latency}..remove(event.id),
          reachability: reachability,
        ),
      );
    } catch (e) {
      emit(state.copyWith(errorMessage: "Could not delete server"));
    }
  }
}
