import '../services/app_prefs.dart';
import 'strings_ar.dart';

/// Translates an English UI text into the app's language.
///
/// The English text is the key, so English needs no table and a text with no
/// Arabic entry stays in English. Placeholders are written `{name}`:
///
///     tr('In {n} min', {'n': 5})
String tr(String english, [Map<String, Object?> args = const {}]) {
  var text = appPrefs.isArabic ? (arabicStrings[english] ?? english) : english;
  args.forEach((key, value) => text = text.replaceAll('{$key}', '$value'));
  return text;
}

/// "1 pill" / "3 pills" style plurals. Arabic has its own forms for 1, 2,
/// 3 to 10 and 11 and more.
String trCount(int n, String one, String many) {
  if (!appPrefs.isArabic) {
    return (n == 1 ? one : many).replaceAll('{n}', '$n');
  }
  final forms = arabicPlurals[many];
  if (forms == null) return tr(n == 1 ? one : many, {'n': n});
  final String form;
  if (n == 0) {
    form = forms.few;
  } else if (n == 1) {
    form = forms.one;
  } else if (n == 2) {
    form = forms.two;
  } else if (n >= 3 && n <= 10) {
    form = forms.few;
  } else {
    form = forms.many;
  }
  return form.replaceAll('{n}', '$n');
}

class ArabicPlural {
  final String one;
  final String two;
  final String few;
  final String many;
  const ArabicPlural(this.one, this.two, this.few, this.many);
}

/// Medicine notes as the app writes them ("500 mg • Tablet • After food"),
/// with the parts the app knows translated. Other text stays as typed.
String trNotes(String notes) => notes.split(' • ').map(tr).join(' • ');
