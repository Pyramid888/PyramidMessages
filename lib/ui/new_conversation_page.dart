import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import '../main.dart' show requestSmsPermissions;
import '../theme/one_ui.dart';
import 'chat_page.dart';
import 'widgets.dart';

class NewConversationPage extends StatefulWidget {
  final AppState state;
  final String? prefill;
  const NewConversationPage({super.key, required this.state, this.prefill});
  @override
  State<NewConversationPage> createState() => _NewConversationPageState();
}

class _NewConversationPageState extends State<NewConversationPage> {
  final ctl = TextEditingController();
  List<ContactHit> hits = [];
  bool denied = false;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  Future<void> _search(String q) async {
    final r = await widget.state.engine.searchContacts(q);
    if (mounted) setState(() => hits = r);
  }

  Future<void> _open(String address) async {
    final a = address.trim();
    if (a.isEmpty) return;
    final key = await widget.state.engine.keyFor(a);
    if (!mounted) return;
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => ChatPage(state: widget.state, address: a, key_: key, prefill: widget.prefill)));
  }

  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    final typed = ctl.text.trim();
    return Scaffold(
      backgroundColor: o.bg,
      appBar: AppBar(
        backgroundColor: o.bg, surfaceTintColor: Colors.transparent, elevation: 0,
        leading: IconButton(icon: Icon(Icons.arrow_back_ios_new, color: o.text), onPressed: () => Navigator.pop(context)),
        title: Text(widget.prefill != null ? 'Transférer à' : 'Nouveau message', style: TextStyle(color: o.text, fontSize: 22, fontWeight: FontWeight.w500)),
        centerTitle: false,
      ),
      body: Column(children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(color: o.card, borderRadius: BorderRadius.circular(26)),
          child: Row(children: [
            Text('À', style: TextStyle(color: o.sub, fontSize: 16)),
            const SizedBox(width: 14),
            Expanded(
              child: TextField(
                controller: ctl,
                autofocus: true,
                keyboardType: TextInputType.text,
                style: TextStyle(color: o.text, fontSize: 17),
                decoration: InputDecoration(
                    hintText: 'Nom ou numéro', hintStyle: TextStyle(color: o.sub), border: InputBorder.none),
                onChanged: (v) {
                  setState(() {});
                  _search(v.trim());
                },
                onSubmitted: _open,
              ),
            ),
            Material(
              color: o.dark ? const Color(0xFF3A3A3D) : const Color(0xFFE4E4E8),
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: typed.isEmpty ? null : () => _open(typed),
                child: SizedBox(width: 34, height: 34, child: Icon(Icons.arrow_forward, color: typed.isEmpty ? o.sub : o.text, size: 20)),
              ),
            ),
          ]),
        ),
        if (typed.isNotEmpty && RegExp(r'^[+\d\s().-]{3,}$').hasMatch(typed))
          ListTile(
            leading: const Avatar(name: '', hasName: false, size: 42),
            title: Text(typed, style: TextStyle(color: o.text)),
            subtitle: Text('Envoyer à ce numéro', style: TextStyle(color: o.sub)),
            onTap: () => _open(typed),
          ),
        Expanded(
          child: hits.isEmpty && widget.state.engine.isFullSmsApp
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(denied ? 'Accès aux contacts refusé.' : 'Aucun contact à afficher.', style: TextStyle(color: o.sub)),
                      TextButton(
                          onPressed: () async {
                            final ok = await requestSmsPermissions();
                            setState(() => denied = !ok);
                            _search(ctl.text.trim());
                          },
                          child: Text('Autoriser les contacts', style: TextStyle(color: o.accent))),
                    ]),
                  ),
                )
              : ListView.builder(
                  itemCount: hits.length,
                  itemBuilder: (c, i) {
                    final h = hits[i];
                    return ListTile(
                      leading: Avatar(name: h.name, hasName: true, size: 42),
                      title: Text(h.name, style: TextStyle(color: o.text)),
                      subtitle: Text(h.number, style: TextStyle(color: o.sub)),
                      onTap: () => _open(h.number),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
