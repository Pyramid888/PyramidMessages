# PyramidMessages (Flutter : Android + iPhone)

⚠️ Code jamais compilé ni lancé par moi (pas de SDK Flutter/Android/Xcode dans mon environnement) : prévoyez quelques erreurs à corriger au premier build.

## Compiler (Android)
```
flutter create --org fr.lastapps --project-name bulle --platforms android,ios bulle_app
cd bulle_app
# dézippez PyramidMessages_flutter.zip par-dessus (écraser)
rm -f test/widget_test.dart
python3 tools/patch_android.py     # minSdk 26, dépendances Gradle, Info.plist, pont Swift iOS, droit Apple
flutter pub get
flutter run
```

## Compiler l'iPhone SANS Mac (GitHub Actions)
Poussez ce dossier sur GitHub, puis Actions ▸ Run workflow :
- **ios-sideload** : `.ipa` non signé, sans compte payant ni droit Apple. À installer avec SideStore / AltStore / Sideloader (identifiant Apple gratuit, à renouveler tous les 7 jours). Messages envoyés via la feuille Messages d'iOS (vous touchez « Envoyer ») : SMS, MMS photo/vocal, RCS/iMessage selon le destinataire. Aucune lecture des messages reçus (Apple l'interdit sans le droit).
- **ios** : `.ipa` signé avec le droit « messagerie par défaut » (envoi et réception directs, sans toucher « Envoyer »). Secrets à créer : voir l'en-tête de `.github/workflows/ios.yml`.

## Fonctions
- Style **One UI** (par défaut) ou **Material You**, thème clair/sombre/système, taille du texte.
- Réponse à un message, réactions (locales + option « par SMS »), SMS/MMS, vocaux, photos.
- Envoi hors ligne (file d'attente), envoi programmé, annulation d'envoi (5 s).
- Fond d'écran des discussions (global ou par conversation), gros emoji et effets plein écran activables.
- Épingler, sourdine, numéros bloqués, messages favoris, recherche dans la conversation, transfert, « Copier le code », liens cliquables.
- Clavier intégré façon Samsung, multilingue (FR/EN/ES/DE/IT/PT/NL), autocorrection, emoji.
- iPhone : noms de contacts et recherche (autorisation Contacts).

## RCS / MMS : état réel
- **Android** : SMS et MMS directs (appli SMS par défaut, une validation Android). **Pas de RCS** : Android ne l'ouvre qu'à Google Messages. Le menu ⋮ d'une conversation propose « Envoyer via Google Messages » (texte, photo, vocal).
- **iPhone, avec le droit Apple (UE, iOS 26+)** : SMS, MMS (texte, photo, vocal) et RCS texte envoyés et reçus directement via TelephonyMessagingKit (`tools/ios/IosTelephonyMessaging.swift`, ajouté à `AppDelegate.swift` par `patch_android.py`). Le script ajoute `com.apple.developer.carrier-messaging-app` au projet ; Apple doit accorder ce droit à votre compte (payant, UE) et il doit figurer dans le profil de signature. Ensuite : Réglages ▸ Apps ▸ Apps par défaut ▸ Messagerie.
- **Non vérifié dans la doc Apple** : lecture du numéro d'expéditeur et du texte d'un SMS reçu (extraits de façon indirecte), type exact des identifiants de message. Si le build échoue, regardez d'abord `tools/ios/IosTelephonyMessaging.swift`.
- Pas fait : photos en RCS (elles partent en MMS), RCS de groupe, lecture des messages reçus en mode feuille Messages.

## Autres limites
- Blocage de numéros et sourdine appliqués côté natif Android uniquement.
- Police Samsung One UI indisponible (Roboto). Clavier : uniquement dans l'appli, pas de saisie gestuelle.
