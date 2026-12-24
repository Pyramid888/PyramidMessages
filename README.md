# StrasseMessages

StrasseMessages rassemble vos conversations dans une interface simple et personnalisable.

## Fonctionnalités

- Conversations et historique des messages.
- SMS et MMS sur Android.
- Envoi de photos et de messages vocaux selon les capacités de l’appareil et de l’opérateur.
- Contacts, recherche et notifications.
- Thèmes clair et sombre, styles One UI et Material You.
- Clavier intégré avec plusieurs langues.
- Liaison Bluetooth avec un téléphone Android ou un iPhone depuis Windows.

## Android

À la première ouverture, autorisez l’accès aux SMS, aux contacts et aux notifications, puis acceptez de définir StrasseMessages comme application SMS par défaut.

Les SMS et MMS sont ensuite gérés directement dans StrasseMessages. Une carte SIM active, un forfait compatible et une couverture mobile restent nécessaires.

Le RCS est ouvert dans Google Messages lorsqu’il est disponible. Il n’est pas intégré au moteur SMS/MMS Android de StrasseMessages.

## Windows

Téléchargez et lancez **StrasseMessages-Setup.exe** pour installer l’application dans votre profil Windows. L’installation crée un raccourci dans le menu Démarrer, propose un raccourci sur le Bureau et ajoute une entrée de désinstallation dans les paramètres Windows.

La version Windows utilise Bluetooth MAP/OBEX pour lire et synchroniser les messages des téléphones qui exposent le profil Message Access. Associez d’abord le téléphone dans les paramètres Bluetooth de Windows, autorisez l’accès aux messages sur le téléphone, puis ouvrez **Réglages > Liaison Bluetooth MAP** dans StrasseMessages.

Sur Android, l’envoi de SMS est transmis par le service Bluetooth du téléphone et ne nécessite pas que StrasseMessages soit son application SMS par défaut. La disponibilité dépend du fabricant et des autorisations Bluetooth du téléphone. Sur iPhone, iOS annonce MAP mais ne permet pas l’envoi depuis un PC par ce profil ; l’accès à l’historique des messages peut également être limité et les notifications iPhone en direct ne sont pas encore prises en charge. Les photos, MMS et messages vocaux ne sont pas transférés par cette liaison.

## Compatibilité

- Android 8.0 ou version ultérieure.
- Windows 10 ou version ultérieure.
