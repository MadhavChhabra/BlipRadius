import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'nav.dart';
import 'pins.dart';
import 'screens/api_hub_screen.dart';
import 'screens/changelog_screen.dart';
import 'screens/graph_screen.dart';
import 'screens/sources_screen.dart';
import 'theme.dart';
import 'util/file_upload.dart' as web_util;
import 'widgets.dart';
import 'widgets/global_search.dart';
import 'widgets/shortcuts_help.dart';

export 'nav.dart';

void main() {
  web_util.ownAddressBar();
  runApp(const ApiGuardApp());
}

class ApiGuardApp extends StatelessWidget {
  /// Only tests pass this; the shell owns its client in the app.
  final ApiClient? api;
  const ApiGuardApp({super.key, this.api});

  Route<void> _home() => PageRouteBuilder(
      settings: const RouteSettings(name: '/'), pageBuilder: (_, __, ___) => HomeShell(api: api));

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
        valueListenable: ThemeController.instance,
        builder: (context, mode, _) => MaterialApp(
          title: 'BlipRadius',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: mode,
          // Flutter would otherwise try to open a shared link as a named route and log an exception.
          onGenerateInitialRoutes: (_) => [_home()],
          onGenerateRoute: (_) => _home(),
        ),
      );
}

class _Place {
  final String label;
  final String slug;
  final IconData icon;
  const _Place(this.label, this.slug, this.icon);
}

const _places = [
  _Place('Estate', 'estate', Icons.hub_outlined),
  _Place('API hub', 'hub', Icons.api_outlined),
  _Place('Changelog', 'changelog', Icons.history_outlined),
  _Place('Sources', 'sources', Icons.source_outlined),
];

class HomeShell extends StatefulWidget {
  final ApiClient? api;
  const HomeShell({super.key, this.api});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late final ApiClient api = widget.api ?? ApiClient();

  int _index = Tabs.estate;
  HubTarget _hub = const HubTarget();
  String? _focus;

