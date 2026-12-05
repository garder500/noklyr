# Audit — « Assistant IA » (rôle d'assistant numérique Android)

Statut : analyse statique + vérification croisée AOSP/guide officiel. Aucun code modifié.
Symptôme : l'app est sélectionnable (ou non) comme assistant, mais le geste assistant n'ouvre rien — « ça ne fait rien ».

---

## 1. Cause racine n°1 — `android:recognitionService` manquant (bloquant, silencieux)

`apps/mobile/android/app/src/main/res/xml/noklyr_voice_interaction.xml:2-7`

```xml
<voice-interaction-service
    android:sessionService="com.noklyr.noklyr.NoklyrVoiceInteractionSessionService"
    android:supportsAssist="true"
    android:supportsLaunchVoiceAssistFromKeyguard="true"
    android:supportsLocalInteraction="false" />
```

L'attribut `android:recognitionService` est **obligatoire**. Absent, `VoiceInteractionServiceInfo`
lève `mParseError = "No recognitionService specified"` : le service est considéré invalide, l'app
n'apparaît pas dans la liste des assistants et **aucune erreur n'est loguée**. C'est exactement le
symptôme décrit.

Références :
- Guide AOSP « Create a VIA skeleton » : le XML d'exemple inclut toujours
  `sessionService` **et** `recognitionService` ; « all VIAs are also voice recognizer services ».
- Sample officiel `platform/development/samples/VoiceInteractionService/res/xml/voice_interaction.xml` :
  `android:recognitionService=""` présent.
- Retour d'expérience concordant : « You can't skip it [...] Leave it out and your app just
  doesn't appear in the assistant list, no error, no log, nothing. »

Corollaire : il faut aussi **implémenter** un `RecognitionService` (même stub) et le déclarer avec
`android.speech.RecognitionService`. L'app n'en a aucun aujourd'hui (elle consomme `SpeechRecognizer`
côté client, ce qui est différent). Un stub renvoyant `SpeechRecognizer.ERROR_CLIENT` suffit tant que
la dictée passe par `MlKitToolsService`/`DualSpeechRecognizer`.

## 2. Cause racine n°2 — service de session non exporté (bloquant)

`apps/mobile/android/app/src/main/AndroidManifest.xml:101-104`

```xml
<service
    android:name=".NoklyrVoiceInteractionSessionService"
    android:exported="false"                                  <!-- ← à passer à true -->
    android:permission="android.permission.BIND_VOICE_INTERACTION" />
```

C'est le **process système** (autre UID) qui bind ce service. Les trois services (interaction,
session, recognition) doivent être `android:exported="true"` ; la permission
`BIND_VOICE_INTERACTION` restreint l'accès au système.

À noter : l'`<intent-filter>` `android.service.voice.VoiceInteractionSessionService` **n'est pas
nécessaire** sur le service de session — il est atteint via le XML de config, pas par action.
(Mon hypothèse initiale d'un intent-filter manquant était donc fausse ; le vrai défaut est
`exported="false"`.)

## 3. Défauts secondaires

| # | Fichier | Problème | Impact |
|---|---|---|---|
| 1 | `DeviceHarnessBridge.kt:414-424` | Ouvre `ACTION_VOICE_INPUT_SETTINGS` (ou `MANAGE_DEFAULT_APPS_SETTINGS`) au lieu de demander le rôle | L'utilisateur peut ne jamais voir Noklyr dans la liste ; pas de `RoleManager.createRequestRoleIntent(ROLE_ASSISTANT)` |
| 2 | `NoklyrVoiceInteractionService.kt:25-31` | `context.startActivity(...)` au lieu de `startVoiceActivity(...)` | Perte du contexte d'assistance (pas d'`onProvideAssistData`, pas de retour arrière vers l'app précédente) |
| 3 | `NoklyrVoiceInteractionService.kt:22-37` | `finish()` immédiat après lancement, aucune UI de session | Acceptable, mais aucun feedback si le lancement échoue (catch vide) |
| 4 | `DeviceHarnessBridge.kt:385-394` | `isDefaultAssistant` = simple `contains(packageName)` sur `Settings.Secure` | Peut afficher « Actif » à tort, ou « Configurer » à vie si le rôle est pris mais la config invalide |
| 5 | `vault_view.dart:603-608` | `catch (_) {}` autour de l'ouverture des réglages | Échec totalement silencieux pour l'utilisateur |
| 6 | `NoklyrVoiceInteractionService` | Aucun `onReady()` / `onShutdown()` | Signal de disponibilité non transmis au système |

