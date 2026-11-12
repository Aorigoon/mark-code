import 'package:flutter/material.dart';

import '../../core/widgets/mui_background.dart';
import '../../services/profile_store.dart';
import '../agent/chat_view.dart';
import '../agent/state/agent_controller.dart';
import '../chats/chat_history_screen.dart';
import '../chats/chat_options_sheet.dart';
import 'package:flutter/services.dart';
import '../projects/zip_import.dart';
import '../projects/project_service.dart';
import '../projects/project_view.dart';
import '../projects/projects_screen.dart';
import '../terminal/terminal_screen.dart';
import 'terminal_host.dart';
import '../settings/settings_screen.dart';
import 'top_bar.dart';
import '../../services/browser/browser_bridge.dart';
import '../../services/secrets/secret_store.dart';
import '../projects/clone_repo_screen.dart';
import '../projects/project_sheets.dart';
import '../projects/files/project_files_view.dart';
import '../agent/widgets/sub_agent_page.dart';
import '../../services/opencode/models/models.dart' show OcToolPart;

/// App shell (Hark layout): one top bar (round + / sidebar button, glass
/// Chat | Projects capsule, profile) over the tinted background. The app
/// opens on a new, empty chat. Rules for the round button: list screens
/// show + (new chat / new project); an open chat shows the sidebar icon,
/// which goes back to the chat list. In Projects the button is always +
/// (new project on the list, new chat inside a project). Inside a project a
/// sidebar button before + opens the project's files page in place, and a
/// round settings button next to the capsule opens project settings.
/// Swiping sideways moves between the two tabs, except inside a chat or project.
class HomeShell extends StatefulWidget {
  /// Screenshot tests turn this off so nothing touches Linux or the network.
  final bool autoInit;
  final int initialTab;
  final String? initialSessionId;

  /// 0 = Chat, 1 = Projects.
  /// Starts on a new, empty chat instead of the chat list (tests; the app
  /// itself opens on the list and intents call [HomeShellState.openChat]).
  final bool openNewChat;

  const HomeShell({
    super.key,
    this.autoInit = true,
    this.initialTab = 0,
    this.initialSessionId,
    this.openNewChat = false,
  });

  @override
  State<HomeShell> createState() => HomeShellState();
}

/// What the Projects tab shows inside an open project.
enum ProjectPane { chats, chat, files }

class HomeShellState extends State<HomeShell> {
  static HomeShellState? current;

  final _terminal = TerminalHost.instance;
  final _agent = AgentController.instance;
  late int _tab = widget.initialTab;
  late int _lastTab = _tab;
  String? _lastKey;
  int _slideDir = 0;
  double _dragDx = 0;

  // Chat tab: the app opens on the chat list (history); "+" starts a new
  // chat. A share that arrived before the shell was built still opens one.
  late bool _chatOpen = widget.initialTab == 0 && (widget.openNewChat || ChatView.pendingAttachments.isNotEmpty);
  String? _chatSid;
  GlobalKey<ChatViewState> _chatKey = GlobalKey();

  // Projects tab
  Project? _project;
  ProjectPane _pane = ProjectPane.chats;
  ProjectPane _paneBeforeFiles = ProjectPane.chats;
  String? _projSid;
  GlobalKey<ChatViewState> _projKey = GlobalKey();
  final _filesKey = GlobalKey<ProjectFilesViewState>();

  bool get _projChatOpen => _pane == ProjectPane.chat;

  // Clone a repository, shown in place of the project list (under the bar).
  bool _cloneOpen = false;
  final _cloneKey = GlobalKey<CloneRepoScreenState>();
  bool get _cloneBusy => _cloneKey.currentState?.busy ?? false;

  // The file open on the project's files page; [_fileFromTree] when it was
  // opened from the tree on the chats pane (back returns there).
  String? _projFile;
  bool _fileFromTree = false;
  String? _initialFile;

  void _clearFile() {
    _projFile = null;
    _fileFromTree = false;
    _initialFile = null;
  }

  // Sub agent page, shown over the screen it was opened from (under the bar).
  OcToolPart? _subTask;
  String? _subChild;
  String? _subFor;

  /// True while a sub agent's page covers the current screen.
  bool get subAgentOpen => _subTask != null && _subFor == _contentKey;

