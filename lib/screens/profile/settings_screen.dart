import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/auth_provider.dart';
import '../../providers/inventory/brand_provider.dart';
import '../../providers/inventory/category_provider.dart';
import '../../providers/inventory/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock/stock_history_provider.dart';
import '../../providers/sync_provider.dart';
import '../../services/db_helper.dart';
import '../../services/export_service.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../utils/formatters.dart';
import '../../utils/session.dart';
import '../../widgets/ui.dart';
import '../../widgets/press_button.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _working = false;

  static const _themeKeys = {
    ThemeMode.system: 'system_default',
    ThemeMode.light: 'light_theme',
    ThemeMode.dark: 'dark_theme',
  };

  Future<void> _pickTheme(SettingsProvider s) async {
    final mode = await chooseOne<ThemeMode>(
      context,
      title: context.tr('theme'),
      selected: s.themeMode,
      options: [
        for (final e in _themeKeys.entries)
          (value: e.key, label: context.tr(e.value), detail: null),
      ],
    );
    if (mode != null) await s.setThemeMode(mode);
  }

  Future<void> _pickLanguage(SettingsProvider s) async {
    final code = await chooseOne<String>(
      context,
      title: context.tr('language'),
      selected: s.locale.languageCode,
      options: const [
        (value: 'tr', label: 'Türkçe', detail: null),
        (value: 'en', label: 'English', detail: null),
      ],
    );
    if (code != null) await s.setLocale(Locale(code));
  }

  Future<void> _pickCurrency(SettingsProvider s) async {
    final code = await chooseOne<String>(
      context,
      title: context.tr('currency'),
      selected: s.currency,
      options: [
        for (final c in SettingsProvider.availableCurrencies)
          (
            value: c['code']!,
            label: c['name']!,
            detail: '${c['code']} · ${c['symbol']}',
          ),
      ],
    );
    if (code == null) return;
    final picked = SettingsProvider.availableCurrencies
        .firstWhere((c) => c['code'] == code);
    await s.setCurrency(code, picked['symbol']!);
  }

  Future<void> _pickThreshold(SettingsProvider s) async {
    const custom = -1;
    final unit = context.tr('piece');
    final picked = await chooseOne<int>(
      context,
      title: context.tr('low_stock_threshold'),
      selected: s.lowStockThreshold,
      options: [
        for (final n in const [5, 10, 20, 50, 100])
          (value: n, label: '$n $unit', detail: null),
        (value: custom, label: context.tr('custom_value'), detail: null),
      ],
    );
    if (picked == null) return;
    if (picked != custom) return s.setLowStockThreshold(picked);
    if (!mounted) return;
    final text = await promptText(
      context,
      title: context.tr('low_stock_threshold'),
      label: context.tr('quantity'),
      action: context.tr('save'),
      initial: '${s.lowStockThreshold}',
      keyboardType: TextInputType.number,
    );
    if (text == null) return;
    final value = int.tryParse(text);
    if (value != null && value >= 0) return s.setLowStockThreshold(value);
    if (mounted) {
      showMessage(context, context.tr('enter_valid_quantity'), error: true);
    }
  }

  Future<void> _sync() async {
    final sync = context.read<SyncProvider>();
    await loadAllData(context);
    if (!mounted) return;
    final ok = await sync.syncToCloud(
      products: context.read<ProductProvider>().products,
      categories: context.read<CategoryProvider>().categories,
      brands: context.read<BrandProvider>().brands,
      stockHistory: context.read<StockHistoryProvider>().history,
    );
    if (!mounted) return;
    showMessage(
      context,
      context.tr(ok ? 'sync_success' : 'sync_failed'),
      error: !ok,
    );
  }

  Future<void> _run(Future<void> Function() job, String failKey) async {
    setState(() => _working = true);
    try {
      await job();
    } catch (e, st) {
      debugPrint('Settings job error: $e\n$st');
      if (mounted) showMessage(context, context.tr(failKey), error: true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _backup() => _run(
        () async =>
            ExportService.shareFile(await ExportService.backupDatabase()),
        'backup_failed',
      );

  Future<void> _restore() async {
    // .db için standart bir dosya türü olmadığından tüm dosyalar gösterilir.
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
    );
    final file = result?.files.single;
    if (file == null || !mounted) return;
    if (!ExportService.isDatabase(file.bytes)) {
      return showMessage(context, context.tr('select_db_file'), error: true);
    }
    final ok = await confirm(
      context,
      title: context.tr('restore_database'),
      message: context.tr('restore_warning'),
      action: context.tr('restore'),
    );
    if (!ok) return;
    await _run(() async {
      await ExportService.restoreDatabaseFromBytes(file.bytes!);
      if (!mounted) return;
      await loadAllData(context);
      if (mounted) showMessage(context, context.tr('database_restored'));
    }, 'restore_failed');
  }

  Future<void> _clear() async {
    final ok = await confirm(
      context,
      title: context.tr('clear_all_data'),
      message: context.tr('clear_all_data_confirm'),
      action: context.tr('delete'),
    );
    if (!ok || !mounted) return;
    final uid = context.read<AuthProvider>().user?.uid;
    await _run(() async {
      await DBHelper.instance.clearUserData(uid);
      if (!mounted) return;
      clearAllData(context);
      showMessage(context, context.tr('data_cleared'));
    }, 'error_generic');
  }

  /// Çıkış cihazdaki verileri sildiği için önce yedek almayı önerir.
  Future<void> _logout() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.tr('logout')),
        content: Text(context.tr('logout_data_warning')),
        actionsOverflowButtonSpacing: Gap.xs,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(context.tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'backup'),
            child: Text(context.tr('backup_first')),
          ),
          PressButton(
            tone: PressTone.danger,
            onPressed: () => Navigator.pop(ctx, 'logout'),
            label: context.tr('logout'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'backup') {
      await _backup();
      if (mounted) await _logout();
      return;
    }
    await context.read<AuthProvider>().signOut();
    if (!mounted) return;
    clearAllData(context);
    Navigator.pushNamedAndRemoveUntil(
      context,
      AppConstants.routeLogin,
      (_) => false,
    );
  }

  Future<void> _open(String url) async {
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (e) {
      debugPrint('Launch error: $e');
    }
    if (mounted) showMessage(context, context.tr('link_failed'), error: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<SettingsProvider>();
    final user = context.watch<AuthProvider>().user;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('settings')),
        bottom: _working
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: AbsorbPointer(
        absorbing: _working,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.xxl),
          children: [
            SectionTitle(context.tr('account')),
            Panel(
              child: ActionRow(
                icon: Icons.person_outline,
                title: user?.displayName ?? context.tr('profile'),
                subtitle: user?.email ?? context.tr('not_logged_in'),
                onTap: () =>
                    Navigator.pushNamed(context, AppConstants.routeProfile),
              ),
            ),
            SectionTitle(context.tr('stock')),
            Panel.rows([
              ActionRow(
                icon: Icons.folder_outlined,
                title: context.tr('categories_and_brands'),
                onTap: () =>
                    Navigator.pushNamed(context, AppConstants.routeCategories),
              ),
              ActionRow(
                icon: Icons.arrow_downward,
                title: context.tr('low_stock_threshold'),
                value: '${s.lowStockThreshold} ${context.tr('piece')}',
                onTap: () => _pickThreshold(s),
              ),
              ActionRow(
                icon: Icons.notifications_outlined,
                title: context.tr('show_alert_badge'),
                subtitle: context.tr('show_alert_badge_desc'),
                onTap: () => s.setNotificationsEnabled(!s.notificationsEnabled),
                trailing: Switch(
                  value: s.notificationsEnabled,
                  onChanged: s.setNotificationsEnabled,
                ),
              ),
            ], indent: 54),
            SectionTitle(context.tr('appearance')),
            Panel.rows([
              ActionRow(
                icon: Icons.contrast,
                title: context.tr('theme'),
                value: context.tr(_themeKeys[s.themeMode]!),
                onTap: () => _pickTheme(s),
              ),
              ActionRow(
                icon: Icons.language,
                title: context.tr('language'),
                value:
                    AppLocalizations.getLanguageName(s.locale.languageCode),
                onTap: () => _pickLanguage(s),
              ),
              ActionRow(
                icon: Icons.payments_outlined,
                title: context.tr('currency'),
                value: '${s.currency} (${s.currencySymbol})',
                onTap: () => _pickCurrency(s),
              ),
            ], indent: 54),
            SectionTitle(context.tr('data_management')),
            Panel.rows([
              if (user != null) ..._syncRows(),
              ActionRow(
                icon: Icons.save_alt,
                title: context.tr('backup_database'),
                subtitle: context.tr('backup_database_desc'),
                onTap: _backup,
              ),
              ActionRow(
                icon: Icons.restore,
                title: context.tr('restore_database'),
                subtitle: context.tr('restore_database_desc'),
                onTap: _restore,
              ),
              ActionRow(
                icon: Icons.delete_outline,
                title: context.tr('clear_all_data'),
                destructive: true,
                onTap: _clear,
              ),
            ], indent: 54),
            SectionTitle(context.tr('about')),
            Panel.rows([
              ActionRow(
                icon: Icons.shield_outlined,
                title: context.tr('privacy_policy'),
                onTap: () => _open(AppConstants.privacyPolicyUrl),
              ),
              ActionRow(
                icon: Icons.description_outlined,
                title: context.tr('terms_of_service'),
                onTap: () => _open(AppConstants.termsOfServiceUrl),
              ),
              ActionRow(
                icon: Icons.info_outline,
                title: context.tr('version'),
                value: AppConstants.appVersion,
              ),
            ], indent: 54),
            const SizedBox(height: Gap.xl),
            Panel(
              child: ActionRow(
                icon: Icons.logout,
                title: context.tr('logout'),
                destructive: true,
                onTap: _logout,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _syncRows() {
    final sync = context.watch<SyncProvider>();
    Future<void> toggle(bool on) async {
      if (await sync.toggleSync(on) && on && mounted) await _sync();
    }

    return [
      ActionRow(
        icon: Icons.cloud_upload_outlined,
        title: context.tr('enable_sync'),
        subtitle: context.tr('sync_description'),
        onTap: () => toggle(!sync.isSyncEnabled),
        trailing: Switch(value: sync.isSyncEnabled, onChanged: toggle),
      ),
      if (sync.isSyncEnabled)
        ActionRow(
          icon: Icons.sync,
          title: context.tr('sync_now'),
          subtitle: sync.lastSyncTime == null
              ? context.tr('never_synced')
              : '${context.tr('last_sync')}: '
                  '${context.dateTime(sync.lastSyncTime!.toIso8601String())}',
          onTap: sync.isSyncing ? null : _sync,
          trailing: sync.isSyncing
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
        ),
    ];
  }
}
