import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../data/bluetooth_link.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../keyboard/bulle_keyboard.dart';
import '../keyboard/layouts.dart';
import '../theme/one_ui.dart';
import '../theme/wallpapers.dart';
import 'widgets.dart';
import 'bluetooth_link_page.dart';

// ---------------------------------------------------------------------------
// Briques de réglages : en-tête simple (flèche + titre), cartes arrondies, séparateurs.
// ---------------------------------------------------------------------------
class SGroup extends StatelessWidget {
  final List<Widget> children;
  const SGroup(this.children, {super.key});
  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      items.add(children[i]);
      if (i < children.length - 1) {
        items.add(Divider(height: 0.5, thickness: 0.5, indent: 22, endIndent: 22, color: o.divider));
      }
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      decoration: BoxDecoration(color: o.card, borderRadius: BorderRadius.circular(26)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: items),
    );
  }
}

class SRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool linkSubtitle;
  final bool? toggle;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onTap;
  final bool enabled;
  final Widget? trailing;
  const SRow(this.title,
      {super.key, this.subtitle, this.linkSubtitle = false, this.toggle, this.onToggle, this.onTap, this.enabled = true, this.trailing});
  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    return InkWell(
      onTap: !enabled ? null : (toggle != null ? () => onToggle?.call(!toggle!) : onTap),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 17),
        child: Row(children: [
          Expanded(
            child: Opacity(
              opacity: enabled ? 1 : 0.45,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(color: o.text, fontSize: 17)),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(subtitle!, style: TextStyle(color: linkSubtitle ? o.link : o.sub, fontSize: 13.5, height: 1.3)),
                ],
              ]),
            ),
          ),
          if (trailing != null) trailing!,
          if (toggle != null)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Switch(value: toggle!, onChanged: enabled ? onToggle : null),
            ),
        ]),
      ),
    );
  }
}

class SSection extends StatelessWidget {
  final String text;
  const SSection(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(28, 6, 16, 8),
        child: Text(text, style: TextStyle(color: OneUi.of(context).sub, fontSize: 14)),
      );
}

class SPage extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const SPage(this.title, this.children, {super.key});
  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    return Scaffold(
      backgroundColor: o.bg,
      body: ListView(
        padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top, bottom: 40),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 14, 16, 26),
            child: Row(children: [
              IconButton(
                  icon: Icon(Icons.arrow_back_ios_new, color: o.text, size: 22),
                  onPressed: () => Navigator.maybePop(context)),
              Expanded(child: Text(title, style: TextStyle(color: o.text, fontSize: 22, fontWeight: FontWeight.w500))),
            ]),
          ),
          ...children,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Réglages des messages (page principale)
// ---------------------------------------------------------------------------
class MessagesSettingsPage extends StatelessWidget {
  final AppState state;
  const MessagesSettingsPage({super.key, required this.state});

