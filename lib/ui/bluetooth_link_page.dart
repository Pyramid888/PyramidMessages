import 'dart:io';

import 'package:flutter/material.dart';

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
  final MapPhoneBridge mapBridge = MapPhoneBridge.instance;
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
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _card(o, [
        const Icon(Icons.bluetooth_connected, size: 36),
        const SizedBox(height: 12),
        Text('Associer ce téléphone à Windows',
            style: TextStyle(color: o.text, fontSize: 20, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(
          'Aucune application compagnon n’est nécessaire sur le téléphone. Associez simplement ce PC dans les paramètres Bluetooth Android, puis ouvrez les options de l’appareil associé et autorisez le partage des messages (profil MAP), si cette option est proposée.',
          style: TextStyle(color: o.sub, fontSize: 14, height: 1.4),
        ),
        const SizedBox(height: 12),
        Text(
          'StrasseMessages n’a pas besoin d’être l’application SMS par défaut pour la liaison Windows. La disponibilité dépend du fabricant et du support du profil Message Access.',
          style: TextStyle(color: o.text, fontSize: 13, height: 1.4),
        ),
      ]),
      _card(o, [
        Text('Sur le PC Windows', style: TextStyle(color: o.text, fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(
          'Ouvrez StrasseMessages, allez dans Réglages > Liaison Bluetooth MAP, recherchez les services de messagerie associés et sélectionnez ce téléphone. Gardez le Bluetooth activé sur les deux appareils.',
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
            mapBridge.isAppleDevice
                ? 'iOS annonce le profil MAP, mais Apple ne permet pas l’envoi de messages depuis un PC. L’accès à l’historique peut aussi être limité selon la version iOS ; la récupération en direct des notifications iPhone n’est pas encore prise en charge.'
                : mapBridge.canSendMessages
                    ? 'Les messages exposés par le téléphone sont synchronisés dans StrasseMessages. Les SMS envoyés depuis Windows passent par le service de messagerie Bluetooth du téléphone. StrasseMessages n’a pas besoin d’être l’application SMS par défaut.'
                    : 'Le téléphone est connecté, mais son service MAP n’autorise pas l’envoi. La synchronisation dépend des dossiers que le téléphone expose.',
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
          'Le téléphone doit exposer le profil Message Access (MAP). Sur Android, la disponibilité dépend du fabricant et des autorisations Bluetooth accordées à Windows. iOS annonce MAP, mais ne permet pas l’envoi par ce profil et peut limiter l’accès à l’historique des messages.',
          style: TextStyle(color: o.sub, fontSize: 13, height: 1.4),
        ),
      ]),
    ]);
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final o = OneUi.of(context);
    return AnimatedBuilder(
      animation: mapBridge,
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