  /// Pages are built on first visit and then kept, so the map keeps its position and the hub its
  /// specs.
  final _visited = <int>{};
  bool _searchOpen = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKey);
    FocusState.instance.addListener(_onFocusState);
    ApiClient.apiKey = web_util.loadStoredApiKey();
    _applyHash(web_util.readLocationHash());
    web_util.onHashChange((hash) {
      // Writing the address fires this too; only a link or the back button brings something new.
      if (!mounted || hash == _hash) return;
      setState(() => _applyHash(hash));
    });
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    FocusState.instance.removeListener(_onFocusState);
    super.dispose();
  }

  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    final mod =
        HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    if (!mod) return false;
    if (event.logicalKey == LogicalKeyboardKey.keyK) {
      if (_searchOpen) return false;
      _search();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.slash) {
      showShortcutsHelp(context);
      return true;
    }
    return false;
  }

  // ---- address bar ----

  String get _hash {
    final parts = [_places[_index].slug];
    if (_index == Tabs.estate && _focus != null) parts.add(_focus!);
    if (_index == Tabs.apiHub && _hub.api != null) {
      parts.addAll([_hub.api!, _hub.view.slug]);
      if (_hub.endpoint != null) {
        parts.add(_hub.endpoint!);
        if (_hub.field != null) parts.add(_hub.field!);
      }
    }
    return '#/${parts.map(Uri.encodeComponent).join('/')}';
  }

  void _applyHash(String hash) {
    final List<String> parts;
    try {
      parts = hash
          .replaceFirst('#', '')
          .split('/')
          .where((p) => p.isNotEmpty)
          .map(Uri.decodeComponent)
          .toList();
    } on ArgumentError {
      return;
    }
    if (parts.isEmpty) return;
    // Links shared before the map became the home screen.
    final slug = switch (parts[0]) { 'home' || 'graph' => 'estate', final v => v };
    final index = _places.indexWhere((p) => p.slug == slug);
    if (index < 0) return;
    String? at(int i) => i < parts.length ? parts[i] : null;
    _index = index;
    if (index == Tabs.estate) _focus = at(1);
    if (index == Tabs.apiHub) {
      _hub = HubTarget(
          api: at(1), view: HubView.fromSlug(at(2)), endpoint: at(3), field: at(4));
    }
  }

  void _navigate(VoidCallback change) {
    setState(change);
    web_util.writeLocationHash(_hash);
  }

  void _onFocusState() {
    if (!mounted || FocusState.instance.api == _focus) return;
    _navigate(() => _focus = FocusState.instance.api);
  }

  // ---- moving around ----

  /// Choosing the place you are already in goes back to its start.
  void _go(int index) => _navigate(() {
        if (index == _index) {
          if (index == Tabs.estate) _focus = null;
          if (index == Tabs.apiHub) _hub = const HubTarget();
        }
        _index = index;
      });

  void _open(int index, {String? api, String? endpoint, String? field, bool check = false}) =>
      _navigate(() {
        _index = index;
        if (index == Tabs.estate) _focus = api;
        if (index == Tabs.apiHub) {
          _hub = HubTarget(
            api: api ?? (check ? _hub.api : null),
            view: check
                ? HubView.check
                : (field != null ? HubView.fields : HubView.connections),
            endpoint: endpoint,
            field: field,
          );
        }
      });

  void _checkChange() {
    final pinned = Pins.instance.pinned;
    _open(Tabs.apiHub,
        api: (_index == Tabs.estate ? _focus : null) ??
            _hub.api ??
            (pinned.isEmpty ? null : pinned.first),
        check: true);
  }

  Future<void> _search() async {
    _searchOpen = true;
    try {
      final hit = await showGlobalSearch(context, api);
      if (hit == null || !mounted) return;
      // An API picked from the map opens its blast radius.
      final onMap = _index == Tabs.estate && hit.endpoint == null;
      _open(onMap ? Tabs.estate : Tabs.apiHub,
          api: hit.api, endpoint: hit.endpoint, field: hit.field);
    } finally {
      _searchOpen = false;
    }
  }

  Future<void> _serverAccess() async {
    final key = await showDialog<String>(
        context: context, builder: (_) => _ServerAccessDialog(current: ApiClient.apiKey ?? ''));
    if (key == null || !mounted) return;
    ApiClient.apiKey = key.isEmpty ? null : key;
    web_util.storeApiKey(ApiClient.apiKey);
    setState(() {});
    api.invalidateGraph();
  }

  Widget _page(int index) => switch (index) {
        Tabs.apiHub => ApiHubScreen(
            api: api,
            open: _open,
            target: _hub,
            onTarget: (t) {
              // Picking an endpoint does not add a step to the back button.
              final sameView = t.api == _hub.api && t.view == _hub.view;
              setState(() => _hub = t);
              (sameView ? web_util.replaceLocationHash : web_util.writeLocationHash)(_hash);
            },
          ),
        Tabs.changelog => ChangelogScreen(api: api, open: _open),
        Tabs.sources => SourcesScreen(api: api, open: _open),
        _ => GraphScreen(api: api, open: _open, initialFocus: _focus),
      };

  String get _title => switch (_index) {
        Tabs.estate when _focus != null => '$_focus blast radius · BlipRadius',
        Tabs.apiHub when _hub.api != null => '${_hub.api} · BlipRadius',
        Tabs.estate => 'BlipRadius',
        _ => '${_places[_index].label} · BlipRadius',
      };

  @override
  Widget build(BuildContext context) {
    _visited.add(_index);
    return Title(
      title: _title,
      color: context.c.accent,
      child: LayoutBuilder(builder: (context, box) {
        final compact = box.maxWidth / _textScale(context) < 720;
        return Scaffold(
          body: Column(children: [
            _TopBar(
              index: _index,
              compact: compact,
              api: api,
              onSelect: _go,
              onSearch: _search,
              onServerAccess: _serverAccess,
              onCheckChange: _checkChange,
            ),
            Expanded(
              child: IndexedStack(
                index: _index,
                sizing: StackFit.expand,
                children: [
                  for (int i = 0; i < _places.length; i++)
                    _visited.contains(i)
                        ? _PageHost(active: i == _index, child: _page(i))
                        : const SizedBox.shrink(),
                ],
              ),
            ),
            if (compact) _BottomNav(index: _index, onSelect: _go),
          ]),
        );
      }),
    );
  }
}

/// Keeps a page alive but still while another is showing, and fades it in when it comes back.
class _PageHost extends StatefulWidget {
  final bool active;
  final Widget child;
  const _PageHost({required this.active, required this.child});

  @override
  State<_PageHost> createState() => _PageHostState();
}

class _PageHostState extends State<_PageHost> with SingleTickerProviderStateMixin {
  late final AnimationController _in =
      AnimationController(vsync: this, duration: AppMotion.base, value: 1);
  late final Animation<double> _fade = CurvedAnimation(parent: _in, curve: Curves.easeOut);

