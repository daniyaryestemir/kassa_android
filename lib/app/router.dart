import 'package:flutter/material.dart';

import '../core/auth/user_session.dart';
import '../core/sync/sync_controller.dart';
import '../features/auth/presentation/accounts_screen.dart';
import '../features/cashflow/presentation/cashflow_screen.dart';
import '../features/checks/presentation/checks_screen.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/kassa/presentation/kassa_screen.dart';
import '../features/nomenklatura/presentation/nomenklatura_screen.dart';
import '../features/otchety/presentation/otchety_screen.dart';
import '../features/postupleniya/presentation/postupleniya_screen.dart';
import '../features/print_queue/presentation/print_queue_screen.dart';
import '../features/settings/presentation/mysql_diagnostics_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/sync/presentation/sync_screen.dart';

class AppRouter {
  static const home = '/';
  static const checks = '/checks';
  static const cashflow = '/cashflow';
  static const otchety = '/otchety';
  static const printQueue = '/print-queue';
  static const settings = '/settings';
  static const sync = '/sync';
  static const accounts = '/accounts';
  static const mysqlDiagnostics = '/mysql-diagnostics';

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case home:
        return MaterialPageRoute(builder: (_) => const HomeShell());
      case checks:
        return MaterialPageRoute(builder: (_) => const ChecksScreen());
      case cashflow:
        return MaterialPageRoute(builder: (_) => const CashflowScreen());
      case otchety:
        return MaterialPageRoute(builder: (_) => const OtchetyScreen());
      case printQueue:
        return MaterialPageRoute(builder: (_) => const PrintQueueScreen());
      case AppRouter.settings:
        return MaterialPageRoute(builder: (_) => const SettingsScreen());
      case AppRouter.sync:
        return MaterialPageRoute(builder: (_) => const SyncScreen());
      case AppRouter.accounts:
        return MaterialPageRoute(builder: (_) => const AccountsScreen());
      case AppRouter.mysqlDiagnostics:
        return MaterialPageRoute(
            builder: (_) => const MySqlDiagnosticsScreen());
      default:
        return MaterialPageRoute(builder: (_) => const HomeShell());
    }
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _adminTabs = [
    _HomeTab('dashboard', Icons.home_outlined, 'Главная', DashboardScreen()),
    _HomeTab('kassa', Icons.point_of_sale_outlined, 'Касса', KassaScreen()),
    _HomeTab('postupleniya', Icons.inventory_2_outlined, 'Поступления',
        PostupleniyaScreen()),
    _HomeTab('nomenklatura', Icons.list_alt_outlined, 'Товары',
        NomenklaturaScreen()),
    _HomeTab('more', Icons.more_horiz, 'Еще', MoreScreen()),
  ];

  static const _cashierTabs = [
    _HomeTab('kassa', Icons.point_of_sale_outlined, 'Касса', KassaScreen()),
    _HomeTab('more', Icons.more_horiz, 'Еще', MoreScreen()),
  ];

  String? _selectedKey = 'kassa';

  @override
  void initState() {
    super.initState();
    UserSession.instance.addListener(_onRoleChanged);
  }

  @override
  void dispose() {
    UserSession.instance.removeListener(_onRoleChanged);
    super.dispose();
  }

  void _onRoleChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tabs = UserSession.instance.isAdmin ? _adminTabs : _cashierTabs;
    var index = tabs.indexWhere((tab) => tab.key == _selectedKey);
    if (index < 0) index = 0;

    return Scaffold(
      body: IndexedStack(
        index: index,
        children: [
          // Ключи держат состояние экранов при смене роли, когда вкладки
          // сдвигаются: корзина кассы не должна обнуляться.
          for (final tab in tabs)
            KeyedSubtree(key: ValueKey(tab.key), child: tab.screen),
        ],
      ),
      bottomNavigationBar: _HomeNavigationBar(
        tabs: tabs,
        currentIndex: index,
        onDestinationSelected: (selected) =>
            setState(() => _selectedKey = tabs[selected].key),
      ),
    );
  }
}

