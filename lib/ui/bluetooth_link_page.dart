import 'dart:io';

import 'package:flutter/material.dart';

import '../data/bluetooth_link.dart';
import '../data/map_phone_bridge.dart';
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
  final MapPhoneBridge mapBridge = MapPhoneBridge.instance;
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

  Future<void> _scanMap() async {
    await _run(() async {
      await mapBridge.discover();
    });
  }

  Future<void> _connectMap(MapPhoneDevice phone) async {
    await _run(() async {
      await mapBridge.connectTo(phone);
      await widget.state.engine.importHistory();
    });
  }

  Future<void> _disconnectMap() async {
    await _run(mapBridge.disconnect);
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
          'Le téléphone Android doit autoriser PyramidMessages à gérer les SMS et être défini comme application SMS par défaut. Les MMS utilisent la connexion mobile.',
          style: TextStyle(color: o.sub, fontSize: 13, height: 1.4),
        ),
      ]),
    ]);
  }

  Widget _windowsView(OneUi o) {
    final connected = mapBridge.isConnected;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _card(o, [
        const Icon(Icons.bluetooth_connected, size: 36),
        const SizedBox(height: 12),
        Text(connected ? 'Téléphone connecté' : 'Relier un téléphone',
            style: TextStyle(color: o.text, fontSize: 20, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(
          'Associez d’abord votre téléphone dans Paramètres Windows > Bluetooth et appareils. Activez le partage des messages dans les options Bluetooth du téléphone, puis recherchez son service MAP ici.',
          style: TextStyle(color: o.sub, fontSize: 14, height: 1.4),
        ),
        const SizedBox(height: 16),
        if (connected)
          _action(o, 'Déconnecter', _disconnectMap, icon: Icons.link_off)
        else
          _action(
            o,
            mapBridge.isScanning ? 'Recherche en cours…' : 'Rechercher les téléphones associés',
            _scanMap,
            icon: Icons.search,
          ),
      ]),
      if (mapBridge.devices.isNotEmpty && !connected)
        _card(o, [
          Text('Services de messagerie détectés', style: TextStyle(color: o.text, fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          for (final phone in mapBridge.devices)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(phone.isAppleDevice ? Icons.phone_iphone : Icons.phone_android, color: o.text),
              title: Text(phone.name, style: TextStyle(color: o.text)),
              subtitle: Text('Profil Bluetooth MAP disponible', style: TextStyle(color: o.sub)),
              trailing: const Icon(Icons.chevron_right),
              onTap: _busy ? null : () => _connectMap(phone),
            ),
        ]),
      if (connected)
        _card(o, [
          Text(mapBridge.deviceName ?? 'Téléphone connecté',
              style: TextStyle(color: o.text, fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(
            mapBridge.canSendMessages
                ? 'Les messages accessibles sur le téléphone sont synchronisés dans PyramidMessages. Les SMS envoyés depuis Windows passent par le service de messagerie Bluetooth du téléphone. PyramidMessages n’a pas besoin d’être l’application SMS par défaut.'
                : 'Ce téléphone expose ses messages par Bluetooth MAP en lecture et synchronisation. iOS ne permet pas l’envoi de messages depuis un PC avec ce profil.',
            style: TextStyle(color: o.sub, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: _busy ? null : _disconnectMap,
            icon: const Icon(Icons.link_off),
            label: const Text('Déconnecter ce téléphone'),
          ),
        ]),
      _card(o, [
        Text('Compatibilité', style: TextStyle(color: o.text, fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(
          'Le téléphone doit exposer le profil Message Access (MAP). Sur Android, la disponibilité dépend du fabricant et des autorisations Bluetooth accordées à Windows. Sur iPhone, la synchronisation est disponible, mais Apple ne prend pas en charge l’envoi par MAP.',
          style: TextStyle(color: o.sub, fontSize: 13, height: 1.4),
        ),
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
      animation: Listenable.merge([link, mapBridge]),
      builder: (context, _) => Scaffold(
        backgroundColor: o.bg,
        appBar: AppBar(
          backgroundColor: o.bg,
          foregroundColor: o.text,
          elevation: 0,
          title: Text(Platform.isWindows ? 'Liaison Bluetooth MAP' : 'Liaison avec Windows'),
        ),
        body: ListView(
          padding: const EdgeInsets.only(top: 12, bottom: 40),
          children: [
            if (_error != null)
              _card(o, [Text(_error!, style: const TextStyle(color: Colors.red))]),
            if (Platform.isWindows)
              _windowsView(o)
            else if (Platform.isAndroid)
              _phoneView(o)
            else
              _card(o, [
                Text('Cette fonction est disponible sur Android et Windows.', style: TextStyle(color: o.text)),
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