  /// Opens a sub agent's conversation as a page under the top bar. The
  /// top-left button becomes a back arrow until it closes.
  void openSubAgent(OcToolPart task, {String? childId}) => setState(() {
    _subTask = task;
    _subChild = childId;
    _subFor = _contentKey;
  });

  void closeSubAgent() => setState(() {
    _subTask = null;
    _subChild = null;
    _subFor = null;
  });

  @override
  void initState() {
    super.initState();
    current = this;
    _terminal.addListener(_onTerminal);
    if (widget.autoInit) {
      SecretStore.instance.load();
      BrowserBridge.instance.start();
      BrowserBridge.onOrphanDone = (sid) {
        Future.delayed(const Duration(seconds: 4), () {
          if (_agent.store.isBusy(sid)) return; // the waiting call got it
          _agent.send(sid, 'I finished the step in the browser. Read the page and continue.');
        });
      };
      _agent.init();
      ProfileStore.instance.load();
    }
    ProjectNames.instance.load();
    if (widget.initialSessionId != null) {
      _tab = 0;
      _chatOpen = true;
      _chatSid = widget.initialSessionId;
    }
  }

  @override
  void dispose() {
    if (current == this) current = null;
    _terminal.removeListener(_onTerminal);
    super.dispose();
  }

  void _onTerminal() => setState(() {});

  /// Back from the terminal returns to where it was opened (Settings).
  void _closeTerminal() {
    final back = _terminal.fromSettings;
    _terminal.close();
    if (back && mounted) {
      Navigator.of(context).push(PageRouteBuilder(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: const Duration(milliseconds: 250),
        pageBuilder: (_, _, _) => const SettingsScreen(),
      ));
    }
  }

  void _syncDirectory() {
    final dir = _tab == 1 && _project != null ? _project!.guestPath : null;
    _agent.setDirectory(dir);
  }

  // ------------------------------------------------------------- navigation

