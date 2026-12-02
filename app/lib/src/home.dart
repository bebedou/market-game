import 'package:flutter/material.dart';

import 'controller.dart';
import 'format.dart';
import 'l10n.dart';
import 'screens/books.dart';
import 'screens/businesses.dart';
import 'screens/exchange.dart';
import 'screens/finance.dart';
import 'screens/guide.dart';
import 'screens/holding.dart';
import 'screens/shop.dart';
import 'screens/world.dart';
import 'theme.dart';
import 'visuals.dart';
import 'widgets.dart';

/// The tabs, in order: the holding at a glance, its businesses, money and
/// deals, the world outside, the stock market, and the books of the store
/// picked.
enum HomeTab { holding, shop, finance, world, market, books }

/// Switches to [tab]; with [part], to the Businesses tab's store picked,
/// at that part.
typedef OpenTab = void Function(HomeTab tab, {ShopPart? part});

/// The game: a tab per area, the clock at the bottom, and the changes
/// waiting for the next day above it.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller, this.notice});

  final SimulationController controller;

  /// Shown once on opening.
  final String? notice;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  HomeTab _tab = HomeTab.holding;

  /// The pages opened in each tab, the latest last.
  final _pages = {for (final tab in HomeTab.values) tab: <SubPage>[]};

  /// The pages gone back from in each tab, the one to return to first last.
  final _ahead = {for (final tab in HomeTab.values) tab: <SubPage>[]};
  late final AppLifecycleListener _lifecycle;
  GameAlert? _latestAlert;
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  SimulationController get _game => widget.controller;

  @override
  void initState() {
    super.initState();
    _latestAlert = _game.alerts.firstOrNull;
    _game.addListener(_onChange);
    // Leaving the app pauses the clock and saves.
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _game.pause();
        _game.save();
      },
    );
    if (widget.notice case final notice?) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _messenger.currentState?.showSnackBar(
          SnackBar(content: Text(notice)),
        ),
      );
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _game.removeListener(_onChange);
    super.dispose();
  }

  /// Shows the news that paused the clock, wherever the player is.
  void _onChange() {
    final alerts = _game.alerts;
    final latest = alerts.firstOrNull;
    if (identical(latest, _latestAlert)) return;
    final fresh = alerts.takeWhile((alert) => !identical(alert, _latestAlert));
    _latestAlert = latest;
    final pausing = fresh.where((alert) => _game.pauseOn.contains(alert.kind));
    if (pausing.isEmpty) return;
    final more = pausing.length - 1;
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            more > 0
                ? tr('home.andMore', {
                    'message': pausing.first.message,
                    'more': more,
                  })
                : pausing.first.message,
          ),
          action: SnackBarAction(
            label: tr('home.allNews'),
            onPressed: () => showAlerts(context, _game),
          ),
        ),
      );
  }

  void _open(HomeTab tab, {ShopPart? part}) => setState(() {
    _tab = tab;
    _pages[tab]!.clear();
    _ahead[tab]!.clear();
    if (part == null) return;
    if (_game.store case final store?) {
      final shown = ValueNotifier(part);
      _pages[tab]!.add((
        title: _game.storeName(store.id),
        build: (_) => [ShopScreen(part: shown)],
        whole: true,
      ));
    }
  });

  /// From the tabs: the tab as it was left, or back to its start if it is
  /// the one shown.
  void _pick(HomeTab tab) => setState(() {
    if (tab == _tab) {
      _ahead[tab]!.addAll(_pages[tab]!.reversed);
      _pages[tab]!.clear();
    }
    _tab = tab;
  });

  void _push(SubPage page) => setState(() {
    _pages[_tab]!.add(page);
    _ahead[_tab]!.clear();
  });

  void _pop() => setState(() => _ahead[_tab]!.add(_pages[_tab]!.removeLast()));

  /// Returns to the page last gone back from.
  void _next() => setState(() => _pages[_tab]!.add(_ahead[_tab]!.removeLast()));

  @override
  Widget build(BuildContext context) => GameScope(
    controller: _game,
    child: SubPages(
      open: _push,
      child: PopScope(
        // Back closes the page opened in the tab before leaving the game.
        canPop: _pages[_tab]!.isEmpty,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _pop();
        },
        child: ScaffoldMessenger(
          key: _messenger,
          child: Builder(
            builder: (context) {
              final game = context.game;
              final company = game.company;
              final store = game.store;
              final theme = Theme.of(context);
              final ledger = Ledger.of(context);
              // The books, and a store's page in Businesses, are the store
              // picked, which the title switches; otherwise Businesses names
              // the page open in it.
              final top = _pages[_tab]!.lastOrNull;
              final picked =
                  _tab == HomeTab.books ||
                  _tab == HomeTab.shop && (top?.whole ?? false);
              final switchable = picked && game.myStores.length > 1;
              final small = theme.textTheme.bodySmall;
              final title = switch (_tab) {
                HomeTab.holding => game.holdingName ?? tr('home.yourHolding'),
                HomeTab.finance => tr('home.tabs.finance'),
                HomeTab.world => tr('home.theWorld'),
                HomeTab.market => tr('home.tabs.market'),
                HomeTab.shop when !picked =>
                  top?.title ?? tr('home.tabs.businesses'),
                HomeTab.shop || HomeTab.books =>
                  store != null
                      ? game.storeName(store.id)
                      : company != null
                      ? game.companyName(company.id)
                      : tr('common.noCompany'),
              };
              return Scaffold(
                appBar: AppBar(
                  // The one way back: out of a page opened in the tab, or
                  // from the tab itself to the main menu.
                  leading: _pages[_tab]!.isEmpty
                      ? null
                      : BackButton(onPressed: _pop),
                  titleSpacing: 16,
                  title: InkWell(
                    onTap: switchable
                        ? () => showStorePicker(context, game)
                        : null,
                    child: Row(
                      children: [
                        if (picked && store != null) ...[
                          TradeMark(
                            ledger.trade(
                              game.content.formats[store.format.index],
                            ),
                            size: 12,
                          ),
                          const SizedBox(width: 10),
                        ],
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, overflow: TextOverflow.ellipsis),
                              if (!picked)
                                AnimatedMoney(
                                  game.netWorth,
                                  prefix: tr('home.netWorthPrefix'),
                                  style: small,
                                )
                              else if (company != null)
                                AnimatedMoney(
                                  company.cash,
                                  prefix: game.myStores.length > 1
                                      ? tr('home.companyCashPrefix', {
                                          'company': game.companyName(
                                            company.id,
                                          ),
                                        })
                                      : tr('home.cashPrefix'),
                                  style: small,
                                ),
                            ],
                          ),
                        ),
                        if (switchable) const Icon(Icons.arrow_drop_down),
                      ],
                    ),
                  ),
                  actions: [
                    if (_ahead[_tab]!.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.arrow_forward),
                        tooltip: tr('common.next'),
                        onPressed: _next,
                      ),
                    IconButton(
                      icon: Badge(
                        isLabelVisible: game.alerts.isNotEmpty,
                        smallSize: 8,
                        child: const Icon(Icons.notifications_outlined),
                      ),
                      tooltip: tr('common.news'),
                      onPressed: () => showAlerts(context, game),
                    ),
                    _Menu(game: game),
                  ],
                ),
                body: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween(
                        begin: const Offset(0.03, 0),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(
                    key: ValueKey('${_tab.name} ${_pages[_tab]!.length}'),
                    child: switch (_pages[_tab]!) {
                      [] => switch (_tab) {
                        HomeTab.holding => HoldingScreen(onOpen: _open),
                        HomeTab.shop => BusinessesScreen(onOpen: _open),
                        HomeTab.finance => const FinanceScreen(),
                        HomeTab.world => const WorldScreen(),
                        HomeTab.market => const ExchangeScreen(),
                        HomeTab.books => const BooksScreen(),
                      },
                      [..., final page] => _PageFrame(page: page),
                    },
                  ),
                ),
                bottomNavigationBar: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child: game.pending.isNotEmpty
                          ? const _PendingBar()
                          : const SizedBox(width: double.infinity),
                    ),
                    const _ClockBar(),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: ledger.ink, width: 2),
                        ),
                      ),
                      child: LayoutBuilder(
                        builder: (context, bar) => Theme(
                          data: _labelsFitting(context, bar.maxWidth),
                          child: NavigationBar(
                            selectedIndex: _tab.index,
                            onDestinationSelected: (i) =>
                                _pick(HomeTab.values[i]),
                            destinations: [
                              NavigationDestination(
                                icon: Icon(Icons.account_balance_outlined),
                                label: tr('home.tabs.holding'),
                              ),
                              NavigationDestination(
                                icon: Icon(Icons.storefront_outlined),
                                label: tr('home.tabs.businesses'),
                              ),
                              NavigationDestination(
                                icon: Icon(Icons.payments_outlined),
                                label: tr('home.tabs.finance'),
                              ),
                              NavigationDestination(
                                icon: Icon(Icons.public_outlined),
                                label: tr('home.tabs.world'),
                              ),
                              NavigationDestination(
                                icon: Icon(Icons.candlestick_chart_outlined),
                                label: tr('home.tabs.market'),
                              ),
                              NavigationDestination(
                                icon: Icon(Icons.menu_book_outlined),
                                label: tr('home.tabs.books'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

/// The theme, with the tab bar's labels made small enough that the widest,
/// selected, fits on one line in its tab of a bar [width] wide: a narrow
/// phone or a long word (Investments, Inversiones) would otherwise break it.
ThemeData _labelsFitting(BuildContext context, double width) {
  final theme = Theme.of(context);
  final labels = theme.navigationBarTheme.labelTextStyle;
  // The bar's labels inherit its text style, letter spacing included.
  final base = theme.textTheme.bodyMedium ?? const TextStyle();
  TextStyle? styleOf(Set<WidgetState> states) {
    final style = labels?.resolve(states);
    return style == null ? null : base.merge(style);
  }

  final selected = styleOf({WidgetState.selected});
  if (selected?.fontSize == null || !width.isFinite) return theme;
  var widest = 0.0;
  const tabs = ['holding', 'businesses', 'finance', 'world', 'market', 'books'];
  for (final tab in tabs) {
    final painter = TextPainter(
      text: TextSpan(text: tr('home.tabs.$tab'), style: selected),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    if (painter.width > widest) widest = painter.width;
    painter.dispose();
  }
  // A pixel spare for rounding.
  final room = width / HomeTab.values.length - 1;
  if (widest <= room) return theme;
  final scale = room / widest;
  return theme.copyWith(
    navigationBarTheme: theme.navigationBarTheme.copyWith(
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final style = styleOf(states)!;
        return style.copyWith(
          fontSize: style.fontSize! * scale,
          letterSpacing: (style.letterSpacing ?? 0) * scale,
        );
      }),
    ),
  );
}

/// A page opened within a tab: its sections.
class _PageFrame extends StatelessWidget {
  const _PageFrame({required this.page});

  final SubPage page;

  // Laid out whole rather than lazily: pages are short, and a lazy list
  // trips the framework's semantics when a dialog over it closes.
  @override
  Widget build(BuildContext context) => page.whole
      ? page.build(context).single
      : SingleChildScrollView(
          key: PageStorageKey('page ${page.title}'),
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: page.build(context),
          ),
        );
}

/// The date, the economy, and the clock's controls. While the clock runs, a
/// line fills as each day passes.
class _ClockBar extends StatelessWidget {
  const _ClockBar();

  @override
  Widget build(BuildContext context) {
    final game = context.game;
    final theme = Theme.of(context);
    final regime = game
        .content
        .macro
        .regimes[game.view.economy(game.homeCountry).regime.index];
    final running = game.speed != Speed.paused;
    return Material(
      color: theme.colorScheme.surface,
      shape: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 3,
            child: running
                ? TweenAnimationBuilder<double>(
                    key: ValueKey(game.today),
                    tween: Tween(begin: 0, end: 1),
                    duration: game.speed.interval,
                    builder: (context, value, _) => LinearProgressIndicator(
                      value: value,
                      minHeight: 3,
                      backgroundColor: Colors.transparent,
                    ),
                  )
                : null,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween(
                              begin: const Offset(0, 0.4),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.centerLeft,
                          children: [?current],
                        ),
                        // Shrunk rather than wrapped, where the words are long.
                        child: FittedBox(
                          key: ValueKey(game.today),
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            longDate(game.today),
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                      ),
                      if (game.stopped case (:final day, error: _))
                        Text(
                          tr('home.stopped', {'date': shortDate(day)}),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Ledger.of(context).loss,
                          ),
                        )
                      else
                        Row(
                          children: [
                            TradeMark(regimeColor(regime), size: 7),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                regime.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                IconButton.filled(
                  tooltip: running ? tr('home.pause') : tr('home.play'),
                  onPressed: game.stopped != null
                      ? null
                      : () => game.setSpeed(
                          running ? Speed.paused : Speed.normal,
                        ),
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (child, animation) =>
                        ScaleTransition(scale: animation, child: child),
                    child: Icon(
                      running ? Icons.pause : Icons.play_arrow,
                      key: ValueKey(running),
                    ),
                  ),
                ),
                PopupMenuButton<Speed>(
                  tooltip: tr('home.speed'),
                  initialValue: game.speed,
                  onSelected: game.setSpeed,
                  itemBuilder: (context) => [
                    for (final speed in Speed.values.skip(1))
                      PopupMenuItem(
                        value: speed,
                        child: Text(_speedName(speed)),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.speed,
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _speedBadge(game.speed),
                          style: theme.textTheme.labelLarge,
                        ),
                      ],
                    ),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  icon: const Icon(Icons.skip_next),
                  label: Text(tr('home.week')),
                  onPressed: game.advanceWeek,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _speedName(Speed speed) => switch (speed) {
    Speed.paused => tr('home.speeds.paused'),
    Speed.slow => tr('home.speeds.slow'),
    Speed.normal => tr('home.speeds.normal'),
    Speed.fast => tr('home.speeds.fast'),
  };

  static String _speedBadge(Speed speed) => switch (speed) {
    Speed.paused => '1×',
    Speed.slow => '½×',
    Speed.normal => '1×',
    Speed.fast => '4×',
  };
}

/// How many changes wait for tomorrow, and a way to review them.
class _PendingBar extends StatelessWidget {
  const _PendingBar();

  @override
  Widget build(BuildContext context) {
    final game = context.game;
    final count = game.pending.length;
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      shape: Border(top: BorderSide(color: theme.colorScheme.onSurface)),
      child: InkWell(
        onTap: () => showPending(context, game),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              const Icon(Icons.schedule, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('home.pending', {'count': count}))),
              Text(tr('home.review'), style: theme.textTheme.labelLarge),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lists the pending changes, each with a way to cancel it.
void showPending(BuildContext context, SimulationController game) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListenableBuilder(
        listenable: game,
        builder: (context, _) => ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(tr('home.changesTomorrow'))),
            if (game.pending.isEmpty)
              ListTile(title: Text(tr('home.nothingWaiting'))),
            for (final command in game.pending)
              ListTile(
                title: Text(game.describe(command)),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: tr('common.cancel'),
                  onPressed: () => game.cancel(command),
                ),
              ),
          ],
        ),
      ),
    );

/// Lists the news, newest first.
void showAlerts(BuildContext context, SimulationController game) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              tr('common.news'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            if (game.alerts.isEmpty) Hint(tr('home.nothingYet')),
            for (final alert in game.alerts) AlertTile(alert),
          ],
        ),
      ),
    );

