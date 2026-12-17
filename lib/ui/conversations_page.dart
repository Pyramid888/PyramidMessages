import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../main.dart' show requestSmsPermissions;
import '../theme/one_ui.dart';
import 'chat_page.dart';
import 'new_conversation_page.dart';
import 'settings_pages.dart';
import 'widgets.dart';

class ConversationsPage extends StatefulWidget {
  final AppState state;
  const ConversationsPage({super.key, required this.state});
  @override
  State<ConversationsPage> createState() => _ConversationsPageState();
}

class _ConversationsPageState extends State<ConversationsPage> {
  bool searching = false;
  String query = '';
  bool selecting = false;
  final selected = <String>{};
  final searchCtl = TextEditingController();

  AppState get st => widget.state;

  @override
  void initState() {
    super.initState();
    st.addListener(_r);
    WidgetsBinding.instance.addPostFrameCallback((_) => _firstRun());
  }

  void _r() {
    if (mounted) setState(() {});
  }

  Future<void> _firstRun() async {
    if (st.engine.platform != 'android') return;
    final granted = await requestSmsPermissions();
    if (!granted || !mounted) return;
    await st.onPermissionsGranted();
    if (!st.isDefault) await st.becomeDefault();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    st.removeListener(_r);
    searchCtl.dispose();
    super.dispose();
  }

  Future<void> _grant() async {
    if (st.engine.platform == 'android') {
      final ok = await requestSmsPermissions();
      if (ok) {
        await st.onPermissionsGranted();
        if (!st.isDefault) await st.becomeDefault();
      }
    } else {
      await st.engine.openDefaultAppSettings();
    }
    if (mounted) setState(() {});
  }

