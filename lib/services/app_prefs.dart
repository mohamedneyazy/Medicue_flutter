import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:shared_preferences/shared_preferences.dart';

/// Settings kept on this phone only: language, text size and phone reminders.
///
/// [load] reads them from SharedPreferences on app start. Tests use the
/// defaults (English, normal text, reminders on) without calling it.
class AppPrefs extends ChangeNotifier {
  static const _kLanguage = 'language';
  static const _kTextScale = 'text_scale';
  static const _kReminders = 'phone_reminders';
  static const _kReminderNames = 'reminder_names';

  /// The text sizes offered in Settings (on top of the phone's own setting).
  static const textScales = <double>[1.0, 1.15, 1.3];

  String _language = 'en';
  double _textScale = 1.0;
  bool _phoneReminders = true;
  bool _reminderNames = true;
  SharedPreferences? _store;

  /// 'en' or 'ar'.
  String get language => _language;
  bool get isArabic => _language == 'ar';
  Locale get locale => Locale(_language);

  /// 1.0 normal, 1.15 large, 1.3 extra large.
  double get textScale => _textScale;
  bool get phoneReminders => _phoneReminders;

  /// Whether a reminder says which medicine it is for. On by default, because
  /// that is what makes a reminder useful. Off puts nothing on the lock screen
  /// but "Time for your medicine", for a phone other people can see.
  bool get reminderNames => _reminderNames;

  Future<void> load() async {
    // Month and day names for both languages, before the first DateFormat.
    await initializeDateFormatting();
    try {
      final store = _store = await SharedPreferences.getInstance();
      final lang = store.getString(_kLanguage);
      if (lang == 'en' || lang == 'ar') {
        _language = lang!;
      } else {
        // First start: Arabic if the phone is set to Arabic.
        final phone = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
        _language = phone == 'ar' ? 'ar' : 'en';
      }
      final scale = store.getDouble(_kTextScale);
      if (scale != null && textScales.contains(scale)) _textScale = scale;
      _phoneReminders = store.getBool(_kReminders) ?? true;
      _reminderNames = store.getBool(_kReminderNames) ?? true;
    } catch (_) {
      // No storage (e.g. some test hosts): keep the defaults.
    }
    Intl.defaultLocale = _language;
    notifyListeners();
  }

  Future<void> setLanguage(String language) async {
    if (language != 'en' && language != 'ar') return;
    _language = language;
    Intl.defaultLocale = language;
    notifyListeners();
    await _store?.setString(_kLanguage, language);
  }

  Future<void> setTextScale(double scale) async {
    _textScale = scale;
    notifyListeners();
    await _store?.setDouble(_kTextScale, scale);
  }

  Future<void> setPhoneReminders(bool on) async {
    _phoneReminders = on;
    notifyListeners();
    await _store?.setBool(_kReminders, on);
  }

  /// Reminders already on the phone keep the words they were scheduled with,
  /// so whoever changes this has to schedule them again (syncReminders).
  Future<void> setReminderNames(bool on) async {
    _reminderNames = on;
    notifyListeners();
    await _store?.setBool(_kReminderNames, on);
  }
}

/// The one instance the app uses.
final AppPrefs appPrefs = AppPrefs();
