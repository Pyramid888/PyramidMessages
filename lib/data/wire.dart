import 'models.dart';

/// Format « sur le fil » des réponses et réactions (identique au moteur Android).
class Wire {
  static const voice = '🎤 Message vocal';
  static const photo = '📷 Photo';

  static String key(String address) {
    if (address.contains(RegExp(r'[A-Za-z]'))) return address.trim().toLowerCase();
    final d = address.replaceAll(RegExp(r'\D'), '');
    return d.length > 9 ? d.substring(d.length - 9) : d;
  }

  static String quoteFor(Msg m) {
    final b = m.body.replaceAll('\n', ' ').replaceAll('»', '›').trim();
    if (b.isNotEmpty) return b.length > 40 ? b.substring(0, 40) : b;
    if (m.isAudio) return voice;
    if (m.isImage) return photo;
    return '…';
  }

  static String encodeReply(String quote, String body) => '↩ «$quote»\n$body';
  static String encodeReaction(String emoji, String quote) => 'A réagi par $emoji à «$quote»';
  static String encodeUnreact(String emoji, String quote) => 'A retiré $emoji de «$quote»';

  static final _reply = RegExp(r'^↩ «([^»\n]{0,80})»\n([\s\S]*)$');
  static (String, String)? decodeReply(String t) {
    final m = _reply.firstMatch(t);
    return m == null ? null : (m.group(1)!, m.group(2)!);
  }

  static final _react = RegExp(r'^A réagi par (\S+) à «([^»]*)»$');
  static final _unreact = RegExp(r'^A retiré (\S+) de «([^»]*)»$');
  static (String emoji, String quote, bool removed)? decodeReaction(String t) {
    final s = t.trim();
    var m = _react.firstMatch(s);
    if (m != null) return (m.group(1)!, m.group(2)!, false);
    m = _unreact.firstMatch(s);
    if (m != null) return (m.group(1)!, m.group(2)!, true);
    return null;
  }
}
