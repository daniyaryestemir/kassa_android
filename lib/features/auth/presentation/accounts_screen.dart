import 'package:flutter/material.dart';

import '../../../core/auth/user_session.dart';

class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: UserSession.instance,
      builder: (context, _) {
        final isAdmin = UserSession.instance.isAdmin;
        return Scaffold(
          appBar: AppBar(title: const Text('Учетные записи')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                isAdmin ? 'Активна: Администратор' : 'Активна: Кассир',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              _RoleCard(
                title: 'Администратор',
                subtitle:
                    'Все разделы: Главная, Касса, Поступления, Товары, Еще и Отчет',
                icon: Icons.admin_panel_settings_outlined,
                color: const Color(0xFF15803D),
                active: isAdmin,
                onTap: isAdmin
                    ? () => _notify(context, 'Администратор уже активен')
                    : () => _openPasswordDialog(context),
              ),
              const SizedBox(height: 12),
              _RoleCard(
                title: 'Кассир · режим продажи',
                subtitle:
                    'Только Касса и Еще; Главная, Поступления, Товары и Отчет скрыты',
                icon: Icons.point_of_sale_outlined,
                color: const Color(0xFF2563EB),
                active: !isAdmin,
                onTap: () async {
                  await UserSession.instance.switchToCashier();
                  if (context.mounted) {
                    _notify(context, 'Включен режим кассира');
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openPasswordDialog(BuildContext context) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (_) => const _AdminPasswordDialog(),
    );
    if (accepted != true || !context.mounted) {
      return;
    }
    _notify(context, 'Включен режим администратора');
  }

  void _notify(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.active,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
            color: active ? color : const Color(0xFFE3EBE5),
            width: active ? 2 : 1),
      ),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.all(16),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: .12),
          child: Icon(icon, color: color),
        ),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(subtitle),
        trailing: active
            ? Icon(Icons.check_circle, color: color)
            : const Icon(Icons.chevron_right),
      ),
    );
  }
}

class _AdminPasswordDialog extends StatefulWidget {
  const _AdminPasswordDialog();

  @override
  State<_AdminPasswordDialog> createState() => _AdminPasswordDialogState();
}

class _AdminPasswordDialogState extends State<_AdminPasswordDialog> {
  final _controller = TextEditingController();
  bool _obscured = true;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final password = _controller.text.trim();
    if (password.isEmpty) {
      return;
    }
    final granted = await UserSession.instance.loginAsAdmin(password);
    if (!granted) {
      if (mounted) {
        setState(() => _error = 'Неверный пароль');
      }
      return;
    }
    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Вход администратора'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Разблокировать полный доступ можно по паролю.'),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            obscureText: _obscured,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Пароль',
              errorText: _error,
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscured = !_obscured),
                icon: Icon(_obscured
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined),
              ),
            ),
            onChanged: (_) {
              if (_error != null) {
                setState(() => _error = null);
              }
            },
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Отмена'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Войти')),
      ],
    );
  }
}