  void _go(BuildContext c, Widget w) => Navigator.push(c, MaterialPageRoute(builder: (_) => w));

  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    return AnimatedBuilder(
      animation: state,
      builder: (c, _) => SPage('Réglages des messages', [
        SGroup([SRow('Réglages du chat', onTap: () => _go(context, ChatSettingsPage(state: state)))]),
        SGroup([
          SRow('Apparence',
              subtitle: state.uiStyle == 'material' ? 'Material You' : 'One UI', linkSubtitle: true,
              onTap: () => _go(context, AppearancePage(state: state))),
          SRow('Fond d\'écran des discussions', onTap: () => _go(context, WallpaperPage(state: state))),
          SRow('Emoji et effets fun',
              subtitle: state.bigEmoji || state.funEffects ? 'Activés' : 'Désactivés', linkSubtitle: true,
              onTap: () => _go(context, FunPage(state: state))),
          SRow('Clavier PyramidMessages',
              subtitle: state.useBulleKeyboard ? 'Activé' : 'Désactivé (clavier du système)', linkSubtitle: true,
              onTap: () => _go(context, KeyboardPage(state: state))),
        ]),
        SGroup([
          SRow('Notifications', onTap: () => openAppSettings()),
          SRow('Numéros bloqués et spam', onTap: () => _go(context, BlockedPage(state: state))),
          SRow('Messages favoris', onTap: () => _go(context, StarredPage(state: state))),
        ]),
        if (Platform.isAndroid || Platform.isIOS || Platform.isWindows)
          SGroup([
            SRow(
              'Liaison avec Windows par Bluetooth',
              subtitle: Platform.isWindows
                  ? (BluetoothLink.instance.isPaired ? 'Téléphone associé' : 'Connecter un téléphone')
                  : (state.windowsBluetoothLinkEnabled ? 'Activée' : 'Désactivée'),
              linkSubtitle: true,
              onTap: () => _go(context, BluetoothLinkPage(state: state)),
            ),
          ]),
        const SSection('Confidentialité'),
        SGroup([
          SRow('Autorisations', onTap: () => openAppSettings()),
          if (state.engine.platform == 'android')
            SRow('Appli SMS par défaut',
                subtitle: state.isDefault ? 'PyramidMessages est votre appli de messages.' : 'Touchez pour définir PyramidMessages par défaut.',
                linkSubtitle: !state.isDefault,
                onTap: state.isDefault ? null : () => state.becomeDefault()),
          if (state.engine.platform == 'ios')
            SRow(
              'Messagerie opérateur par défaut (SMS, MMS, RCS)',
              subtitle: state.isDefault
                  ? 'PyramidMessages est configurée pour les messages de votre opérateur.'
                  : 'Ouvrez Apps par défaut dans Réglages, puis choisissez PyramidMessages dans Messagerie.',
              linkSubtitle: true,
              onTap: () => state.engine.openDefaultAppSettings(),
            ),
        ]),
        SGroup([
          SRow('À propos de PyramidMessages', subtitle: 'Version 1.0.0',
              onTap: () => showAboutDialog(context: context, applicationName: 'PyramidMessages', applicationVersion: '1.0.0')),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Réglages du chat
// ---------------------------------------------------------------------------
class ChatSettingsPage extends StatelessWidget {
  final AppState state;
  const ChatSettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final e = state.engine;
    return AnimatedBuilder(
      animation: state,
      builder: (c, _) => SPage('Réglages du chat', [
        if (e.platform == 'ios')
          SGroup([
            SRow('Fonctions de chat (RCS)',
                subtitle: e.rcsAvailable
                    ? "Envoie en RCS quand le destinataire le permet, sinon en SMS (iPhone UE, iOS 26+, messagerie par défaut)."
                    : "Disponible uniquement si PyramidMessages est votre messagerie par défaut (UE, iOS 26+).",
                toggle: state.preferRcs && e.rcsAvailable,
                enabled: e.rcsAvailable,
                onToggle: (v) {
                  state.setBool('preferRcs', v);
                  e.preferRcs = v;
                }),
          ])
        else
          SGroup([
            SRow('Fonctions de chat (RCS)',
                subtitle: "Indisponible : Android réserve le RCS à Google Messages. Les messages partent en SMS/MMS. "
                    "Le menu ⋮ d'une conversation propose « Envoyer via Google Messages » pour le RCS.",
                toggle: false, enabled: false),
          ]),
        SGroup([
          SRow("Si un chat n'est pas remis", subtitle: 'Renvoyer en SMS ou MMS', linkSubtitle: true),
          SRow('Réactions envoyées par SMS',
              subtitle: "Envoie aussi la réaction en texte (« A réagi par 👍 à … ») pour que l'autre personne la voie.",
              toggle: state.reactBySms, onToggle: (v) => state.setBool('reactBySms', v)),
          SRow("Annuler l'envoi", subtitle: "Garde le message 5 secondes avant de l'envoyer, avec un bouton Annuler.",
              toggle: state.undoSend, onToggle: (v) => state.setBool('undoSend', v)),
          SRow('Copier les codes de vérification',
              subtitle: 'Affiche un bouton « Copier le code » sous les SMS contenant un code.',
              toggle: state.otpChips, onToggle: (v) => state.setBool('otpChips', v)),
        ]),
        SGroup([
          SRow('Accusés de lecture',
              subtitle: "Pas de lecture en SMS ; réservés au RCS (non disponible ici).", toggle: false, enabled: false),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Apparence : style d'interface, thème, taille du texte
// ---------------------------------------------------------------------------
class AppearancePage extends StatelessWidget {
  final AppState state;
  const AppearancePage({super.key, required this.state});

  Widget _styleTile(BuildContext c, OneUi o, String id, String label, String desc) {
    final sel = state.uiStyle == id;
    return Expanded(
      child: GestureDetector(
        onTap: () => state.setString('uiStyle', id),
        child: Container(
          margin: const EdgeInsets.all(6),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: o.bg, borderRadius: BorderRadius.circular(22),
            border: Border.all(color: sel ? o.accent : o.divider, width: sel ? 2.5 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _miniPreview(o, id == 'material'),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Text(label, style: TextStyle(color: o.text, fontSize: 16, fontWeight: FontWeight.w600))),
              if (sel) Icon(Icons.check_circle, color: o.accent, size: 20),
            ]),
            const SizedBox(height: 2),
            Text(desc, style: TextStyle(color: o.sub, fontSize: 12.5, height: 1.25)),
          ]),
        ),
      ),
    );
  }

  Widget _miniPreview(OneUi o, bool material) {
    final dark = o.dark;
    final bg = material ? (dark ? const Color(0xFF141218) : const Color(0xFFFDFBFF)) : (dark ? Colors.black : const Color(0xFFF6F6F8));
    final bubbleR = material ? const Color(0xFFE4E8F0) : (dark ? const Color(0xFF2B2F34) : const Color(0xFFDFE4E9));
    final bubbleS = material ? const Color(0xFF0B57D0) : const Color(0xFF756D7B);
    return Container(
      height: 96,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(height: 8, width: material ? 70 : 40, decoration: BoxDecoration(color: o.sub.withOpacity(.5), borderRadius: BorderRadius.circular(4))),
        const Spacer(),
        Container(height: 16, width: 54, decoration: BoxDecoration(color: bubbleR, borderRadius: BorderRadius.circular(10))),
        const SizedBox(height: 5),
        Align(alignment: Alignment.centerRight, child: Container(height: 16, width: 44, decoration: BoxDecoration(color: bubbleS, borderRadius: BorderRadius.circular(10)))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    return AnimatedBuilder(
      animation: state,
      builder: (c, _) => SPage('Apparence', [
        const SSection("Style de l'interface"),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _styleTile(context, o, 'oneui', 'One UI', 'Style Samsung Messages, fidèle à la One UI.'),
            _styleTile(context, o, 'material', 'Material You', 'Comme Google Messages sous Android 16 : couleurs de votre fond d\'écran.'),
          ]),
        ),
        const SizedBox(height: 14),
        const SSection('Thème'),
        SGroup([
          for (final e in const {'system': 'Système', 'light': 'Clair', 'dark': 'Sombre'}.entries)
            SRow(e.value,
                trailing: Icon(state.themeMode == e.key ? Icons.radio_button_checked : Icons.radio_button_off,
                    color: state.themeMode == e.key ? o.accent : o.sub),
                onTap: () => state.setString('themeMode', e.key)),
        ]),
        const SSection('Taille du texte'),
        SGroup([
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Row(children: [
              Text('A', style: TextStyle(color: o.sub, fontSize: 13)),
              Expanded(
                child: Slider(
                  min: 0.85, max: 1.4, divisions: 11, value: state.textScale,
                  onChanged: (v) => state.setDouble('textScale', v),
                ),
              ),
              Text('A', style: TextStyle(color: o.sub, fontSize: 22)),
            ]),
          ),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Emoji et effets fun
// ---------------------------------------------------------------------------
class FunPage extends StatelessWidget {
  final AppState state;
  const FunPage({super.key, required this.state});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: state,
        builder: (c, _) => SPage('Emoji et effets fun', [
          SGroup([
            SRow('Gros emoji',
                subtitle: "Un à trois emoji seuls s'affichent en grand, sans bulle.",
                toggle: state.bigEmoji, onToggle: (v) => state.setBool('bigEmoji', v)),
            SRow('Effets plein écran',
                subtitle: 'Confettis pour « bravo » ou 🎉, cœurs pour « je t\'aime » ou ❤️.',
                toggle: state.funEffects, onToggle: (v) => state.setBool('fun', v)),
            SRow('Réactions rapides',
                subtitle: "Appui long sur un message : 👍 ❤️ 😂 😮 😢 🙏.",
                toggle: true, enabled: false),
          ]),
        ]),
      );
}

// ---------------------------------------------------------------------------
// Clavier
// ---------------------------------------------------------------------------
class KeyboardPage extends StatelessWidget {
  final AppState state;
  const KeyboardPage({super.key, required this.state});
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: state,
        builder: (c, _) => SPage('Clavier PyramidMessages', [
          SGroup([
            SRow('Utiliser le clavier PyramidMessages',
                subtitle: "Remplace le clavier du système dans l'application.",
                toggle: state.useBulleKeyboard, onToggle: (v) => state.setBool('bulleKb', v)),
            SRow('Correction automatique', toggle: state.autoCorrect, onToggle: (v) => state.setBool('autocorrect', v)),
            SRow('Vibration des touches', toggle: state.hapticKeys, onToggle: (v) => state.setBool('haptic', v)),
          ]),
          const SSection('Langues'),
          SGroup([
            for (final l in kbLayouts.values)
              SRow(l.name,
                  trailing: Icon(state.kbLangs.contains(l.code) ? Icons.check_box : Icons.check_box_outline_blank,
                      color: state.kbLangs.contains(l.code) ? OneUi.of(context).accent : OneUi.of(context).sub),
                  onTap: () {
                    final cur = [...state.kbLangs];
                    if (cur.contains(l.code)) {
                      if (cur.length > 1) cur.remove(l.code);
                    } else {
                      cur.add(l.code);
                    }
                    state.setStringList('kbLangs', cur);
                    if (!cur.contains(state.kbLang)) state.setString('kbLang', cur.first);
                  }),
          ]),
        ]),
      );
}

// ---------------------------------------------------------------------------
// Fond d'écran (global ou pour une conversation)
// ---------------------------------------------------------------------------
class WallpaperPage extends StatefulWidget {
  final AppState state;
  final String? threadKey; // null = pour toutes les conversations
  const WallpaperPage({super.key, required this.state, this.threadKey});
  @override
  State<WallpaperPage> createState() => _WallpaperPageState();
}

class _WallpaperPageState extends State<WallpaperPage> {
  AppState get st => widget.state;
  String get current => widget.threadKey == null ? st.wallpaper : st.wallpaperFor(widget.threadKey!);

  Future<void> _set(String spec) async {
    final k = widget.threadKey == null ? 'wall' : 'wall_${widget.threadKey}';
    await st.setString(k, spec);
    if (mounted) setState(() {});
  }

  Future<void> _pickPhoto() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 1600);
    if (x == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final dest = '${dir.path}/wall_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(x.path).copy(dest);
    await _set('img:$dest');
  }

  Widget _tile(OneUi o, String spec, {Widget? child}) {
    final sel = current == spec;
    return GestureDetector(
      onTap: () => _set(spec),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: sel ? o.accent : Colors.transparent, width: 3),
        ),
        padding: const EdgeInsets.all(2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Container(
            decoration: wallpaperDecoration(spec, o),
            alignment: Alignment.center,
            child: child ?? (sel ? Icon(Icons.check_circle, color: o.accent) : null),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    final spec = current;
    final dark = wallpaperIsDark(spec, o);
    return SPage(widget.threadKey == null ? "Fond d'écran des discussions" : "Fond d'écran de la conversation", [
      // aperçu
      Container(
        height: 220,
        margin: const EdgeInsets.fromLTRB(40, 0, 40, 18),
        decoration: wallpaperDecoration(spec, o, dim: st.wallDim).copyWith(borderRadius: BorderRadius.circular(24)),
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(color: o.recvBubble, borderRadius: BorderRadius.circular(18)),
            child: Text('Salut !', style: TextStyle(color: o.recvText)),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: o.sentBubble, borderRadius: BorderRadius.circular(18)),
              child: Text('Coucou', style: TextStyle(color: o.sentText)),
            ),
          ),
          const Spacer(),
          Text(dark ? 'Texte clair' : 'Texte sombre', style: TextStyle(color: dark ? Colors.white70 : Colors.black54, fontSize: 12)),
        ]),
      ),
      const SSection('Dégradés'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: GridView.count(
          crossAxisCount: 4, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 0.62,
          shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          children: [
            _tile(o, 'default', child: Text('Auto', style: TextStyle(color: o.chatText, fontSize: 13))),
            for (var i = 0; i < wallGradients.length; i++) _tile(o, 'g:$i'),
          ],
        ),
      ),
      const SizedBox(height: 14),
      const SSection('Couleurs unies'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: GridView.count(
          crossAxisCount: 4, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.2,
          shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          children: [for (var i = 0; i < wallColors.length; i++) _tile(o, 'c:$i')],
        ),
      ),
      const SizedBox(height: 14),
      SGroup([
        SRow('Choisir une photo', subtitle: 'Depuis la galerie', onTap: _pickPhoto),
        if (spec.startsWith('img:'))
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 14, 8),
            child: Row(children: [
              Text('Assombrir', style: TextStyle(color: o.text, fontSize: 16)),
              Expanded(child: Slider(min: 0, max: 0.7, value: st.wallDim, onChanged: (v) async {
                await st.setDouble('wallDim', v);
                setState(() {});
              })),
            ]),
          ),
        if (widget.threadKey != null)
          SRow('Utiliser le fond général', onTap: () async {
            await st.prefs?.remove('wall_${widget.threadKey}');
            st.touch();
            if (mounted) setState(() {});
          }),
      ]),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Numéros bloqués
// ---------------------------------------------------------------------------
class BlockedPage extends StatefulWidget {
  final AppState state;
  const BlockedPage({super.key, required this.state});
  @override
  State<BlockedPage> createState() => _BlockedPageState();
}

class _BlockedPageState extends State<BlockedPage> {
  final ctl = TextEditingController();
  AppState get st => widget.state;

  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    final list = st.blocked.toList()..sort();
    return SPage('Numéros bloqués', [
      SGroup([
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 6, 10, 6),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: ctl,
                keyboardType: TextInputType.phone,
                style: TextStyle(color: o.text, fontSize: 17),
                decoration: InputDecoration(hintText: 'Ajouter un numéro', hintStyle: TextStyle(color: o.sub), border: InputBorder.none),
              ),
            ),
            TextButton(
              onPressed: () async {
                final key = await st.engine.keyFor(ctl.text.trim());
                if (key.isEmpty) return;
                await st.addToList('blocked', key);
                ctl.clear();
                setState(() {});
              },
              child: Text('Bloquer', style: TextStyle(color: o.accent)),
            ),
          ]),
        ),
      ]),
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.all(28),
          child: Text("Aucun numéro bloqué. Les messages d'un numéro bloqué sont jetés à la réception (Android).",
              style: TextStyle(color: o.sub, height: 1.35)),
        )
      else
        SGroup([
          for (final k in list)
            SRow(k,
                trailing: Icon(Icons.close, color: o.sub),
                onTap: () async {
                  await st.toggleInList('blocked', k);
                  setState(() {});
                }),
        ]),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Messages favoris
// ---------------------------------------------------------------------------
class StarredPage extends StatefulWidget {
  final AppState state;
  const StarredPage({super.key, required this.state});
  @override
  State<StarredPage> createState() => _StarredPageState();
}

class _StarredPageState extends State<StarredPage> {
  List<Msg>? items;
  AppState get st => widget.state;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ids = st.starred;
    final out = <Msg>[];
    for (final c in st.conversations) {
      for (final m in await st.engine.thread(c.key)) {
        if (ids.contains('${m.id}')) out.add(m);
      }
    }
    out.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    if (mounted) setState(() => items = out);
  }

  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    final l = items;
    return SPage('Messages favoris', [
      if (l == null)
        const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
      else if (l.isEmpty)
        Padding(
          padding: const EdgeInsets.all(28),
          child: Text("Aucun favori. Appui long sur un message ▸ Ajouter aux favoris.", style: TextStyle(color: o.sub)),
        )
      else
        SGroup([
          for (final m in l)
            SRow(m.preview, subtitle: '${m.outgoing ? "Vous" : m.address} · ${dayLabel(m.time)} ${hhmm(m.time)}'),
        ]),
    ]);
  }
}
