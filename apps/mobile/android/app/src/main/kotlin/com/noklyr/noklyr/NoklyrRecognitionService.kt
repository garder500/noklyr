package com.noklyr.noklyr

import android.content.Intent
import android.speech.RecognitionService
import android.speech.SpeechRecognizer

/**
 * Service de reconnaissance vocale factice, présent uniquement pour satisfaire
 * le contrat VoiceInteractionServiceInfo : la balise
 * `android:recognitionService` de `noklyr_voice_interaction.xml` est obligatoire,
 * sinon le service d'assistant est silencieusement invalide.
 *
 * Noklyr ne s'en sert jamais pour dicter : la dictée passe par
 * MlKitToolsService / DualSpeechRecognizer. Toute tentative d'écoute échoue donc
 * immédiatement avec ERROR_CLIENT plutôt que de rester bloquée.
 */
class NoklyrRecognitionService : RecognitionService() {
    override fun onStartListening(recognizerIntent: Intent?, listener: Callback?) {
        listener?.error(SpeechRecognizer.ERROR_CLIENT)
    }

    override fun onCancel(listener: Callback?) {
        // Rien à annuler : aucune session d'écoute n'est ouverte.
    }

    override fun onStopListening(listener: Callback?) {
        // Rien à arrêter : aucune session d'écoute n'est ouverte.
    }
}
