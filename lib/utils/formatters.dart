import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../l10n/app_localizations.dart';
import '../providers/settings_provider.dart';
import 'stock_stats.dart';

/// Dile ve seçili para birimine göre biçimlendirme.
extension Formatters on BuildContext {
  String get _lang => l10n.locale.languageCode;

  String money(double value, {bool compact = false}) {
    final symbol = Provider.of<SettingsProvider>(this, listen: false).currencySymbol;
    final digits = compact && value.abs() >= 1000 ? 0 : 2;
    final number = NumberFormat.decimalPatternDigits(
      locale: _lang,
      decimalDigits: digits,
    ).format(value.abs());
    return '${value < 0 ? '−' : ''}$symbol$number';
  }

  String number(num value) => NumberFormat.decimalPattern(_lang).format(value);

  String percent(double value) =>
      _lang == 'tr' ? '%${value.round()}' : '${value.round()}%';

  String shortDay(DateTime d) => DateFormat('d MMM', _lang).format(d);

  String fullDate(DateTime d) => DateFormat('d MMMM yyyy', _lang).format(d);

  String clock(DateTime d) => DateFormat('HH:mm').format(d);

  String dateTime(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? iso : '${DateFormat('d MMM yyyy', _lang).format(d)}, ${clock(d)}';
  }

  /// Bugün / Dün / 12 Aralık 2026
  String relativeDay(DateTime d) {
    final now = DateTime.now();
    if (dayOf(d) == dayOf(now)) return tr('today');
    if (dayOf(d) == DateTime(now.year, now.month, now.day - 1)) {
      return tr('yesterday');
    }
    return fullDate(d);
  }
}
