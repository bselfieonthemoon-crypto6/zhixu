import 'customer_review.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'account.dart';
import 'customer_support.dart';
import 'personal_center.dart';
import 'resource_management.dart';
import 'promotion_center.dart';
import 'promotion_links.dart';
import 'page_location_native.dart'
    if (dart.library.js_interop) 'page_location_web.dart';
import 'collections.dart';
import 'tasks_page.dart';
import 'gallery.dart';
import 'studio_api.dart';
import 'studio_theme.dart';
import 'workbench.dart';

enum _Destination {
  home,
  work,
  tools,
  records,
  account,
  tasks,
  styles,
  materials,
  billing,
  settings,
  promotion,
  support,
  resources,
  resourceStyles,
  resourceMaterials,
  prompts,
  briefs,
  genes,
}

void main() {
  configureStudioPages();
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    StudioEntry(api: StudioApi(), initialPage: kIsWeb ? Uri.base.fragment : ''),
  );
}

class StudioEntry extends StatefulWidget {
  const StudioEntry({
    super.key,
    required this.api,
    required this.initialPage,
    this.watch = watchStudioPage,
  });
  final StudioApi api;
  final String initialPage;
  final VoidCallback Function(ValueChanged<String>) watch;
  @override
  State<StudioEntry> createState() => _StudioEntryState();
}

class _StudioEntryState extends State<StudioEntry> {
  static final reviewRoute = RegExp(r'^/?review/([0-9a-f]{48})$');
  late String page = widget.initialPage;
  late final VoidCallback stopWatching;

  @override
  void initState() {
    super.initState();
    stopWatching = widget.watch((next) {
      final priorToken = reviewRoute.firstMatch(page)?.group(1);
      final nextToken = reviewRoute.firstMatch(next)?.group(1);
      // StudioHome handles navigation within the signed-in workspace.
      if (priorToken != nextToken) setState(() => page = next);
    });
  }

  @override
  void dispose() {
    stopWatching();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final token = reviewRoute.firstMatch(page)?.group(1);
    return StudioApp(
      key: ValueKey(token),
      home: token != null
          ? CustomerReviewPage(widget.api, token)
          : StudioHome(
              api: widget.api,
              initialPage: page,
              initialInvite: kIsWeb ? PromotionInvite.fromUri(Uri.base) : null,
            ),
    );
  }
}

class StudioHome extends StatefulWidget {
  final StudioApi api;
  final String initialPage;
  final PromotionInvite? initialInvite;
  const StudioHome({
    super.key,
    required this.api,
    this.initialPage = '',
    this.initialInvite,
  });
  @override
  State<StudioHome> createState() => _StudioHomeState();
}

class _StudioHomeState extends State<StudioHome> {
  var controller = WorkbenchController();
  late _Destination section;
  int identity = 0;
  bool restored = false;
  late PromotionInvite? invite;
  late bool openingInvite;
  void clearInvite() {
    clearStudioInvite();
    invite = null;
  }

  void signedIn() {
    clearInvite();
    if (mounted) setState(() => identity++);
  }