## 4. Chaîne Kotlin/Dart — saine, à ne pas suspecter

Vérifiée de bout en bout :
- `MainActivity.kt:131-135` → `handleAssistOrWakeIntent(intent)` à `onCreate` et `onNewIntent`.
- `MainActivity.kt:563-564` → canal `com.noklyr.app/wake_word` assigné dans `configureFlutterEngine`
  (appelé pendant `super.onCreate`, donc disponible même à froid).
- `MainActivity.kt:604-608` → `consumePendingLaunch` renvoie et vide `pendingAssistLaunch`.
- `main.dart:124` → `WakeWordService()..attachChannelHandler()` dès le démarrage.
- `wake_word_service.dart:254-279` → handler + `checkPendingLaunch`.
- `noklyr_shell.dart:76-79, 102-108` → récupération post-frame + bascule sur l'onglet Agent (index 3).
- `agent_view.dart:152-171` → `takePendingTrigger()`, injection de la commande ou
  `_toggleVoiceInput(autoSend: true)`.
- `MainActivity.kt:924-931, 1504-1511` → demande de `RECORD_AUDIO` puis relance de l'écoute après octroi.

Conclusion : dès que les deux blocages manifest/XML sont corrigés, le flux doit fonctionner sans
toucher au Dart.

## 5. Widget : pas nécessaire

Aucun `AppWidgetProvider` dans le dépôt (grep confirmé). Le rôle d'assistant Android repose sur
`VoiceInteractionService` + `VoiceInteractionSession`, **pas** sur un widget d'écran d'accueil.
L'hypothèse « aucun widget n'existe donc ça ne marche pas » est écartée ; le symptôme s'explique
entièrement par les points 1 et 2.

## 6. Plan de correctif (ordre d'exécution)

1. **`noklyr_voice_interaction.xml`** — ajouter
   `android:recognitionService="com.noklyr.noklyr.NoklyrRecognitionService"`.
2. **Nouveau `NoklyrRecognitionService.kt`** — stub `RecognitionService` :
   `onStartListening` → `listener.error(SpeechRecognizer.ERROR_CLIENT)`, `onCancel`/`onStopListening`
   vides.
3. **`AndroidManifest.xml`** — déclarer ce service :
   `exported="true"`, `permission="android.permission.BIND_VOICE_INTERACTION"`,
   `<intent-filter><action android:name="android.speech.RecognitionService"/></intent-filter>`,
   `<meta-data android:name="android.speech" android:resource="@xml/recognition_service"/>`
   (+ créer `res/xml/recognition_service.xml`), et passer le service de session à `exported="true"`.
4. **`DeviceHarnessBridge.kt`** — remplacer l'ouverture des réglages par
   `RoleManager.createRequestRoleIntent(RoleManager.ROLE_ASSISTANT)` avec repli sur les réglages.
5. **`NoklyrVoiceInteractionService.kt`** — `startVoiceActivity` au lieu de `startActivity`.
6. **`isDefaultAssistant`** — comparer le composant exact (`ComponentName.unflattenFromString`)
   plutôt qu'un `contains(packageName)`.
7. **UI Vault** — remplacer les `catch (_) {}` par un `SnackBar` d'erreur.

## 7. Vérification manuelle

```bash
# Le service est-il reconnu (doit lister com.noklyr.app) ?
adb shell dumpsys voiceinteraction | head -40
adb shell settings get secure assistant
adb shell settings get secure voice_interaction_service

# Déclencher le parcours sans le geste système
adb shell am start -a com.noklyr.app.ACTION_ASSIST
adb shell am start -a android.intent.action.ASSIST -p com.noklyr.app

# Logs de binding / parse
adb logcat -s VoiceInteractionManagerService:V VoiceInteractionServiceInfo:V
```

Critère de succès : `dumpsys voiceinteraction` montre le service Noklyr comme actif (pas
`mValid=false`), et `am start -a com.noklyr.app.ACTION_ASSIST` ouvre l'onglet Agent avec le micro.
