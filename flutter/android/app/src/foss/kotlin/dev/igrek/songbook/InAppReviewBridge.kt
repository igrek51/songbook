package dev.igrek.songbook

import android.app.Activity

object InAppReviewBridge {
    const val isSupported: Boolean = false

    fun requestReview(activity: Activity, onComplete: (Boolean) -> Unit) {
        onComplete(false)
    }
}