  /// Opens [sessionId] (or a new chat) in the Chat tab.
  void openChat(String? sessionId, {String? prefill, bool autoSend = false}) {
    setState(() {
      _tab = 0;
      _chatOpen = true;
      _chatSid = sessionId;
      _chatKey = GlobalKey();
      _subTask = null;
    });
    _syncDirectory();
    if (prefill != null && prefill.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final chat = _chatKey.currentState;
        if (chat == null) return;
        autoSend ? chat.sendNow(prefill) : chat.prefill('$prefill ');
      });
    }
  }

  void _closeChat() => setState(() {
    _chatOpen = false;
    _chatSid = null;
  });

  /// Opens a project; with [sessionId] straight into that chat, with
  /// [initialText] into a new chat, with [files] on its files page.
  void openProject(Project p, {String? sessionId, String? initialText, bool files = false}) {
    setState(() {
      _tab = 1;
      _project = p;
      _projSid = sessionId;
      _pane = files
          ? ProjectPane.files
          : (sessionId != null || initialText != null ? ProjectPane.chat : ProjectPane.chats);
      _paneBeforeFiles = ProjectPane.chats;
      _projKey = GlobalKey();
      _subTask = null;
      _cloneOpen = false;
      _clearFile();
    });
    _syncDirectory();
    if (initialText != null && initialText.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _projKey.currentState?.prefill(initialText));
    }
  }

  void _openProjectChat(String? sid) => setState(() {
    _pane = ProjectPane.chat;
    _projSid = sid;
    _projKey = GlobalKey();
    _subTask = null;
  });

  void _showProjectChats() => setState(() {
    _pane = ProjectPane.chats;
    _projSid = null;
  });

  void _exitProject() {
    setState(() {
      _project = null;
      _clearFile();
      _pane = ProjectPane.chats;
      _projSid = null;
    });
    _syncDirectory();
    ProjectService.refresh().ignore();
  }

  Future<void> _newProject() async {
    try {
      final p = await ProjectService.createUntitled();
      openProject(p, initialText: '');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _importZip() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final p = await ZipImport.pickAndImport();
      if (p == null || !mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('ZIP extracted into a new project')));
      openProject(p, initialText: '');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not import the ZIP: $e')));
    }
  }

  /// "+" on the project list: blank project, clone a repository or a ZIP.
  Future<void> newProjectFlow() async {
    final pick = await showNewProjectSheet(context);
    if (!mounted || pick == null) return;
    if (pick == 'Clone a repository') {
      openClone();
    } else if (pick == 'Upload a ZIP file') {
      await _importZip();
    } else {
      await _newProject();
    }
  }

  /// Opens the clone page in place on the Projects tab.
  void openClone() => setState(() {
    _tab = 1;
    _cloneOpen = true;
    _subTask = null;
  });

  bool get _cloneShowing => _tab == 1 && _project == null && _cloneOpen;

  /// The sidebar button (before +) shows in an open Chat-tab chat and inside
  /// a project. It is the top-left button, so it turns into the back arrow.
  bool get _sidebarIsFirst => (_tab == 0 && _chatOpen) || (_tab == 1 && _project != null);

  LeadingKind get _leading {
    if (_cloneShowing) return LeadingKind.back;
    if (subAgentOpen && !_sidebarIsFirst) return LeadingKind.back;
    return LeadingKind.plus;
  }

  void _closeClone() {
    if (_cloneBusy) return;
    setState(() => _cloneOpen = false);
  }

  void _onLeading() {
    if (_cloneShowing) return _closeClone();
    if (subAgentOpen && !_sidebarIsFirst) return closeSubAgent();
    switch (_tab) {
      case 0:
        openChat(null);
      default:
        if (_project == null) {
          newProjectFlow();
        } else {
          _openProjectChat(null);
        }
    }
  }

  /// The sidebar button shows a back arrow (with this tooltip) instead of
  /// the Files toggle; null when it is the Files toggle.
  String? get _sidebarBackTooltip {
    if (!_sidebarIsFirst) return null;
    if (subAgentOpen) return 'Back';
    if (_tab == 0) return 'Back to chats';
    if (_pane == ProjectPane.chat) return 'Back to project';
    if (_pane == ProjectPane.files && _projFile != null) {
      return _fileFromTree ? 'Back to project' : 'Back to files';
    }
    return null;
  }

  void _onSidebar() {
    if (subAgentOpen) return closeSubAgent();
    if (_tab == 0) return _closeChat();
    if (_project == null) return;
    if (_pane == ProjectPane.chat) return _showProjectChats();
    if (_pane == ProjectPane.files && _projFile != null) return _closeFile();
    _toggleFiles();
  }

  /// Closes the open file: to the tree, or back to the project's chats when
  /// it was opened from the tree there.
  void _closeFile() {
    if (_fileFromTree) {
      setState(() {
        _pane = ProjectPane.chats;
        _projSid = null;
        _clearFile();
      });
      return;
    }
    final files = _filesKey.currentState;
    if (files != null) {
      files.closeFile();
    } else {
      setState(_clearFile);
    }
  }

  /// Files toggle inside a project: opens the files page in place, or
  /// goes back to where the user was.
  void _toggleFiles() {
    if (subAgentOpen) return closeSubAgent();
    if (_project == null) return;
    setState(() {
      if (_pane == ProjectPane.files) {
        _pane = _paneBeforeFiles;
        _clearFile();
      } else {
        _paneBeforeFiles = _pane;
        _pane = ProjectPane.files;
      }
    });
  }

  void _openFileFromTree(String path) => setState(() {
    _initialFile = path;
    _projFile = path;
    _fileFromTree = true;
    _paneBeforeFiles = ProjectPane.chats;
    _pane = ProjectPane.files;
    _subTask = null;
  });

  // ------------------------------------------------------------------ swipe

  /// Sideways swipes change tabs only on list screens, so text selection and
  /// horizontal scrolling inside chats and projects keep working.
  bool get _swipeEnabled =>
      !_terminal.visible &&
      !subAgentOpen &&
      switch (_tab) {
        0 => !_chatOpen,
        _ => _project == null && !_cloneOpen,
      };

  void _onDragUpdate(DragUpdateDetails d) {
    var dx = _dragDx + d.delta.dx;
    // Resist at the ends.
    if ((_tab == 0 && dx > 0) || (_tab == 1 && dx < 0)) dx = _dragDx + d.delta.dx * 0.25;
    setState(() => _dragDx = dx.clamp(-140.0, 140.0));
  }

  void _onDragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final dx = _dragDx;
    setState(() => _dragDx = 0);
    final go = dx.abs() > 70 || v.abs() > 600;
    if (!go) return;
    final dir = (v.abs() > 600 ? -v : -dx).sign.toInt();
    final next = _tab + dir;
    if (next < 0 || next > 1) return;
    _onTab(next);
  }

  /// Long press on the open tab while a chat is showing: that chat's options
  /// (rename, move, delete…), in the Chat tab and inside a project alike.
  void _onTabLongPress(int i) {
    if (i != _tab) return;
    if (i == 0 && _chatOpen && _chatSid != null) {
      HapticFeedback.mediumImpact();
      showChatOptionsSheet(context, _chatSid!, onOpenSession: (id) => openChat(id), onDeleted: _closeChat);
    } else if (i == 1 && _project != null && _projChatOpen && _projSid != null) {
      HapticFeedback.mediumImpact();
      showChatOptionsSheet(context, _projSid!, onOpenSession: _openProjectChat, onDeleted: _showProjectChats);
    }
  }

  void _onTab(int i) {
    // A clone in progress keeps the screen until it finishes or fails.
    if (_cloneShowing && _cloneBusy) return;
    if (i == _tab) {
      // Tapping the active tab again goes back to its list.
      if (i == 0 && _chatOpen) _closeChat();
      if (i == 1 && _project != null) _exitProject();
      if (i == 1 && _project == null && _cloneOpen) _closeClone();
      return;
    }
    // Each tab keeps what it was showing (an open chat stays open).
    setState(() => _tab = i);
    _syncDirectory();
  }

  /// Back leaves the app only from the Chat tab's chat list.
  bool get _atRoot => _tab == 0 && !_chatOpen && !_terminal.visible && !subAgentOpen;

  void _back() {
    if (_terminal.visible) return _closeTerminal();
    if (subAgentOpen) return closeSubAgent();
    if (_cloneShowing) return _closeClone();
    if (_tab == 1 && _project != null && _pane == ProjectPane.files) {
      if (_projFile != null) return _closeFile();
      return _toggleFiles();
    }
    if (_tab == 1 && _projChatOpen) return _showProjectChats();
    if (_tab == 1 && _project != null) return _exitProject();
    if (_tab == 0 && _chatOpen) return _closeChat();
    setState(() => _tab = 0);
    _syncDirectory();
  }

  // ------------------------------------------------------------------ build

  Widget _chatTab() {
    if (!_chatOpen) return ChatHistoryScreen(onOpen: (id) => openChat(id));
    return ChatView(
      key: _chatKey,
      sessionId: _chatSid,
      showHeader: false,
      onSessionChanged: (id) => setState(() => _chatSid = id),
      onBack: _closeChat,
    );
  }

  Widget _projectsTab() {
    final p = _project;
    if (p == null) {
      if (_cloneOpen) {
        return CloneRepoScreen(
          key: _cloneKey,
          onCloned: (p) {
            setState(() => _cloneOpen = false);
            openProject(p);
          },
        );
      }
      return ProjectsScreen(onOpen: (p) => openProject(p), onBrowse: (p) => openProject(p, files: true));
    }
    if (_pane == ProjectPane.files) {
      return ProjectFilesView(
        key: _filesKey,
        project: p,
        onChats: _showProjectChats,
        initialFile: _initialFile,
        onFileChanged: (f) => setState(() {
          _projFile = f;
          if (f == null) {
            _fileFromTree = false;
            _initialFile = null;
          }
        }),
      );
    }
    if (!_projChatOpen) {
      return ProjectChatsList(
        project: p,
        onOpen: _openProjectChat,
        onNewChat: () => _openProjectChat(null),
        onOpenFile: _openFileFromTree,
      );
    }
    return ChatView(
      key: _projKey,
      sessionId: _projSid,
      directory: p.guestPath,
      projectName: ProjectNames.instance.display(p),
      showHeader: false,
      onSessionChanged: (id) => setState(() => _projSid = id),
      onBack: _showProjectChats,
      emptyState: ChatEmptyState(
        title: 'What should we build?',
        subtitle: ProjectNames.instance.isUntitled(p) ? 'This project names itself from your first message.' : null,
      ),
    );
  }

  String get _contentKey => '$_tab-$_chatOpen-${_project?.name}-${_pane.name}-$_cloneOpen';

  /// Tab changes slide in from the side they come from; changes inside a
  /// tab (opening a chat, the files page) fade and scale up softly.
  Widget _slide(Widget child, Animation<double> anim) {
    final incoming = child.key == ValueKey(_contentKey);
    if (_slideDir == 0) {
      return FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween(begin: incoming ? 0.965 : 1.02, end: 1.0).animate(anim),
          child: child,
        ),
      );
    }
    final dx = _slideDir * (incoming ? 0.18 : -0.18);
    return FadeTransition(
      opacity: anim,
      child: SlideTransition(
        position: Tween(begin: Offset(dx, 0), end: Offset.zero).animate(anim),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final key = _contentKey;
    if (key != _lastKey) {
      // Leaving the screen a sub agent was opened from closes its page.
      if (_subFor != null && _subFor != key) {
        _subTask = null;
        _subFor = null;
      }
      _slideDir = (_tab - _lastTab).sign;
      _lastTab = _tab;
      _lastKey = key;
    }
    return PopScope(
      canPop: _atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: Colors.transparent,
            resizeToAvoidBottomInset: true,
            body: MuiBackground(
              child: Builder(
                builder: (context) {
                  final mq = MediaQuery.of(context);
                  final top = mq.padding.top;
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: MediaQuery(
                          // Content runs under the floating bar; lists pad by this.
                          data: mq.copyWith(padding: mq.padding.copyWith(top: top + 60)),
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onHorizontalDragUpdate: _swipeEnabled ? _onDragUpdate : null,
                            onHorizontalDragEnd: _swipeEnabled ? _onDragEnd : null,
                            onHorizontalDragCancel: _swipeEnabled ? () => setState(() => _dragDx = 0) : null,
                            child: AnimatedContainer(
                              duration: Duration(milliseconds: _dragDx == 0 ? 200 : 0),
                              curve: Curves.easeOutCubic,
                              transform: Matrix4.translationValues(_dragDx * 0.35, 0, 0),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 240),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder: _slide,
                                child: KeyedSubtree(
                                  key: ValueKey(_contentKey),
                                  child: switch (_tab) {
                                    0 => _chatTab(),
                                    _ => _projectsTab(),
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // A sub agent's page, over the screen it was opened from.
                      Positioned.fill(
                        child: MediaQuery(
                          data: mq.copyWith(padding: mq.padding.copyWith(top: top + 60)),
                          child: IgnorePointer(
                            ignoring: !subAgentOpen,
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 320),
                              reverseDuration: const Duration(milliseconds: 220),
                              transitionBuilder: subAgentTransition,
                              child: subAgentOpen
                                  ? SubAgentPage(
                                      key: ValueKey('sub-${_subTask!.callId}-${_subTask!.id}'),
                                      task: _subTask!,
                                      childId: _subChild,
                                    )
                                  : const SizedBox.shrink(key: ValueKey('no-sub')),
                            ),
                          ),
                        ),
                      ),
                      // Soft fade + blur behind the status bar and the floating bar.
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: top + 64,
                        child: IgnorePointer(child: TopFade(statusBar: top)),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: top,
                        child: MuiTopBar(
                          tab: _tab,
                          onTab: _onTab,
                          onTabLongPress: _onTabLongPress,
                          leading: _leading,
                          onLeading: _onLeading,
                          onSidebar: _sidebarIsFirst ? _onSidebar : null,
                          sidebarActive: _tab == 1 && _project != null && _pane == ProjectPane.files,
                          sidebarBack: _sidebarBackTooltip != null,
                          sidebarTooltip: _sidebarBackTooltip,
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: top + 62,
                        child: IgnorePointer(
                          child: AnimatedOpacity(
                            opacity: subAgentOpen ? 0 : 1,
                            duration: const Duration(milliseconds: 200),
                            child: const FloatingTitlePill(),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          if (_terminal.mounted)
            Offstage(
              offstage: !_terminal.visible,
              child: TickerMode(
                enabled: _terminal.visible,
                child: TerminalScreen(onClose: _closeTerminal),
              ),
            ),
        ],
      ),
    );
  }
}
