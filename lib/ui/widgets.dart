import 'package:flutter/material.dart';

import '../theme/one_ui.dart';

class Avatar extends StatelessWidget {
  final String name;
  final bool hasName;
  final double size;
  const Avatar({super.key, required this.name, required this.hasName, this.size = 48});

  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    final isNumber = !hasName || RegExp(r'^[+\d\s()-]*$').hasMatch(name);
    if (isNumber) {
      // Expéditeur inconnu : disque sombre et petite silhouette, comme dans One UI.
      return Container(
        width: size, height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: o.unknownAvatar),
        child: Icon(Icons.person, size: size * 0.5, color: o.unknownAvatarIcon),
      );
    }
    return Container(
      width: size, height: size, alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: avatarColor(name)),
      child: Text(initialsOf(name),
          style: TextStyle(color: Colors.white.withOpacity(0.95), fontSize: size * 0.42, fontWeight: FontWeight.w400)),
    );
  }
}

String two(int n) => n.toString().padLeft(2, '0');
String hhmm(DateTime t) => '${two(t.hour)}:${two(t.minute)}';

const _days = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
const _months = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre',
  'novembre', 'décembre'
];

bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Heure du jour ou « Hier » / jour / date, comme dans la liste One UI.
String listTime(DateTime t) {
  final now = DateTime.now();
  if (sameDay(t, now)) return hhmm(t);
  if (sameDay(t, now.subtract(const Duration(days: 1)))) return 'Hier';
  if (now.difference(t).inDays < 7) return _days[t.weekday - 1].substring(0, 3) + '.';
  if (t.year == now.year) return '${t.day} ${_months[t.month - 1].substring(0, 3)}.';
  return '${two(t.day)}/${two(t.month)}/${t.year % 100}';
}

/// Séparateur de date au centre de la conversation : « Samedi 8 juillet ».
String dayLabel(DateTime t) {
  final now = DateTime.now();
  if (sameDay(t, now)) return "Aujourd'hui";
  if (sameDay(t, now.subtract(const Duration(days: 1)))) return 'Hier';
  final d = _days[t.weekday - 1];
  final base = '${d[0].toUpperCase()}${d.substring(1)} ${t.day} ${_months[t.month - 1]}';
  return t.year == now.year ? base : '$base ${t.year}';
}

void toast(BuildContext c, String text) {
  final o = OneUi.of(c);
  final m = ScaffoldMessenger.of(c);
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    content: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)),
    backgroundColor: o.toast,
    behavior: SnackBarBehavior.floating,
    elevation: 0,
    margin: const EdgeInsets.fromLTRB(60, 0, 60, 90),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    duration: const Duration(seconds: 3),
  ));
}
