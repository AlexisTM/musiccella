package com.aukmind.sonivella

import com.google.android.play.core.splitcompat.SplitCompatApplication
import io.flutter.FlutterInjector

/** FlutterPlayStoreSplitApplication with [PlayDeferredComponentManager]: Play delivers the `mpe` module on demand. */
class SonivellaApplication : SplitCompatApplication() {
    override fun onCreate() {
        super.onCreate()
        FlutterInjector.setInstance(
            FlutterInjector.Builder().setDeferredComponentManager(PlayDeferredComponentManager(this)).build(),
        )
    }
}
