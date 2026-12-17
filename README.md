# PyramidMessages

PyramidMessages est une application de messagerie multiplateforme construite avec Flutter.

## Fonctionnalités

- Conversations et historique des messages.
- Envoi de SMS et de MMS sur Android.
- Envoi de SMS, MMS et RCS sur iPhone lorsque l’application dispose de l’autorisation Apple requise et est définie comme application de messagerie de l’opérateur.
- Envoi de photos et de messages vocaux lorsque le service de messagerie de la plateforme le permet.
- Contacts, recherche, notifications et thèmes clair/sombre.
- Clavier intégré et outils de conversation.

## Utilisation sur Android

1. Installez PyramidMessages.
2. Ouvrez l’application.
3. Autorisez l’accès aux SMS, aux contacts et aux notifications lorsque Android le demande.
4. Acceptez de définir PyramidMessages comme application SMS par défaut.
5. Les conversations SMS et MMS du téléphone deviennent accessibles dans l’application.

L’envoi et la réception dépendent d’une carte SIM active, du réseau mobile, du forfait et des paramètres de l’opérateur. Le RCS est transmis par Google Messages lorsqu’il est disponible ; il n’est pas géré directement par le moteur Android de PyramidMessages.

## Utilisation sur iPhone

PyramidMessages utilise TelephonyMessagingKit pour les SMS, MMS et RCS cellulaires.

Pour activer l’envoi et la réception directs :
1. L’application doit être compilée avec l’entitlement Apple « Default Carrier Messaging App ».
2. Apple doit avoir accordé cet entitlement au compte développeur et au profil de signature utilisés.
3. L’utilisateur doit avoir un compte Apple enregistré dans l’Union européenne et utiliser son iPhone dans l’Union européenne.
4. L’utilisateur doit choisir PyramidMessages comme application de messagerie de l’opérateur dans les réglages des applications par défaut.

Sans cet entitlement, l’application ne peut pas accéder directement à l’historique des SMS/MMS/RCS. Elle peut proposer la feuille de composition fournie par iOS ; l’utilisateur doit alors confirmer l’envoi dans l’interface système.

La disponibilité du service dépend également de la version d’iOS, de l’opérateur et de la configuration de la ligne.

## Utilisation sur Windows

La version Windows fournit l’interface de l’application et ses fonctions locales. Elle ne peut pas envoyer de SMS directement depuis un PC sans service téléphonique compatible. L’envoi et la réception cellulaires restent disponibles sur un téléphone pris en charge.

## Compilation avec Codemagic

Le fichier `codemagic.yaml` contient trois workflows :

- **android** : génère un APK Android.
- **ios** : compile l’application iOS sans signature et archive l’application `.app`.
- **windows** : génère une archive ZIP de la version Windows.

Les plateformes natives Android et iOS sont générées pendant le workflow à partir de la configuration Flutter du projet.

### Signature iOS

Le workflow iOS produit une application non signée. Pour installer et distribuer une version iOS, configurez la signature Apple dans Codemagic avec un certificat et un profil de provisioning valides. Pour les SMS/MMS/RCS directs, le profil doit également contenir l’entitlement Apple « Default Carrier Messaging App » accordé à votre compte.

### Configuration Android

L’application utilise l’identifiant de package `fr.lastapps.bulle` et nécessite Android 8.0 (API 26) ou une version ultérieure.

## Dépendances

Les dépendances Flutter sont déclarées dans `pubspec.yaml`. Les composants natifs Android utilisent AndroidX et WorkManager. La messagerie opérateur iOS utilise le framework Apple TelephonyMessagingKit.
