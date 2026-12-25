import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sshub/core/auth/reveal_guard.dart';
import 'package:sshub/core/platform/system_bell.dart';
import 'package:sshub/core/security/secure_platform.dart';
import 'package:sshub/core/shortcuts/app_shortcuts.dart';
import 'package:sshub/core/shortcuts/shortcut_actions.dart';
import 'package:sshub/core/theme/app_theme.dart';
import 'package:sshub/core/theme/terminal_schemes.dart';
import 'package:sshub/core/widgets/app_menu.dart';
import 'package:sshub/core/widgets/app_snack_bar.dart';
import 'package:sshub/core/widgets/blurred_bottom_sheet.dart';
import 'package:sshub/features/settings/presentation/cubit/settings_cubit.dart';
import 'package:sshub/features/snippets/domain/entities/snippet.dart';
import 'package:sshub/features/snippets/domain/snippet_placeholders.dart';
import 'package:sshub/features/snippets/presentation/widgets/snippet_picker_sheet.dart';
import 'package:sshub/features/snippets/presentation/widgets/snippet_prompt_dialog.dart';
import 'package:sshub/features/ssh/domain/repositories/ssh_connection_repository.dart';
import 'package:sshub/features/ssh/presentation/bloc/server_list_bloc.dart';
import 'package:sshub/features/ssh/presentation/cubit/terminal_cubit.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_layout.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_session.dart';
import 'package:sshub/features/ssh/presentation/cubit/workspace_sessions_cubit.dart';
import 'package:sshub/features/ssh/presentation/widgets/server_picker_sheet.dart';
import 'package:sshub/features/ssh/presentation/widgets/terminal_key_bar.dart';
import 'package:sshub/features/ssh/presentation/widgets/terminal_search.dart';
import 'package:sshub/features/ssh/presentation/widgets/workspace_tab_bar.dart';
import 'package:sshub/features/workflows/domain/entities/workflow.dart';
import 'package:sshub/features/workflows/presentation/widgets/workflow_picker_sheet.dart';
import 'package:sshub/features/workflows/presentation/workflow_runner.dart';
import 'package:xterm/xterm.dart' hide TerminalState;

// One tab's body. The session owns the terminal and its scrollback, so this
// widget only renders it and handles view-level concerns like search.
class TerminalSessionView extends StatefulWidget {
  final TerminalCubit session;
  final bool isActive;
  final VoidCallback onCommandPalette;
  const TerminalSessionView({
    super.key,
    required this.session,
    required this.isActive,
    required this.onCommandPalette,
  });

  @override
  State<TerminalSessionView> createState() => TerminalSessionViewState();
}

class TerminalSessionViewState extends State<TerminalSessionView> {
  // How long the visual bell flash stays lit, and how long the selection must
  // settle before copy-on-select fires.
  static const _bellFlashDuration = Duration(milliseconds: 120);
  static const _copyDebounce = Duration(milliseconds: 150);

  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _terminalFocus = FocusNode();
  late final TerminalSearchController _search = TerminalSearchController(
    _terminal,
  );
  bool _searchOpen = false;
  // Scrollback is only worth showing after a session actually produced any.
  bool _everConnected = false;

  // Copy-on-select fires after the selection stops changing, not every drag
  // frame. The bell flash clears itself shortly after it lights up.
  Timer? _copyTimer;
  Timer? _bellTimer;
  // A notifier so a ringing bell repaints only the flash overlay, not the whole
  // terminal subtree.
  final _bellFlash = ValueNotifier(false);
  // Search and select-all set the selection in code; those must not auto-copy.
  bool _suppressAutoCopy = false;

  late final WorkflowRunner _workflowRunner = WorkflowRunner(widget.session);

  Terminal get _terminal => widget.session.terminal;
  TerminalController get _terminalController =>
      widget.session.terminalController;

