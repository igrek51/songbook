package dev.igrek.songbook

import android.app.Activity
import com.google.android.play.core.review.ReviewManagerFactory

object InAppReviewBridge {
    const val isSupported: Boolean = true

    fun requestReview(activity: Activity, onComplete: (Boolean) -> Unit) {
        try {
            val manager = ReviewManagerFactory.create(activity)
            manager.requestReviewFlow().addOnCompleteListener { request ->
                if (!request.isSuccessful) {
                    onComplete(false)
                    return@addOnCompleteListener
                }
                val reviewInfo = request.result
                manager.launchReviewFlow(activity, reviewInfo).addOnCompleteListener {
                    onComplete(true)
                }
            }
        } catch (_: Exception) {
            onComplete(false)
        }
    }
}
