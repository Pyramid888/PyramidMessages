import 'dart:io';

import 'package:flutter/material.dart';

import '../data/bluetooth_link.dart';
import '../data/store.dart';
import '../theme/one_ui.dart';

class BluetoothLinkPage extends StatefulWidget {
  final AppState state;

  const BluetoothLinkPage({super.key, required this.state});

  @override
  State<BluetoothLinkPage> createState() => _BluetoothLinkPageState();
}

class _BluetoothLinkPageState extends State<BluetoothLinkPage> {
  final BluetoothLink link = BluetoothLink.instance;
  final TextEditingController _pinController = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _card(OneUi o, List<Widget> children) => Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: o.card, borderRadius: BorderRadius.circular(24)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  Widget _action(OneUi o, String label, VoidCallback? onPressed, {IconData? icon}) => SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _busy ? null : onPressed,
          icon: Icon(icon ?? Icons.bluetooth),
          label: Text(label),
          style: FilledButton.styleFrom(
            backgroundColor: o.accent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      );

  Future<void> _startPhone() async {
    await _run(() => widget.state.setWindowsBluetoothLink(true));
  }

  Future<void> _stopPhone() async {
    await _run(() => widget.state.setWindowsBluetoothLink(false));
  }

  Future<void> _scan() async {
    await _run(link.startScan);
  }

  Future<void> _connect(BluetoothPhone phone) async {
    await _run(() => link.connectTo(phone));
  }

  Future<void> _pair() async {
    await _run(() => link.pairWithCode(_pinController.text));
  }

  Future<void> _disconnect() async {
    await _run(link.disconnect);
  }

  Future<void> _forget() async {
    await _run(link.forgetPhone);
  }

  Widget _phoneView(OneUi o) {
    final active = widget.state.windowsBluetoothLinkEnabled || link.isPhoneAdvertising;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _card(o, [
        const Icon(Icons.bluetooth_connected, size: 36),
        const SizedBox(height: 12),
        Text(active ? 'Liaison activée' : 'Relier ce téléphone à Windows',
            style: TextStyle(color: o.text, fontSize: 20, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(
          'Windows pourra envoyer des SMS et MMS en utilisant la connexion mobile de ce téléphone. Gardez PyramidMessages ouvert pendant la connexion.',
          style: TextStyle(color: o.sub, fontSize: 14, height: 1.4),
        ),
        const SizedBox(height: 16),
        if (!active)
          _action(o, 'Activer la liaison Bluetooth', _startPhone)
        else
          _action(o, 'Désactiver la liaison', _stopPhone, icon: Icons.bluetooth_disabled),
      ]),
      if (active && link.pairingCode != null)
        _card(o, [
          Text('Code d’association', style: TextStyle(color: o.text, fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(link.pairingCode!, style: TextStyle(color: o.text, fontSize: 32, letterSpacing: 5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('Saisissez ce code dans PyramidMessages sur Windows. Il expire après 5 minutes.',
              style: TextStyle(color: o.sub, fontSize: 13, height: 1.35)),
        ])
      else if (active)
        _card(o, [
          Text('Prêt à se connecter', style: TextStyle(color: o.text, fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('Sur Windows, recherchez les téléphones à proximité puis choisissez PyramidMessages. Pour associer un nouvel ordinateur, désactivez puis réactivez la liaison afin de générer un nouveau code.',
              style: TextStyle(color: o.sub, fontSize: 13, height: 1.35)),
        ]),
      _card(o, [
        Text('Conditions', style: TextStyle(color: o.text, fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(
          Platform.isAndroid
              ? 'Le téléphone doit autoriser PyramidMessages à gérer les SMS et être défini comme application SMS par défaut. Les MMS utilisent la connexion mobile.'
              : 'Sur iPhone, l’envoi direct dépend de l’autorisation Apple de messagerie par défaut. Sans cette autorisation, iOS peut demander une validation dans l’application Messages. Le RCS dépend également de cette autorisation.',
          style: TextStyle(color: o.sub, fontSize: 13, height: 1.4),
        ),
      ]),
    ]);
  }

  Widget _windowsView(OneUi o) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _card(o, [
        const Icon(Icons.bluetooth_searching, size: 36),
        const SizedBox(height: 12),
        Text(link.isPaired ? 'Téléphone associé' : 'Relier un téléphone',
            style: TextStyle(color: o.text, fontSize: 20, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(
          'Activez la liaison Windows dans PyramidMessages sur Android ou iPhone. Les deux appareils doivent être à proximité et le Bluetooth activé.',
          style: TextStyle(color: o.sub, fontSize: 14, height: 1.4),
        ),
        const SizedBox(height: 16),
        if (link.isPaired)
          _action(o, 'Déconnecter', _disconnect, icon: Icons.link_off)
        else
          _action(o, link.isScanning ? 'Recherche en cours…' : 'Rechercher un téléphone', _scan, icon: Icons.search),
      ]),
      if (link.devices.isNotEmpty && !link.isConnected)
        _card(o, [
          Text('Téléphones détectés', style: TextStyle(color: o.text, fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          for (final phone in link.devices)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.phone_android),
              title: Text(phone.name, style: TextStyle(color: o.text)),
              subtitle: Text('Signal Bluetooth ' + phone.rssi.toString() + ' dBm', style: TextStyle(color: o.sub)),
              trailing: const Icon(Icons.chevron_right),
              onTap: _busy ? null : () => _connect(phone),
            ),
        ]),
      if (link.isConnected && !link.isPaired)
        _card(o, [
          Text('Code du téléphone', style: TextStyle(color: o.text, fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(
            controller: _pinController,
            keyboardType: TextInputType.number,
            maxLength: 8,
            decoration: const InputDecoration(labelText: 'Code à 8 chiffres', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          _action(o, 'Associer ce téléphone', _pair, icon: Icons.link),
        ]),
      if (link.isPaired)
        _card(o, [
          Text('Connexion sécurisée et prête', style: TextStyle(color: o.text, fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('Les nouveaux messages reçus sur le téléphone peuvent être synchronisés ici. Les SMS et MMS écrits dans PyramidMessages sur Windows sont transmis au téléphone associé.',
              style: TextStyle(color: o.sub, fontSize: 13, height: 1.4)),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: _busy ? null : _forget,
            icon: const Icon(Icons.link_off),
            label: const Text('Dissocier cet ordinateur'),
          ),
        ]),
      _card(o, [
        Text('À savoir', style: TextStyle(color: o.text, fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text('La liaison utilise Bluetooth Low Energy, pas Internet. Le téléphone doit rester à portée et PyramidMessages doit rester actif. Les pièces jointes envoyées depuis Windows sont limitées à 160 Ko par transfert.',
            style: TextStyle(color: o.sub, fontSize: 13, height: 1.4)),
      ]),
    ]);
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    return AnimatedBuilder(
      animation: link,
      builder: (context, _) => Scaffold(
        backgroundColor: o.bg,
        appBar: AppBar(
          backgroundColor: o.bg,
          foregroundColor: o.text,
          elevation: 0,
          title: const Text('Liaison avec Windows'),
        ),
        body: ListView(
          padding: const EdgeInsets.only(top: 12, bottom: 40),
          children: [
            if (_error != null)
              _card(o, [Text(_error!, style: const TextStyle(color: Colors.red))]),
            if (Platform.isWindows)
              _windowsView(o)
            else if (Platform.isAndroid || Platform.isIOS)
              _phoneView(o)
            else
              _card(o, [
                Text('Cette fonction est disponible sur Android, iPhone et Windows.', style: TextStyle(color: o.text)),
              ]),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
        ),
      ),
    );
  }
}