  @override
  void didUpdateWidget(covariant _PageHost old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active && !context.reduceMotion) _in.forward(from: 0);
  }

  @override
  void dispose() {
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _fade,
        child: TickerMode(
          enabled: widget.active,
          child: ExcludeFocus(excluding: !widget.active, child: widget.child),
        ),
      );
}

/// Enlarged text fills the bar like a narrower window would, so it has to fold at the same points.
double _textScale(BuildContext context) =>
    math.max(1, MediaQuery.textScalerOf(context).scale(14) / 14);

class _TopBar extends StatelessWidget {
  final int index;
  final bool compact;
  final ApiClient api;
  final ValueChanged<int> onSelect;
  final VoidCallback onSearch;
  final VoidCallback onServerAccess;
  final VoidCallback onCheckChange;

  const _TopBar({
    required this.index,
    required this.compact,
    required this.api,
    required this.onSelect,
    required this.onSearch,
    required this.onServerAccess,
    required this.onCheckChange,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      height: 57,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 20),
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth / _textScale(context);
        final wordmark = compact || w >= 860;
        final searchWidth = w >= 1240 ? 280.0 : (w >= 1020 ? 190.0 : 0.0);
        return Row(children: [
          Tappable(
            onTap: () => onSelect(Tabs.estate),
            tooltip: 'Estate map',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                ValueListenableBuilder<bool>(
                  valueListenable: ApiClient.syncing,
                  builder: (_, syncing, __) => BrandMark(size: 26, live: syncing),
                ),
                if (wordmark) ...[
                  const SizedBox(width: 9),
                  Text('BlipRadius',
                      style: context.t.section.copyWith(letterSpacing: -0.3)),
                ],
              ]),
            ),
          ),
          if (!compact) ...[
            SizedBox(width: w >= 1020 ? 20 : 8),
            for (int i = 0; i < _places.length; i++)
              _NavItem(
                  label: _places[i].label, selected: i == index, onTap: () => onSelect(i)),
          ],
          const Spacer(),
          _ServerStatus(api: api, compact: compact || w < 960),
          if (searchWidth > 0)
            _SearchField(width: searchWidth, onTap: onSearch)
          else
            IconButton(
                onPressed: onSearch,
                tooltip: 'Search  $modKey+K',
                icon: const Icon(Icons.search, size: 20)),
          const SizedBox(width: 4),
          const _ThemeButton(),
          _MoreMenu(onServerAccess: onServerAccess, shortcuts: !compact),
          const SizedBox(width: 8),
          if (compact)
            IconButton.filled(
              onPressed: onCheckChange,
              tooltip: 'Check a change',
              style: IconButton.styleFrom(
                  backgroundColor: c.accent, foregroundColor: c.onAccent),
              icon: const Icon(Icons.difference_outlined, size: 18),
            )
          else
            FilledButton.icon(
              onPressed: onCheckChange,
              icon: const Icon(Icons.difference_outlined),
              label: const Text('Check a change'),
            ),
        ]);
      }),
    );
  }
}

