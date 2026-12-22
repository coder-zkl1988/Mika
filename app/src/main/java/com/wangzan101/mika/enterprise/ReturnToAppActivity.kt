package com.wangzan101.mika.enterprise

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import com.wangzan101.mika.IYoungApp
import com.wangzan101.mika.ui.MainActivity

/** A browser gesture may foreground the existing task. Never forward external data, credentials or extras. */
class ReturnToAppActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val link = intent?.takeIf { it.action == Intent.ACTION_VIEW }?.dataString
        if (link == "$packageName://sign-in/return" ||
            (link != null && (application as IYoungApp).harness.receiveBrowserReturn(link))) {
            startActivity(Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT))
        }
        finish()
    }
}