/// One piece of news as a ledger entry: its date in the margin, trouble in
/// red ink.
class AlertTile extends StatelessWidget {
  const AlertTile(this.alert, {super.key});

  final GameAlert alert;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trouble = switch (alert.kind) {
      AlertKind.refused ||
      AlertKind.overdue ||
      AlertKind.bankruptcy ||
      AlertKind.stockout ||
      AlertKind.deliveryRefused => true,
      _ => false,
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant,
            width: 0.8,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Text(
              shortDate(alert.day),
              style: figures(theme.textTheme.bodySmall),
            ),
          ),
          Expanded(
            child: Text(
              alert.message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: trouble ? Ledger.of(context).loss : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Menu extends StatelessWidget {
  const _Menu({required this.game});

  final SimulationController game;

  @override
  Widget build(BuildContext context) => PopupMenuButton<void Function()>(
    onSelected: (action) => action(),
    itemBuilder: (context) => [
      PopupMenuItem(
        value: () => _choosePauses(context),
        child: Text(tr('home.whenToPause')),
      ),
      PopupMenuItem(
        value: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const HowToPlayScreen()),
        ),
        child: Text(tr('common.howToPlay')),
      ),
      PopupMenuItem(
        value: () => Navigator.of(context).maybePop(),
        child: Text(tr('home.mainMenu')),
      ),
    ],
  );

  void _choosePauses(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(title: Text(tr('home.pauseOn'))),
          for (final kind in AlertKind.values)
            SwitchListTile(
              title: Text(kind.label),
              value: game.pauseOn.contains(kind),
              onChanged: (on) => setState(
                () => on ? game.pauseOn.add(kind) : game.pauseOn.remove(kind),
              ),
            ),
        ],
      ),
    ),
  );
}