  PickedFileData? imported;
  Future<bool>? loggingIn;
  static const labels = [
    '首页',
    '创作台',
    '工具',
    '生成记录',
    '我的',
    '任务中心',
    '款式管理',
    '素材库',
    '套餐与积分',
    '个人设置',
    '推广中心',
    '在线客服',
    '资源管理',
    '款式管理',
    '素材管理',
    '提示词管理',
    '设计 Brief 管理',
    '系列基因库管理',
  ];
  static const titles = [
    '工作概览',
    '创作台',
    '创作工具',
    '生成记录',
    '个人中心',
    '任务中心',
    '款式管理',
    '素材库',
    '套餐与积分',
    '个人设置',
    '推广中心',
    '在线客服',
    '资源管理',
    '款式管理',
    '素材管理',
    '提示词管理',
    '设计 Brief 管理',
    '系列基因库管理',
  ];
  static const icons = [
    Icons.home_outlined,
    Icons.crop_free,
    Icons.grid_view_outlined,
    Icons.folder_open_outlined,
    Icons.person_outline,
    Icons.pending_actions,
    Icons.checkroom,
    Icons.collections_bookmark_outlined,
    Icons.account_balance_wallet_outlined,
    Icons.manage_accounts_outlined,
    Icons.campaign_outlined,
    Icons.support_agent,
    Icons.folder_copy_outlined,
    Icons.checkroom,
    Icons.collections_outlined,
    Icons.chat_bubble_outline,
    Icons.assignment_outlined,
    Icons.layers_outlined,
  ];
  late final VoidCallback stopWatching;
  final previousPages = <_Destination>[];
  _Destination? parentOf(_Destination d) => switch (d) {
    _Destination.billing ||
    _Destination.promotion ||
    _Destination.support ||
    _Destination.settings ||
    _Destination.tasks ||
    _Destination.resources => _Destination.account,
    _Destination.resourceStyles ||
    _Destination.resourceMaterials ||
    _Destination.prompts ||
    _Destination.briefs ||
    _Destination.genes => _Destination.resources,
    _Destination.styles || _Destination.materials => _Destination.records,
    _Destination.home ||
    _Destination.work ||
    _Destination.tools ||
    _Destination.records ||
    _Destination.account => null,
  };
  String pathOf(_Destination d) => parentOf(d) == _Destination.resources
      ? 'account/resources/${switch (d) {
          _Destination.resourceStyles => 'styles',
          _Destination.resourceMaterials => 'materials',
          _ => d.name,
        }}'
      : parentOf(d) == _Destination.account
      ? 'account/${d.name}'
      : d.name;

  void returnToParent() {
    final parent = parentOf(section);
    if (parent == null) return;
    if (!kIsWeb && previousPages.isNotEmpty && previousPages.last == parent) {
      previousPages.removeLast();
    }
    setState(() => section = parent);
    returnToStudioPage(pathOf(parent));
  }

  _Destination? parse(String raw) {
    final name = raw.replaceFirst(RegExp(r'^/'), '');
    if (name == 'workbench') return _Destination.work;
    if (name == 'history') return _Destination.records;
    if (name.isEmpty) return _Destination.home;
    for (final d in _Destination.values) {
      if (pathOf(d) == name) return d;
    }
    return _Destination.values.where((d) => d.name == name).firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    invite = widget.initialInvite;
    section = parse(widget.initialPage) ?? _Destination.home;
    if (invite != null &&
        (section == _Destination.home || widget.initialPage.isEmpty))
      section = _Destination.account;
    openingInvite = invite != null && section == _Destination.account;
    if (section != _Destination.home) {
      final parent = parentOf(section);
      if (parent == _Destination.resources)
        previousPages.add(_Destination.account);
      previousPages.add(parent ?? _Destination.home);
    }
    publishStudioPage(pathOf(section), replace: true);
    stopWatching = watchStudioPage((raw) {
      final d = parse(raw);
      if (mounted && d != null && section != d) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        setState(() => section = d);
      }
    });
    widget.api.onExpired = _logout;
    widget.api.onLoginRequired = _signIn;
    restore();
  }

  Future<void> restore() async {
    try {
      await widget.api.restore();
      if (widget.api.signedIn) {
        clearInvite();
        openingInvite = false;
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('暂时无法连接账户，可以先浏览工具。')));
    } finally {
      if (mounted) {
        setState(() => restored = true);
        if (openingInvite) {
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted || !openingInvite) return;
            await _signIn(register: true);
            if (mounted) setState(() => openingInvite = false);
          });
        }
      }
    }
  }

  Future<bool> _signIn({bool? register}) async {
    if (!mounted) return false;
    if (widget.api.signedIn) return true;
    if (loggingIn != null) return loggingIn!;
    final next = Navigator.of(context)
        .push<bool>(
          PageRouteBuilder<bool>(
            fullscreenDialog: true,
            transitionDuration: const Duration(milliseconds: 300),
            reverseTransitionDuration: const Duration(milliseconds: 240),
            transitionsBuilder: (context, animation, secondary, child) =>
                SlideTransition(
                  position:
                      Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
                          .chain(CurveTween(curve: Curves.easeOutCubic))
                          .animate(animation),
                  child: child,
                ),
            pageBuilder: (c, animation, secondary) => AuthPage(
              api: widget.api,
              invite: invite,
              register: register,
              onRegistered: clearInvite,
              onLogin: () => Navigator.pop(c, true),
            ),
          ),
        )
        .then((r) => r == true && widget.api.signedIn);
    loggingIn = next;
    try {
      final result = await next;
      if (mounted && result) signedIn();
      return result;
    } finally {
      loggingIn = null;
    }
  }

  void _logout() {
    if (!mounted) return;
    // Detail routes and dialogs can outlive the shell that opened them.
    Navigator.of(context).popUntil((route) => route.isFirst);
    clearInvite();
    previousPages.clear();
    publishStudioPage(_Destination.home.name, replace: true);
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    setState(() {
      controller = WorkbenchController();
      identity++;
      imported = null;
      section = _Destination.home;
    });
  }

  void go(_Destination d) {
    if (!mounted || section == d) return;
    if (parentOf(section) == d) {
      returnToParent();
      return;
    }
    if (!kIsWeb) previousPages.add(section);
    setState(() => section = d);
    publishStudioPage(pathOf(d));
  }

  void named(String d) {
    final dest = _Destination.values.where((v) => v.name == d).firstOrNull;
    if (dest != null) go(dest);
  }

  Future<bool> openTaskWork(
    String id, {
    String? restoreJobId,
    bool resume = false,
  }) async {
    if (restoreJobId != null) {
      await controller.prepareTaskRecovery(id);
      if (resume
          ? !controller.supportsTaskResume(restoreJobId)
          : !controller.supportsTaskRestore(restoreJobId))
        return false;
    }
    final ok = await controller.openTaskWorkspace(
      id,
      restoreJobId: restoreJobId,
      resume: resume,
    );
    if (ok && mounted) go(_Destination.work);
    return ok;
  }

  void useResult(PickedFileData data) {
    setState(() => imported = data);
    go(_Destination.work);
  }

  @override
  void dispose() {
    stopWatching();
    widget.api.onExpired = null;
    widget.api.onLoginRequired = null;
    super.dispose();
  }

  Widget brand({bool onDark = false}) {
    final foreground = onDark ? StudioStyle.onDark : StudioStyle.ink;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          'assets/icons/zhixu-mark.png',
          width: 32,
          height: 32,
          excludeFromSemantics: true,
        ),
        const SizedBox(width: 8),
        Text(
          '织序',
          style: TextStyle(
            color: foreground,
            fontWeight: FontWeight.w700,
            fontSize: 24,
          ),
        ),
      ],
    );
  }

  Widget sidebarItem(_Destination destination) {
    final active =
        destination == section ||
        (destination == _Destination.account &&
            (parentOf(section) == destination ||
                parentOf(section) == _Destination.resources));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: ListTile(
        dense: true,
        minTileHeight: 44,
        contentPadding: const EdgeInsets.symmetric(horizontal: 13),
        horizontalTitleGap: 10,
        minLeadingWidth: 20,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        iconColor: StudioStyle.onDarkMuted,
        textColor: StudioStyle.onDark,
        selectedColor: StudioStyle.ink,
        selectedTileColor: StudioStyle.lime,
        selected: active,
        leading: Icon(icons[destination.index], size: 19),
        title: Text(
          titles[destination.index],
          style:
              (active
                      ? Theme.of(context).textTheme.labelLarge
                      : Theme.of(context).textTheme.bodyMedium)
                  ?.copyWith(
                    color: active ? StudioStyle.ink : StudioStyle.onDark,
                  ),
        ),
        onTap: () => go(destination),
      ),
    );
  }

  Widget sidebar() => SizedBox(
    width: 192,
    child: Material(
      color: StudioStyle.navDark,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final separator = Divider(
              height: 24,
              color: StudioStyle.onDark.withValues(alpha: .16),
              indent: 10,
              endIndent: 10,
            );
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 20, 8, 22),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: brand(onDark: true),
                          ),
                        ),
                        for (final dest in const [
                          _Destination.home,
                          _Destination.work,
                          _Destination.tools,
                        ])
                          sidebarItem(dest),
                        separator,
                        for (final dest in const [
                          _Destination.records,
                          _Destination.styles,
                          _Destination.materials,
                        ])
                          sidebarItem(dest),
                      ],
                    ),
                    Column(
                      children: [separator, sidebarItem(_Destination.account)],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget header(bool wide) => Container(
    constraints: const BoxConstraints(minHeight: 58),
    padding: EdgeInsets.symmetric(horizontal: wide ? 24 : 12, vertical: 5),
    color: StudioStyle.surface,
    child: Row(
      children: [
        if (parentOf(section) case final parent?) ...[
          TextButton.icon(
            onPressed: returnToParent,
            icon: const Icon(Icons.arrow_back, size: 18),
            label: Text('返回${titles[parent.index]}'),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: parentOf(section) != null
                  ? const SizedBox.shrink()
                  : wide
                  ? Row(
                      children: [
                        Text(
                          '织序工作室',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: StudioStyle.muted),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Icon(
                            Icons.chevron_right,
                            color: StudioStyle.muted,
                            size: 14,
                          ),
                        ),
                        Text(
                          titles[section.index],
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ],
                    )
                  : brand(),
            ),
          ),
        ),
        if (section == _Destination.tools || section == _Destination.work)
          OutlinedButton.icon(
            onPressed: restored ? controller.openWorkspaces : null,
            icon: const Icon(Icons.layers_outlined, size: 16),
            label: ValueListenableBuilder<int?>(
              valueListenable: controller.count,
              builder: (_, count, _) =>
                  Text(count == null ? '工作页' : '工作页 · $count'),
            ),
          ),
      ],
    ),
  );
  Widget guest() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.account_circle_outlined, size: 40),
        const SizedBox(height: 12),
        Text(
          section == _Destination.records
              ? '登录后查看你的云端生成记录'
              : '登录后查看${titles[section.index]}',
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _signIn, child: const Text('登录 / 注册')),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    if (openingInvite) return const Scaffold();
    final wide = StudioStyle.usesSidebar(context);
    final signed = widget.api.signedIn;
    final studio = [
      _Destination.home,
      _Destination.work,
      _Destination.tools,
    ].contains(section);
    final work = restored
        ? Workbench(
            key: ValueKey(identity),
            controller: controller,
            api: widget.api,
            onHistory: () => go(_Destination.records),
            onNavigate: named,
            visible: studio,
            section: section == _Destination.tools
                ? 1
                : section == _Destination.work
                ? 0
                : Workbench.overviewSection,
            onSection: (s) =>
                go(s == 1 ? _Destination.tools : _Destination.work),
            importedResult: imported,
            onImportConsumed: () => setState(() => imported = null),
          )
        : const Center(child: CircularProgressIndicator.adaptive());
    final content = Column(
      children: [
        header(wide),
        Expanded(
          child: IndexedStack(
            index: studio ? 0 : 1,
            children: [
              work,
              if (!studio && !restored)
                const Center(child: CircularProgressIndicator.adaptive())
              else if (section == _Destination.promotion && !signed)
                PromotionWelcome(
                  onRegister: () => _signIn(register: true),
                  onLogin: () => _signIn(register: false),
                )
              else if (!studio &&
                  section != _Destination.account &&
                  section != _Destination.support &&
                  !signed)
                guest()
              else
                switch (section) {
                  _Destination.records => GalleryPage(
                    onCollection: named,
                    api: widget.api,
                    onContinue: useResult,
                  ),
                  _Destination.account => PersonalCenter(
                    openWorkspace: openTaskWork,
                    onContinue: useResult,
                    key: ValueKey(identity),
                    api: widget.api,
                    onResources: () => go(_Destination.resources),
                    onBilling: () => go(_Destination.billing),
                    onTasks: () => go(_Destination.tasks),
                    onSettings: () => go(_Destination.settings),
                    onSupport: () => go(_Destination.support),
                    onSignIn: _signIn,
                    onPromotion: () => go(_Destination.promotion),
                  ),
                  _Destination.support => CustomerSupport(
                    key: ValueKey(identity),
                    api: widget.api,
                    onSignIn: _signIn,
                  ),
                  _Destination.promotion => PromotionCenter(
                    key: ValueKey(identity),
                    api: widget.api,
                  ),
                  _Destination.settings || _Destination.billing => AccountPage(
                    key: ValueKey(section),
                    api: widget.api,
                    onLogout: _logout,
                    billingOnly: section == _Destination.billing,
                    onPromotion: () => go(_Destination.promotion),
                  ),
                  _Destination.resources => ResourceHub(
                    open: (kind) => go(switch (kind) {
                      ResourceKind.styles => _Destination.resourceStyles,
                      ResourceKind.materials => _Destination.resourceMaterials,
                      ResourceKind.prompts => _Destination.prompts,
                      ResourceKind.briefs => _Destination.briefs,
                      ResourceKind.genes => _Destination.genes,
                    }),
                  ),
                  _Destination.prompts ||
                  _Destination.briefs ||
                  _Destination.genes => ResourceLibrary(
                    key: ValueKey((identity, section)),
                    api: widget.api,
                    kind: ResourceKind.values.byName(section.name),
                  ),
                  _Destination.styles ||
                  _Destination.resourceStyles ||
                  _Destination.resourceMaterials ||
                  _Destination.materials => CollectionPage(
                    key: ValueKey(section),
                    api: widget.api,
                    onContinue: useResult,
                    pageTitle: section == _Destination.resourceMaterials
                        ? '素材管理'
                        : null,
                    fixedKind:
                        section == _Destination.styles ||
                            section == _Destination.resourceStyles
                        ? 'style'
                        : 'material',
                  ),
                  _Destination.tasks => TasksPage(
                    api: widget.api,
                    onContinue: useResult,
                    openWorkspace: openTaskWork,
                  ),
                  _ => const SizedBox.shrink(),
                },
            ],
          ),
        ),
      ],
    );
    final scaffold = PopScope(
      canPop: kIsWeb || previousPages.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted && previousPages.isNotEmpty)
          setState(() => section = previousPages.removeLast());
      },
      child: Scaffold(
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarColor: StudioStyle.surface,
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
            systemStatusBarContrastEnforced: false,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: MediaQuery.paddingOf(context).top,
                child: const ColoredBox(color: StudioStyle.surface),
              ),
              SafeArea(
                child: Row(
                  children: [
                    if (wide) sidebar(),
                    Expanded(child: content),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: wide || parentOf(section) != null
            ? null
            : NavigationBar(
                height: 66,
                selectedIndex: section.index,
                onDestinationSelected: (v) => go(_Destination.values[v]),
                destinations: [
                  for (final (i, name) in labels.take(5).indexed)
                    NavigationDestination(
                      icon: Icon(icons[i], size: 21),
                      label: name,
                    ),
                ],
              ),
      ),
    );
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS)
      return scaffold;
    return PlatformMenuBar(
      menus: [
        const PlatformMenu(
          label: '织序',
          menus: [
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.about),
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.hide),
            PlatformProvidedMenuItem(type: PlatformProvidedMenuItemType.quit),
          ],
        ),
        PlatformMenu(
          label: '工作台',
          menus: [
            for (final (i, label) in labels.take(5).indexed)
              PlatformMenuItem(
                label: label,
                shortcut: CharacterActivator(i == 0 ? '0' : '$i', meta: true),
                onSelected: () => go(_Destination.values[i]),
              ),
            PlatformMenuItem(
              label: '切换工作页',
              onSelected: restored ? controller.openWorkspaces : null,
            ),
          ],
        ),
        PlatformMenu(
          label: '编辑',
          menus: [
            for (final (label, key, intent, shift)
                in const <(String, LogicalKeyboardKey, Intent, bool)>[
                  (
                    '撤销',
                    LogicalKeyboardKey.keyZ,
                    UndoTextIntent(SelectionChangedCause.keyboard),
                    false,
                  ),
                  (
                    '重做',
                    LogicalKeyboardKey.keyZ,
                    RedoTextIntent(SelectionChangedCause.keyboard),
                    true,
                  ),
                  (
                    '剪切',
                    LogicalKeyboardKey.keyX,
                    CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
                    false,
                  ),
                  (
                    '复制',
                    LogicalKeyboardKey.keyC,
                    CopySelectionTextIntent.copy,
                    false,
                  ),
                  (
                    '粘贴',
                    LogicalKeyboardKey.keyV,
                    PasteTextIntent(SelectionChangedCause.keyboard),
                    false,
                  ),
                  (
                    '全选',
                    LogicalKeyboardKey.keyA,
                    SelectAllTextIntent(SelectionChangedCause.keyboard),
                    false,
                  ),
                ])
              PlatformMenuItem(
                label: label,
                shortcut: SingleActivator(key, meta: true, shift: shift),
                onSelected: () {
                  final target = FocusManager.instance.primaryFocus?.context;
                  if (target != null) Actions.maybeInvoke(target, intent);
                },
              ),
          ],
        ),
        const PlatformMenu(
          label: '窗口',
          menus: [
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.minimizeWindow,
            ),
            PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.toggleFullScreen,
            ),
          ],
        ),
      ],
      child: scaffold,
    );
  }
}
