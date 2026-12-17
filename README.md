# PyramidMessages

PyramidMessages rassemble vos conversations dans une interface simple et personnalisable.

## Fonctionnalités

- Conversations et historique des messages.
- SMS et MMS sur Android.
- SMS, MMS et RCS sur iPhone lorsque l’accès Apple à la messagerie opérateur est activé.
- Envoi de photos et de messages vocaux selon les capacités de l’appareil et de l’opérateur.
- Contacts, recherche et notifications.
- Thèmes clair et sombre, styles One UI et Material You.
- Clavier intégré avec plusieurs langues.

## Android

À la première ouverture, autorisez l’accès aux SMS, aux contacts et aux notifications, puis acceptez de définir PyramidMessages comme application SMS par défaut.

Les SMS et MMS sont ensuite gérés directement dans PyramidMessages. Une carte SIM active, un forfait compatible et une couverture mobile restent nécessaires.

Le RCS est ouvert dans Google Messages lorsqu’il est disponible. Il n’est pas intégré au moteur SMS/MMS Android de PyramidMessages.

## iPhone

PyramidMessages utilise le framework Apple TelephonyMessagingKit pour les SMS, MMS et RCS cellulaires.

L’envoi et la réception directs nécessitent :
- l’autorisation Apple « Default Carrier Messaging App » accordée à l’application ;
- un profil de signature contenant cette autorisation ;
- un compte Apple enregistré dans l’Union européenne et un iPhone utilisé dans l’Union européenne ;
- PyramidMessages sélectionnée comme application de messagerie de l’opérateur dans les réglages iOS.

Sans cette autorisation Apple, iOS ne permet pas à PyramidMessages d’accéder directement aux messages reçus. L’application peut ouvrir l’interface de composition système, dans laquelle l’envoi doit être confirmé.

La disponibilité des services dépend aussi de la version d’iOS, de la ligne mobile et de l’opérateur.

## Windows

La version Windows fournit l’interface de PyramidMessages et ses fonctions locales. L’envoi et la réception de SMS cellulaires nécessitent un téléphone ou un service téléphonique compatible ; un PC seul ne dispose pas automatiquement d’une ligne SMS.

## Compatibilité

- Android 8.0 ou version ultérieure.
- iPhone avec une version d’iOS compatible avec les fonctions proposées.
- Windows 10 ou version ultérieure.