class _NavItem extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _NavItem({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      selected: selected,
      child: Stack(children: [
        SizedBox(
          height: 56,
          child: Center(
            child: Tappable(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text(label,
                    style: context.t.label.copyWith(
                        fontSize: 13.5, color: selected ? c.text : c.textMuted)),
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 0,
          child: AnimatedContainer(
            duration: AppMotion.base,
            curve: AppMotion.curve,
            height: 2,
            color: selected ? c.accent : c.accent.withOpacity(0),
          ),
        ),
      ]),
    );
  }
}

class _BottomNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelect;
  const _BottomNav({required this.index, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Row(children: [
            for (int i = 0; i < _places.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  child: Tappable(
                    onTap: () => onSelect(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(_places[i].icon,
                            size: 20, color: i == index ? c.accentText : c.textMuted),
                        const SizedBox(height: 3),
                        Text(_places[i].label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.t.caption.copyWith(
                                color: i == index ? c.accentText : c.textMuted,
                                fontWeight: i == index ? FontWeight.w600 : FontWeight.w400)),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Opens the search palette.
class _SearchField extends StatelessWidget {
  final double width;
  final VoidCallback onTap;
  const _SearchField({required this.width, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: true,
      label: 'Search',
      child: SizedBox(
        width: width,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.inset,
            borderRadius: BorderRadius.circular(AppRadius.control),
            border: Border.all(color: c.line),
          ),
          child: Tappable(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 7, 7),
              child: Row(children: [
                Icon(Icons.search, size: 17, color: c.textMuted),
                const SizedBox(width: 8),
                Expanded(
                    child: Text('Search',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.t.small.copyWith(height: 1.3))),
                KeyCap('$modKey K'),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeButton extends StatelessWidget {
  const _ThemeButton();

  static const _modes = [
    (ThemeMode.system, 'System', Icons.brightness_auto_outlined),
    (ThemeMode.light, 'Light', Icons.light_mode_outlined),
    (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final now = ThemeController.instance.value;
    return PopupMenuButton<ThemeMode>(
      tooltip: 'Theme',
      offset: const Offset(0, 40),
      icon: Icon(_modes.firstWhere((m) => m.$1 == now).$3, size: 19),
      onSelected: ThemeController.instance.choose,
      itemBuilder: (_) => [
        for (final (mode, label, icon) in _modes)
          PopupMenuItem(
            value: mode,
            height: 40,
            child: _MenuRow(icon: icon, label: label, checked: mode == now),
          ),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool checked;
  const _MenuRow({required this.icon, required this.label, this.checked = false});

  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icon, size: 18, color: checked ? context.c.accentText : context.c.textMuted),
        const SizedBox(width: 11),
        Expanded(
            child: Text(label,
                style: context.t.label
                    .copyWith(color: checked ? context.c.accentText : context.c.text))),
        if (checked) Icon(Icons.check, size: 17, color: context.c.accentText),
      ]);
}

class _MoreMenu extends StatelessWidget {
  final VoidCallback onServerAccess;
  final bool shortcuts;
  const _MoreMenu({required this.onServerAccess, required this.shortcuts});

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
        tooltip: 'More',
        offset: const Offset(0, 40),
        icon: const Icon(Icons.more_horiz, size: 20),
        onSelected: (run) => run(),
        itemBuilder: (_) => [
          PopupMenuItem(
              value: onServerAccess,
              height: 40,
              child: const _MenuRow(icon: Icons.vpn_key_outlined, label: 'Server access')),
          if (shortcuts)
            PopupMenuItem(
                value: () => showShortcutsHelp(context),
                height: 40,
                child:
                    const _MenuRow(icon: Icons.keyboard_outlined, label: 'Keyboard shortcuts')),
        ],
      );
}

/// Hidden while the server answers. Reloads the data when it comes back.
class _ServerStatus extends StatefulWidget {
  final ApiClient api;
  final bool compact;
  const _ServerStatus({required this.api, required this.compact});

  @override
  State<_ServerStatus> createState() => _ServerStatusState();
}

class _ServerStatusState extends State<_ServerStatus> {
  bool _offline = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _check();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    bool offline;
    try {
      offline = !(await widget.api.health()).up;
    } catch (e) {
      offline = describeApiError(e).offline;
    }
    if (!mounted || offline == _offline) return;
    setState(() => _offline = offline);
    if (!offline) widget.api.invalidateGraph();
  }

  @override
  Widget build(BuildContext context) {
    if (!_offline) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Tappable(
        onTap: _check,
        tooltip: "Can't reach the BlipRadius server. Click to try again.",
        child: widget.compact
            ? Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(Icons.cloud_off_outlined, size: 19, color: context.c.breaking))
            : const Tag('Server offline',
                tone: Tone.breaking, icon: Icons.cloud_off_outlined),
      ),
    );
  }
}

class _ServerAccessDialog extends StatefulWidget {
  final String current;
  const _ServerAccessDialog({required this.current});

  @override
  State<_ServerAccessDialog> createState() => _ServerAccessDialogState();
}

class _ServerAccessDialogState extends State<_ServerAccessDialog> {
  late final TextEditingController _key = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _key.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Server access'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
                'Only needed if your BlipRadius server asks for an API key. '
                'The key is stored in this browser and nowhere else.',
                style: context.t.body),
            const SizedBox(height: 16),
            TextField(
              controller: _key,
              autofocus: true,
              obscureText: true,
              onSubmitted: (_) => _save(),
              decoration: const InputDecoration(labelText: 'API key'),
            ),
          ]),
        ),
        actions: [
          if (widget.current.isNotEmpty)
            TextButton(
                onPressed: () => Navigator.pop(context, ''), child: const Text('Remove key')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}