  @override
  void initState() {
    super.initState();
    _terminal.onBell = _onBell;
    _terminalController.addListener(_onSelectionChanged);
    // The search model finds matches; this view applies the selection and
    // scrolls to whichever one is current.
    _search.addListener(_onSearchMatchChanged);
    // A tab opened from the tab bar is born active, so it never sees a change
    // of isActive to focus on.
    if (widget.isActive) _focusTerminal();
  }

  // Every tab stays mounted, so focus has to follow the visible one or typing
  // would land in whichever terminal was focused last.
  @override
  void didUpdateWidget(TerminalSessionView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive == widget.isActive) return;
    if (widget.isActive) {
      _focusTerminal();
    } else {
      _terminalFocus.unfocus();
    }
  }

  // The terminal only exists once the session connects, so the request has to
  // outlive the frame that asked for it, and the tab may have moved on by then.
  void _focusTerminal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.isActive || _searchOpen) return;
      _terminalFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _terminal.onBell = null;
    _terminalController.removeListener(_onSelectionChanged);
    _search.removeListener(_onSearchMatchChanged);
    _search.dispose();
    _copyTimer?.cancel();
    _bellTimer?.cancel();
    _bellFlash.dispose();
    _workflowRunner.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _terminalFocus.dispose();
    super.dispose();
  }

  void _onBell() {
    if (!mounted) return;
    final settings = context.read<SettingsCubit>().state.settings;
    if (settings.bellSound) SystemBell.ring();
    if (!settings.bellVisual) return;
    _bellFlash.value = true;
    _bellTimer?.cancel();
    _bellTimer = Timer(_bellFlashDuration, () => _bellFlash.value = false);
  }

  // Copies once the selection settles, so a drag does not spam the clipboard.
  void _onSelectionChanged() {
    if (!mounted || _suppressAutoCopy) return;
    if (!context.read<SettingsCubit>().state.settings.copyOnSelect) return;
    if (_terminalController.selection == null) return;
    _copyTimer?.cancel();
    _copyTimer = Timer(_copyDebounce, () {
      final selection = _terminalController.selection;
      if (selection == null) return;
      final text = _terminal.buffer.getText(selection);
      if (text.isNotEmpty) SecurePlatform.copySensitive(text);
    });
  }

  // Runs [body] with auto-copy muted, restoring the flag even if it throws so
  // a failed programmatic selection cannot leave copy-on-select stuck off.
  void _withoutAutoCopy(void Function() body) {
    _suppressAutoCopy = true;
    try {
      body();
    } finally {
      _suppressAutoCopy = false;
    }
  }

  // Selects the current search match and scrolls it into view, or clears the
  // selection when the query stops matching.
  void _onSearchMatchChanged() {
    final match = _search.current;
    if (match == null) {
      _terminalController.clearSelection();
      return;
    }
    _withoutAutoCopy(() {
      _terminalController.setSelection(
        _terminal.buffer.createAnchor(match.startCol, match.line),
        _terminal.buffer.createAnchor(match.endCol, match.line),
        mode: SelectionMode.line,
      );
    });
    _scrollToLine(match.line);
  }

  TerminalCursorType _cursorType(String style) => switch (style) {
    "Bar" => TerminalCursorType.verticalBar,
    "Underline" => TerminalCursorType.underline,
    _ => TerminalCursorType.block,
  };

  Future<void> _copySelection() async {
    final selection = _terminalController.selection;
    if (selection == null) return;
    final text = _terminal.buffer.getText(selection);
    if (text.isEmpty) return;
    await SecurePlatform.copySensitive(text);
    _terminalController.clearSelection();
    if (mounted) showAppSnackBar(context, "Copied to clipboard");
  }

  // Large or multi-line pastes are easy to trigger by accident and can run as
  // commands, so they are confirmed first.
  static const _pasteWarnChars = 1000;
  static const _pasteWarnLines = 4;

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty || !mounted) return;
    final lines = '\n'.allMatches(text).length + 1;
    if (text.length > _pasteWarnChars || lines > _pasteWarnLines) {
      final ok = await _confirmLargePaste(text.length, lines);
      if (!ok || !mounted) return;
    }
    _terminal.paste(text);
  }

  Future<bool> _confirmLargePaste(int chars, int lines) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Paste into terminal?"),
        content: Text(
          "This will paste $lines lines ($chars characters). Text with line "
          "breaks can run as commands.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text("Cancel"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text("Paste"),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  void _selectAll() {
    _withoutAutoCopy(() {
      _terminalController.setSelection(
        _terminal.buffer.createAnchor(0, 0),
        _terminal.buffer.createAnchor(
          _terminal.viewWidth,
          _terminal.buffer.height - 1,
        ),
        mode: SelectionMode.line,
      );
    });
  }

  // Ctrl+L: ask the shell to redraw a clean screen.
  void _clear() {
    final state = widget.session.state;
    if (state is TerminalConnected) state.handle.write('\x0c');
  }

  void showSnippets() {
    showBlurredBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => SnippetPickerSheet(
        onSelected: _useSnippet,
        serverId: widget.session.server.id,
      ),
    );
  }

  void showWorkflows() {
    showBlurredBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => WorkflowPickerSheet(
        onSelected: _runWorkflow,
        serverId: widget.session.server.id,
      ),
    );
  }

  // Entry points for the command palette, reusing the picker run paths.
  void runSnippet(Snippet snippet, SnippetUse use) => _useSnippet(snippet, use);
  void runWorkflow(Workflow workflow) => _runWorkflow(workflow);

  // Resolves each step's placeholders, gates a workflow that carries a secret,
  // then runs it: send, wait for the expected prompt, send the reply.
  Future<void> _runWorkflow(Workflow workflow) async {
    if (!widget.session.isConnected) {
      if (mounted) {
        showAppSnackBar(context, "Connect the session first", success: false);
      }
      return;
    }
    final server = widget.session.server;

    final prompts = <SnippetPrompt>[];
    final seenPrompts = <String>{};
    for (final step in workflow.steps) {
      for (final prompt in snippetPrompts(step.send)) {
        if (seenPrompts.add(prompt.key)) prompts.add(prompt);
      }
    }
    var answers = const <String, String>{};
    if (prompts.isNotEmpty) {
      final result = await SnippetPromptDialog.show(
        context,
        workflow.label,
        prompts,
      );
      if (result == null || !mounted) return;
      answers = result;
    }

    if (workflow.hasSecret) {
      final locked = context
          .read<SettingsCubit>()
          .state
          .settings
          .lockSnippetReveal;
      final allowed = await context.confirmReveal(
        locked: locked,
        reason: "Run ${workflow.label}",
      );
      if (!allowed || !mounted) return;
    }

    final ctx = SnippetContext(
      host: server.host,
      user: server.username,
      port: server.port,
    );
    final steps = [
      for (final step in workflow.steps)
        (
          expect: step.expect,
          send: resolveSnippet(step.send, context: ctx, answers: answers),
        ),
    ];

    final result = await _workflowRunner.run(workflow.label, steps);
    if (!mounted) return;
    switch (result) {
      case WorkflowResult.timedOut:
        showAppSnackBar(
          context,
          "Workflow stopped: a prompt did not appear in time",
          success: false,
        );
      case WorkflowResult.notConnected:
        showAppSnackBar(context, "Connect the session first", success: false);
      case WorkflowResult.completed:
      case WorkflowResult.cancelled:
        break;
    }
  }

  // Resolves placeholders, gates secrets, then inserts, runs or copies. Typing
  // a secret puts it on screen, so it goes through the same reveal gate.
  Future<void> _useSnippet(Snippet snippet, SnippetUse use) async {
    final server = widget.session.server;
    final prompts = snippetPrompts(snippet.value);
    var answers = const <String, String>{};
    if (prompts.isNotEmpty) {
      final result = await SnippetPromptDialog.show(
        context,
        snippet.label,
        prompts,
      );
      if (result == null || !mounted) return;
      answers = result;
    }
    final resolved = resolveSnippet(
      snippet.value,
      context: SnippetContext(
        host: server.host,
        user: server.username,
        port: server.port,
      ),
      answers: answers,
    );

    if (snippet.isSecret) {
      final locked = context
          .read<SettingsCubit>()
          .state
          .settings
          .lockSnippetReveal;
      final allowed = await context.confirmReveal(
        locked: locked,
        reason: "Paste ${snippet.label}",
      );
      if (!allowed || !mounted) return;
    }

    switch (use) {
      case SnippetUse.insert:
        _terminal.textInput(resolved);
      case SnippetUse.run:
        _terminal.textInput(resolved);
        _terminal.textInput('\r');
      case SnippetUse.copy:
        await SecurePlatform.copySensitive(resolved);
        if (mounted) showAppSnackBar(context, "Copied to clipboard");
    }
  }

  void _closeThisTab() {
    final sessions = context.read<WorkspaceSessionsCubit>();
    final index = sessions.state.sessions.indexWhere(
      (s) => s is TerminalWorkspaceSession && s.owns(widget.session),
    );
    if (index != -1) {
      closeCurrentTab(context, sessions, sessions.state.sessions[index]);
    }
  }

  // Once a session has produced output, the scrollback is the most useful
  // thing on screen, so it stays visible under a banner instead of being
  // replaced by a status page.
  Widget _endedView(
    BuildContext context, {
    required String message,
    required String actionLabel,
    required VoidCallback onAction,
    required Widget fallback,
    bool isError = false,
    bool busy = false,
  }) {
    if (!_everConnected) return fallback;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        Material(
          color: isError ? scheme.errorContainer : scheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(
              children: [
                if (busy)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    isError ? LucideIcons.circleAlert : LucideIcons.cloudOff,
                    size: 18,
                    color: isError ? scheme.onErrorContainer : scheme.onSurface,
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isError
                          ? scheme.onErrorContainer
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(onPressed: onAction, child: Text(actionLabel)),
              ],
            ),
          ),
        ),
        Expanded(
          child: Builder(
            builder: (context) {
              final settings = context.watch<SettingsCubit>().state.settings;
              return TerminalView(
                _terminal,
                controller: _terminalController,
                scrollController: _scrollController,
                theme: TerminalSchemes.resolve(
                  settings.terminalColorScheme,
                  dark: theme.brightness == Brightness.dark,
                ),
                padding: const EdgeInsets.all(12),
                readOnly: true,
                onCopy: SecurePlatform.copySensitive,
                textStyle: TerminalStyle(
                  fontSize: settings.terminalFontSize,
                  fontFamily: settings.terminalFontFamily,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // The terminal has focus and forwards most keys to the shell, so tab and
  // session shortcuts are intercepted here rather than via ancestor Shortcuts.
  // Ctrl+W and Ctrl+T are deliberately left alone: the shell uses them.
  // The rebindable actions the terminal handles itself, since it holds focus.
  static const _terminalActions = {
    ShortcutAction.commandPalette,
    ShortcutAction.snippets,
    ShortcutAction.workflows,
    ShortcutAction.newTab,
    ShortcutAction.closeTab,
    ShortcutAction.copySelection,
    ShortcutAction.pasteClipboard,
    ShortcutAction.selectAll,
    ShortcutAction.find,
  };

  KeyEventResult _handleTerminalKey(BuildContext context, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final overrides = context
        .read<SettingsCubit>()
        .state
        .settings
        .shortcutOverrides;

    switch (matchShortcut(event, overrides, _terminalActions)) {
      case ShortcutAction.commandPalette:
        widget.onCommandPalette();
        return KeyEventResult.handled;
      case ShortcutAction.snippets:
        showSnippets();
        return KeyEventResult.handled;
      case ShortcutAction.workflows:
        showWorkflows();
        return KeyEventResult.handled;
      case ShortcutAction.newTab:
        ServerPickerSheet.openSession(context);
        return KeyEventResult.handled;
      case ShortcutAction.closeTab:
        _closeThisTab();
        return KeyEventResult.handled;
      case ShortcutAction.copySelection:
        _copySelection();
        return KeyEventResult.handled;
      case ShortcutAction.pasteClipboard:
        _paste();
        return KeyEventResult.handled;
      case ShortcutAction.selectAll:
        _selectAll();
        return KeyEventResult.handled;
      case ShortcutAction.find:
        openSearch();
        return KeyEventResult.handled;
      default:
        break;
    }

    final modifier = keyboard.isControlPressed || keyboard.isMetaPressed;

    // Ctrl+C copies when text is selected, and only falls through to the shell
    // as the interrupt when nothing is selected, the way Windows Terminal and
    // PuTTY behave.
    if (modifier &&
        !keyboard.isShiftPressed &&
        !keyboard.isAltPressed &&
        event.logicalKey == LogicalKeyboardKey.keyC &&
        _terminalController.selection != null) {
      _copySelection();
      return KeyEventResult.handled;
    }

    // Tab cycling and Alt+number jumps stay fixed.
    if (modifier && event.logicalKey == LogicalKeyboardKey.tab) {
      final sessions = context.read<WorkspaceSessionsCubit>();
      keyboard.isShiftPressed ? sessions.previous() : sessions.next();
      return KeyEventResult.handled;
    }

    if (keyboard.isAltPressed) {
      final index = sessionDigitKeys.indexOf(event.logicalKey);
      if (index != -1) {
        context.read<WorkspaceSessionsCubit>().setActive(index);
        return KeyEventResult.handled;
      }
    }

    // Everything else, including Ctrl+C with no selection, goes to the shell.
    return KeyEventResult.ignored;
  }

  // Copy is a no-op with nothing selected, so it stays in the list rather than
  // being hidden when there is no selection.
  Future<void> _showContextMenu(BuildContext context, Offset globalPos) {
    return showAppMenu(
      context: context,
      globalPosition: globalPos,
      actions: [
        ContextMenuAction(
          icon: LucideIcons.copy,
          label: "Copy",
          hint: "Ctrl+Shift+C",
          onPressed: _copySelection,
        ),
        ContextMenuAction(
          icon: LucideIcons.clipboardPaste,
          label: "Paste",
          hint: "Ctrl+Shift+V",
          onPressed: _paste,
        ),
        ContextMenuAction(
          icon: LucideIcons.textSelect,
          label: "Select all",
          hint: "Ctrl+Shift+A",
          onPressed: _selectAll,
        ),
        ContextMenuAction(
          icon: LucideIcons.search,
          label: "Find",
          hint: "Ctrl+F",
          onPressed: openSearch,
        ),
        ContextMenuAction(
          icon: LucideIcons.brushCleaning,
          label: "Clear screen",
          hint: "Ctrl+L",
          onPressed: _clear,
        ),
      ],
    );
  }

  void openSearch() {
    setState(() => _searchOpen = true);
    _searchFocus.requestFocus();
    if (_searchController.text.isNotEmpty) _search.run(_searchController.text);
  }

  void _closeSearch() {
    setState(() => _searchOpen = false);
    _search.clear();
  }

  // Scroll extent maps 1:1 to buffer lines, so cell height derives from it.
  void _scrollToLine(int line) {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final scrollableRows = _terminal.buffer.height - _terminal.viewHeight;
    if (scrollableRows <= 0 || position.maxScrollExtent <= 0) return;
    final cellHeight = position.maxScrollExtent / scrollableRows;
    final target = ((line - _terminal.viewHeight ~/ 2) * cellHeight).clamp(
      0.0,
      position.maxScrollExtent,
    );
    if (context.read<SettingsCubit>().state.settings.reduceMotion) {
      _scrollController.jumpTo(target);
      return;
    }
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Only the terminal-relevant settings are watched, so changing an unrelated
    // preference does not rebuild every open terminal tab.
    final (
      colorScheme,
      cursorStyle,
      fontSize,
      fontFamily,
      pasteOnRightClick,
    ) = context.select<SettingsCubit, (String, String, double, String, bool)>((
      cubit,
    ) {
      final s = cubit.state.settings;
      return (
        s.terminalColorScheme,
        s.cursorStyle,
        s.terminalFontSize,
        s.terminalFontFamily,
        s.pasteOnRightClick,
      );
    });
    final server = widget.session.server;
    final isDark = theme.brightness == Brightness.dark;

    return ExcludeFocus(
      // A background tab is still mounted, so nothing in it may hold focus or
      // it would receive the keystrokes meant for the visible session.
      excluding: !widget.isActive,
      child: BlocConsumer<TerminalCubit, TerminalState>(
        bloc: widget.session,
        listener: (context, state) {
          if (state is TerminalConnected) {
            _everConnected = true;
            _focusTerminal();
            final list = context.read<ServerListBloc>();
            list.add(ServerConnected(server.id));
            if (state.handle case ServerProfileReader reader
                when Platform.isWindows &&
                    WorkspaceLayout.instance.enabled(server.id)) {
              unawaited(
                reader.readProfile().then<void>((info) {
                  if (info != null && !list.isClosed) {
                    list.add(ServerProfileReceived(server, info));
                  }
                }, onError: (Object _) {}),
              );
            }
          }
        },
        builder: (context, state) {
          return switch (state) {
            TerminalConnecting() => _StatusView(
              indicator: const SizedBox(
                width: 44,
                height: 44,
                child: CircularProgressIndicator(strokeWidth: 4),
              ),
              title: "Connecting",
              message: "Establishing a secure SSH channel to ${server.host}",
            ),
            TerminalReconnecting(:final attempt, :final maxAttempts) =>
              _endedView(
                context,
                message:
                    "Connection lost. Reconnecting to ${server.host} "
                    "(attempt $attempt of $maxAttempts)...",
                actionLabel: "Stop",
                onAction: widget.session.stopReconnecting,
                busy: true,
                fallback: _StatusView(
                  indicator: const SizedBox(
                    width: 44,
                    height: 44,
                    child: CircularProgressIndicator(strokeWidth: 4),
                  ),
                  title: "Reconnecting",
                  message:
                      "Connection lost. Reconnecting to ${server.host} "
                      "(attempt $attempt of $maxAttempts)...",
                ),
              ),
            TerminalFailure(:final message) => _endedView(
              context,
              message: message,
              actionLabel: "Try Again",
              onAction: widget.session.reconnect,
              isError: true,
              fallback: _StatusView(
                indicator: Icon(
                  LucideIcons.circleAlert,
                  size: 56,
                  color: theme.colorScheme.error,
                ),
                title: "Connection Failed",
                titleColor: theme.colorScheme.error,
                message: message,
                primaryLabel: "Try Again",
                onPrimary: widget.session.reconnect,
              ),
            ),
            TerminalDisconnected() => _endedView(
              context,
              message: "The SSH session has ended.",
              actionLabel: "Reconnect",
              onAction: widget.session.reconnect,
              fallback: _StatusView(
                indicator: Icon(
                  LucideIcons.cloudOff,
                  size: 56,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                title: "Disconnected",
                message: "The SSH session has ended.",
                primaryLabel: "Reconnect",
                onPrimary: widget.session.reconnect,
              ),
            ),
            TerminalConnected() => Column(
              children: [
                Expanded(
                  child: Stack(
                    children: [
                      TerminalView(
                        _terminal,
                        controller: _terminalController,
                        scrollController: _scrollController,
                        focusNode: _terminalFocus,
                        theme: TerminalSchemes.resolve(
                          colorScheme,
                          dark: isDark,
                        ),
                        padding: const EdgeInsets.all(12),
                        autofocus: widget.isActive,
                        // Soft keyboards need a seeded buffer to send backspace.
                        deleteDetection: Platform.isAndroid || Platform.isIOS,
                        cursorType: _cursorType(cursorStyle),
                        onCopy: SecurePlatform.copySensitive,
                        onSecondaryTapDown: (details, _) => pasteOnRightClick
                            ? _paste()
                            : _showContextMenu(context, details.globalPosition),
                        onKeyEvent: (node, event) =>
                            _handleTerminalKey(context, event),
                        textStyle: TerminalStyle(
                          fontSize: fontSize,
                          fontFamily: fontFamily,
                        ),
                      ),
                      Positioned.fill(
                        child: ValueListenableBuilder<bool>(
                          valueListenable: _bellFlash,
                          builder: (context, on, _) => on
                              ? IgnorePointer(
                                  child: ColoredBox(
                                    color: theme.colorScheme.onSurface
                                        .withValues(alpha: 0.18),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                      // Floats over the terminal, top-right, like an editor's
                      // find widget rather than a full-width bar.
                      if (_searchOpen)
                        Positioned(
                          top: 8,
                          left: 8,
                          right: 8,
                          child: Align(
                            alignment: Alignment.topRight,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 380),
                              child: TerminalSearchBar(
                                controller: _search,
                                textController: _searchController,
                                focusNode: _searchFocus,
                                onChanged: _search.run,
                                onNext: _search.next,
                                onPrevious: _search.previous,
                                onClose: _closeSearch,
                              ),
                            ),
                          ),
                        ),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 8,
                        child: ValueListenableBuilder<WorkflowRunProgress?>(
                          valueListenable: _workflowRunner.progress,
                          builder: (context, progress, _) => progress == null
                              ? const SizedBox.shrink()
                              : _WorkflowBanner(
                                  progress: progress,
                                  onCancel: _workflowRunner.cancel,
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (Platform.isAndroid || Platform.isIOS)
                  TerminalKeyBar(
                    terminal: _terminal,
                    onHideKeyboard: _terminalFocus.unfocus,
                    onShowMenu: (position) =>
                        _showContextMenu(context, position),
                  ),
              ],
            ),
          };
        },
      ),
    );
  }
}

// Shows over the terminal while a workflow runs, with a Cancel.
class _WorkflowBanner extends StatelessWidget {
  final WorkflowRunProgress progress;
  final VoidCallback onCancel;
  const _WorkflowBanner({required this.progress, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final step = "${progress.step + 1}/${progress.total}";
    final detail = progress.waiting
        ? "Waiting for the prompt ($step)"
        : "Sending ($step)";
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          border: Border.all(color: scheme.outlineVariant),
        ),
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    progress.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(onPressed: onCancel, child: const Text("Cancel")),
          ],
        ),
      ),
    );
  }
}

// Shared layout for the connecting/failed/disconnected states so they keep the
// same width, sizing, and spacing.
class _StatusView extends StatelessWidget {
  final Widget indicator;
  final String title;
  final Color? titleColor;
  final String? message;
  final String? primaryLabel;
  final VoidCallback? onPrimary;

  const _StatusView({
    required this.indicator,
    required this.title,
    this.titleColor,
    this.message,
    this.primaryLabel,
    this.onPrimary,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 64, child: Center(child: indicator)),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: titleColor,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (onPrimary != null) ...[
                const SizedBox(height: 28),
                SizedBox(
                  width: 220,
                  child: FilledButton.icon(
                    onPressed: onPrimary,
                    icon: const Icon(LucideIcons.refreshCw),
                    label: Text(primaryLabel!),
                  ),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Back to Servers"),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