class _HomeNavigationBar extends StatelessWidget {
  const _HomeNavigationBar({
    required this.tabs,
    required this.currentIndex,
    required this.onDestinationSelected,
  });

  final List<_HomeTab> tabs;
  final int currentIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return SafeArea(
      top: false,
      child: Material(
        color: colorScheme.surface,
        child: SizedBox(
          height: 80,
          child: Row(
            children: [
              for (var index = 0; index < tabs.length; index++)
                Expanded(
                  // The longer labels need a little more room than the
                  // surrounding destinations on narrow phones.
                  flex: tabs[index].label.length > 7 ? 12 : 10,
                  child: _HomeNavigationItem(
                    tab: tabs[index],
                    selected: currentIndex == index,
                    selectedColor: colorScheme.primary,
                    onTap: () => onDestinationSelected(index),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeNavigationItem extends StatelessWidget {
  const _HomeNavigationItem({
    required this.tab,
    required this.selected,
    required this.selectedColor,
    required this.onTap,
  });

  final _HomeTab tab;
  final bool selected;
  final Color selectedColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? selectedColor
        : Theme.of(context).colorScheme.onSurfaceVariant;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(tab.icon, color: color),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                tab.label,
                maxLines: 1,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeTab {
  const _HomeTab(this.key, this.icon, this.label, this.screen);

  final String key;
  final IconData icon;
  final String label;
  final Widget screen;
}

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: UserSession.instance,
      builder: (context, _) {
        final isAdmin = UserSession.instance.isAdmin;
        return Scaffold(
          appBar: AppBar(title: const Text('Еще')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _MoreTile(
                title: 'Учетные записи',
                subtitle: 'Администратор и кассир: права и вход по паролю',
                icon: Icons.manage_accounts_outlined,
                onTap: () =>
                    Navigator.of(context).pushNamed(AppRouter.accounts),
              ),
              const SizedBox(height: 12),
              AnimatedBuilder(
                animation: SyncController.instance,
                builder: (context, _) {
                  final syncing = SyncController.instance.isSyncing;
                  return _MoreTile(
                    title: 'Синхронизация',
                    subtitle: syncing
                        ? 'Идёт синхронизация...'
                        : 'Общий статус данных и ручной запуск sync',
                    icon: Icons.sync_outlined,
                    trailing: syncing
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.chevron_right),
                    onTap: () =>
                        Navigator.of(context).pushNamed(AppRouter.sync),
                  );
                },
              ),
              if (isAdmin) ...[
                const SizedBox(height: 12),
                _MoreTile(
                  title: 'Движение денежных средств',
                  subtitle: 'Расходы, переводы, долги и остатки по кассе',
                  icon: Icons.account_balance_wallet_outlined,
                  onTap: () =>
                      Navigator.of(context).pushNamed(AppRouter.cashflow),
                ),
                const SizedBox(height: 12),
                _MoreTile(
                  title: 'Отчет',
                  subtitle: 'Продажи, прибыль и сводка по оплатам',
                  icon: Icons.bar_chart_outlined,
                  onTap: () =>
                      Navigator.of(context).pushNamed(AppRouter.otchety),
                ),
              ],
              const SizedBox(height: 12),
              _MoreTile(
                title: 'Очередь печати',
                subtitle: 'Статусы заданий и количество копий',
                icon: Icons.print_outlined,
                onTap: () =>
                    Navigator.of(context).pushNamed(AppRouter.printQueue),
              ),
              const SizedBox(height: 12),
              _MoreTile(
                title: 'Настройки',
                subtitle: 'Изменение адреса backend без пересборки',
                icon: Icons.settings_outlined,
                onTap: () =>
                    Navigator.of(context).pushNamed(AppRouter.settings),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MoreTile extends StatelessWidget {
  const _MoreTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.trailing = const Icon(Icons.chevron_right),
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),
        leading: Icon(icon, size: 30),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: trailing,
        onTap: onTap,
      ),
    );
  }
}
