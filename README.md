# StrasseMessages

A cross-platform messaging app for Android and Windows, with Bluetooth phone integration.

## Features

- SMS and MMS messaging on Android.
- Conversations, contacts, message search and notifications.
- Photo and voice-message support, depending on device and carrier capabilities.
- Light and dark themes, including One UI and Material You-inspired styles.
- Built-in multilingual keyboard.
- Bluetooth MAP/OBEX integration with compatible Android phones and limited iPhone support on Windows.

## Android

On first launch, grant the requested SMS, contacts and notification permissions, then set StrasseMessages as the default SMS app.

SMS and MMS are handled directly by StrasseMessages. A supported SIM card, mobile plan and network coverage are required.

RCS conversations are opened in Google Messages when available. RCS is not part of StrasseMessages' SMS/MMS engine.

## Windows

Run **StrasseMessages-Setup.exe** to install the application. Setup creates a Start Menu shortcut, optionally creates a Desktop shortcut, and registers an uninstaller in Windows Settings.

The Windows version uses Bluetooth MAP/OBEX to access messages on phones that expose the Message Access Profile:

1. Pair your phone with Windows in Bluetooth settings.
2. Allow message access on your phone when prompted.
3. Open **Settings > Bluetooth MAP Link** in StrasseMessages.

On Android, SMS sending is handled by the phone's Bluetooth service; StrasseMessages does not need to be installed on the phone or set as its default SMS app. Availability depends on the phone manufacturer and its Bluetooth permissions.

On iPhone, iOS exposes MAP but does not allow a PC to send messages through this profile. Access to message history may also be limited. Live iPhone message notifications, photos, MMS and voice messages are not supported by this connection.

## Compatibility

- Android 8.0 or later.
- Windows 10 or later.

## License

StrasseMessages is distributed under the GNU General Public License, version 3. See [LICENSE](LICENSE) for the full license text.

Copyright (c) Pyramid888. All rights reserved.

