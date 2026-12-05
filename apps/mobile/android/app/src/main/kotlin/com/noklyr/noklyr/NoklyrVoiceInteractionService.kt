package com.noklyr.noklyr

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.service.voice.VoiceInteractionService
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSessionService

/**
 * Registers Noklyr as an Android Default Digital Assistant candidate.
 * Invoked when the user triggers the OS Assistant gesture / power long-press.
 */
class NoklyrVoiceInteractionService : VoiceInteractionService()

class NoklyrVoiceInteractionSessionService : VoiceInteractionSessionService() {
    override fun onNewSession(args: Bundle?): VoiceInteractionSession {
        return NoklyrVoiceInteractionSession(this)
    }
}

class NoklyrVoiceInteractionSession(context: Context) : VoiceInteractionSession(context) {
    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        val launch = Intent(context, MainActivity::class.java).apply {
            action = MainActivity.ACTION_NOKLYR_ASSIST
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(MainActivity.EXTRA_AUTO_LISTEN, true)
        }
        try {
            // startVoiceActivity est la voie correcte depuis une session VIA :
            // la session n'est pas une Activity, donc NEW_TASK reste nécessaire.
            startVoiceActivity(launch)
        } catch (_: Exception) {
        }
        finish()
    }
}
