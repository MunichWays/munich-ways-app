package com.munichways.munich_ways

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Receives geo: links from other apps (#337) and hands them to the one
 * MainActivity.
 *
 * Apps such as Contacts may open the target inside their own task. With
 * MainActivity as the target, a second app instance would then start beside a
 * running navigation instead of asking there before replacing the destination.
 */
class GeoLinkActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val link = intent?.data
        if (savedInstanceState == null && intent?.action == Intent.ACTION_VIEW && link?.scheme == "geo") {
            // A new intent: extras and flags of the calling app are not passed on.
            startActivity(
                Intent(Intent.ACTION_VIEW, link, this, MainActivity::class.java).addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                )
            )
        }
        finish()
    }
}