  void _openChat(Conversation c) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => ChatPage(state: st, address: c.address, key_: c.key)));
  }

  List<Conversation> get visible {
    if (query.isEmpty) return st.conversations;
    final q = query.toLowerCase();
    return st.conversations
        .where((c) => c.title.toLowerCase().contains(q) || c.last.body.toLowerCase().contains(q))
        .toList();
  }

  void _exitSelection() => setState(() {
        selecting = false;
        selected.clear();
      });

  Future<void> _menu(Offset pos) async {
    final o = OneUi.of(context);
    final v = await showMenu<String>(
      context: context,
      color: o.popup,
      elevation: 6,
      shadowColor: Colors.black,
      constraints: const BoxConstraints(minWidth: 236, maxWidth: 280),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, 14, 0),
      items: [
        for (final e in const {
          'delete': 'Supprimer',
          'read': 'Tout marquer comme lu',
          'starred': 'Messages favoris',
          'blocked': 'Numéros bloqués',
          'settings': 'Réglages',
        }.entries)
          PopupMenuItem(
              value: e.key, height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 26),
              child: Text(e.value, style: TextStyle(color: o.text, fontSize: 17))),
      ],
    );
    if (!mounted) return;
    switch (v) {
      case 'delete':
        setState(() => selecting = true);
      case 'read':
        await st.engine.markAllRead();
        await st.refresh();
      case 'starred':
        Navigator.push(context, MaterialPageRoute(builder: (_) => StarredPage(state: st)));
      case 'blocked':
        Navigator.push(context, MaterialPageRoute(builder: (_) => BlockedPage(state: st)));
      case 'settings':
        Navigator.push(context, MaterialPageRoute(builder: (_) => MessagesSettingsPage(state: st)));
    }
  }

  Future<void> _deleteSelected() async {
    final n = selected.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(n == 1 ? 'Supprimer 1 conversation ?' : 'Supprimer $n conversations ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok == true) {
      for (final k in selected.toList()) {
        await st.engine.deleteThread(k);
      }
    }
    _exitSelection();
    await st.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    final list = visible;
    final top = MediaQuery.of(context).padding.top;
    return PopScope(
      canPop: !selecting && !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          selecting = false;
          selected.clear();
          searching = false;
          query = '';
          searchCtl.clear();
        });
      },
      child: Scaffold(
        backgroundColor: o.bg,
        floatingActionButton: selecting ? null : _fab(o),
        body: ListView(
          padding: EdgeInsets.only(top: top, bottom: 120),
          physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
          children: [
            if (o.material) _materialHeader(o) else _oneUiHeader(o),
            _banner(o),
            if (!o.material && !selecting) _tabs(o),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 120),
                child: Center(
                  child: Text(query.isEmpty ? 'Aucun message' : 'Aucun résultat', style: TextStyle(color: o.sub, fontSize: 16)),
                ),
              )
            else
              for (final c in list) _row(o, c),
          ],
        ),
      ),
    );
  }

  // ---- en-tête One UI : titre moyen à gauche, loupe et ⋮ à droite ----
  Widget _oneUiHeader(OneUi o) {
    if (selecting) return _selectionBar(o);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 52, 10, 14),
      child: Row(children: [
        Expanded(
          child: searching
              ? TextField(
                  controller: searchCtl, autofocus: true,
                  style: TextStyle(color: o.text, fontSize: 20),
                  decoration: InputDecoration(hintText: 'Rechercher', hintStyle: TextStyle(color: o.sub), border: InputBorder.none),
                  onChanged: (v) => setState(() => query = v),
                )
              : Text('Messages', style: TextStyle(color: o.text, fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -0.2)),
        ),
        IconButton(
          icon: Icon(searching ? Icons.close : Icons.search, color: o.text, size: 26),
          onPressed: () => setState(() {
            searching = !searching;
            query = '';
            searchCtl.clear();
          }),
        ),
        _moreButton(o),
      ]),
    );
  }

  Widget _moreButton(OneUi o) => Builder(
        builder: (c) => IconButton(
          icon: Icon(Icons.more_vert, color: o.text, size: 26),
          onPressed: () {
            final box = c.findRenderObject() as RenderBox;
            final p = box.localToGlobal(Offset(0, box.size.height * 0.6));
            _menu(p);
          },
        ),
      );

  // ---- en-tête Material You : barre de recherche arrondie ----
  Widget _materialHeader(OneUi o) {
    if (selecting) return _selectionBar(o);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Container(
        height: 56,
        padding: const EdgeInsets.only(left: 18, right: 6),
        decoration: BoxDecoration(color: o.scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(28)),
        child: Row(children: [
          Icon(Icons.search, color: o.sub),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: searchCtl,
              style: TextStyle(color: o.text, fontSize: 16),
              decoration: InputDecoration(hintText: 'Rechercher des conversations', hintStyle: TextStyle(color: o.sub), border: InputBorder.none),
              onChanged: (v) => setState(() => query = v),
            ),
          ),
          _moreButton(o),
        ]),
      ),
    );
  }

  Widget _selectionBar(OneUi o) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 50, 6, 10),
        child: Row(children: [
          IconButton(icon: Icon(Icons.close, color: o.text), onPressed: _exitSelection),
          Expanded(
            child: Text(selected.isEmpty ? 'Sélectionner' : '${selected.length} sélectionnée(s)',
                style: TextStyle(color: o.text, fontSize: 20, fontWeight: FontWeight.w500)),
          ),
          IconButton(
            icon: Icon(Icons.push_pin_outlined, color: o.text),
            onPressed: selected.isEmpty
                ? null
                : () async {
                    for (final k in selected) {
                      await st.toggleInList('pinned', k);
                    }
                    _exitSelection();
                    await st.refresh();
                  },
          ),
          IconButton(
            icon: Icon(Icons.notifications_off_outlined, color: o.text),
            onPressed: selected.isEmpty
                ? null
                : () async {
                    for (final k in selected) {
                      await st.toggleInList('muted', k);
                    }
                    _exitSelection();
                  },
          ),
          IconButton(icon: Icon(Icons.delete_outline, color: o.text), onPressed: selected.isEmpty ? null : _deleteSelected),
        ]),
      );

  Widget _fab(OneUi o) {
    void go() => Navigator.push(context, MaterialPageRoute(builder: (_) => NewConversationPage(state: st)));
    if (o.material) {
      return FloatingActionButton.extended(
        onPressed: go,
        backgroundColor: o.fab,
        foregroundColor: o.fabIcon,
        elevation: 2,
        icon: const Icon(Icons.chat_outlined),
        label: const Text('Démarrer un chat', style: TextStyle(fontWeight: FontWeight.w600)),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14, right: 2),
      child: Material(
        color: o.fab,
        elevation: 4,
        shadowColor: Colors.black87,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: go,
          child: SizedBox(width: 66, height: 66, child: Icon(Icons.add_comment_outlined, color: o.fabIcon, size: 28)),
        ),
      ),
    );
  }

  Widget _tabs(OneUi o) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 20, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text('Reçus', style: TextStyle(color: o.text, fontSize: 16, fontWeight: FontWeight.w500)),
            ),
            Container(height: 2, width: 48, color: o.text),
          ]),
          const SizedBox(width: 34),
          Padding(padding: const EdgeInsets.only(bottom: 3), child: Icon(Icons.add, color: o.text, size: 24)),
        ]),
      );

  Widget _banner(OneUi o) {
    if (!st.ready) return const SizedBox.shrink();
    String? title, body, button;
    if (st.engine.platform == 'android' && !st.isDefault) {
      title = 'Définir comme appli SMS';
      body = 'Pour recevoir et envoyer vos SMS/MMS, PyramidMessages doit être votre appli de messages par défaut.';
      button = 'Définir par défaut';
    } else if (st.engine.platform == 'ios' && !st.engine.isFullSmsApp) {
      title = 'Choisir PyramidMessages comme messagerie';
      body = "Dans l'UE (iOS 26+) : Réglages ▸ Apps ▸ Apps par défaut ▸ Messagerie. Sinon, l'envoi passe par la feuille d'envoi du système.";
      button = 'Ouvrir les réglages';
    }
    if (title == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 6),
      decoration: BoxDecoration(color: o.card, borderRadius: BorderRadius.circular(26)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: TextStyle(color: o.text, fontSize: 17, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Text(body!, style: TextStyle(color: o.sub, fontSize: 14, height: 1.35)),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(onPressed: _grant, child: Text(button!, style: TextStyle(color: o.accent, fontSize: 15, fontWeight: FontWeight.w500))),
        ),
      ]),
    );
  }

  Widget _row(OneUi o, Conversation c) {
    final sel = selected.contains(c.key);
    final m = c.last;
    final unread = c.unread > 0;
    final pinned = st.pinned.contains(c.key);
    final muted = st.muted.contains(c.key);
    final scheduled = m.outgoing && m.status == St.queued && m.timestamp > DateTime.now().millisecondsSinceEpoch + 1000;
    return InkWell(
      onTap: () {
        if (selecting) {
          setState(() => sel ? selected.remove(c.key) : selected.add(c.key));
        } else {
          _openChat(c);
        }
      },
      onLongPress: () => setState(() {
        selecting = true;
        selected.add(c.key);
      }),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          if (selecting)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Icon(sel ? Icons.check_circle : Icons.radio_button_unchecked, color: sel ? o.accent : o.sub),
            ),
          Avatar(name: c.title, hasName: c.hasName, size: 52),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                if (pinned) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.push_pin, size: 14, color: o.sub)),
                Expanded(
                  child: Text(c.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: o.text, fontSize: 17, fontWeight: o.material ? (unread ? FontWeight.w700 : FontWeight.w500) : FontWeight.w600)),
                ),
                if (muted) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.notifications_off, size: 14, color: o.sub)),
                const SizedBox(width: 8),
                Text(scheduled ? 'Programmé' : listTime(m.time),
                    style: TextStyle(color: unread && o.material ? o.text : o.sub, fontSize: 13, fontWeight: FontWeight.w400)),
              ]),
              const SizedBox(height: 3),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: m.isImage && m.body.isEmpty
                      ? Row(children: [
                          Icon(Icons.image_outlined, size: 18, color: o.sub),
                          const SizedBox(width: 6),
                          Text('Image', style: TextStyle(color: o.sub, fontSize: 14.5)),
                        ])
                      : Text(m.preview,
                          maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: unread && o.material ? o.text : o.sub, fontSize: 14.5, height: 1.28)),
                ),
                if (unread)
                  Container(
                    margin: const EdgeInsets.only(left: 10),
                    constraints: const BoxConstraints(minWidth: 22),
                    height: 22,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: o.badge, borderRadius: BorderRadius.circular(11)),
                    child: Text('${c.unread}', style: TextStyle(color: o.badgeText, fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
