package com.aukmind.musiccella

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import android.util.SparseArray
import android.util.SparseIntArray
import com.google.android.play.core.splitinstall.SplitInstallException
import com.google.android.play.core.splitinstall.SplitInstallHelper
import com.google.android.play.core.splitinstall.SplitInstallManager
import com.google.android.play.core.splitinstall.SplitInstallManagerFactory
import com.google.android.play.core.splitinstall.SplitInstallRequest
import com.google.android.play.core.splitinstall.SplitInstallSessionState
import com.google.android.play.core.splitinstall.SplitInstallStateUpdatedListener
import com.google.android.play.core.splitinstall.model.SplitInstallErrorCode
import com.google.android.play.core.splitinstall.model.SplitInstallSessionStatus
import io.flutter.embedding.engine.FlutterJNI
import io.flutter.embedding.engine.deferredcomponents.DeferredComponentManager
import io.flutter.embedding.engine.loader.ApplicationInfoLoader
import io.flutter.embedding.engine.loader.FlutterApplicationInfo
import io.flutter.embedding.engine.systemchannels.DeferredComponentChannel
import java.io.File

/**
 * The engine's PlayStoreDeferredComponentManager on feature-delivery 2.x: the engine's is built
 * against play:core 1.x, whose Task types feature-delivery replaced with gms Tasks.
 */
class PlayDeferredComponentManager(private var context: Context) : DeferredComponentManager {
    private val splitInstallManager: SplitInstallManager = SplitInstallManagerFactory.create(context)
    private val info: FlutterApplicationInfo = ApplicationInfoLoader.load(context)
    private var flutterJNI: FlutterJNI? = null
    private var channel: DeferredComponentChannel? = null
    private val sessionIdToName = SparseArray<String>()
    private val sessionIdToLoadingUnitId = SparseIntArray()
    private val sessionIdToState = SparseArray<String>()
    private val nameToSessionId = HashMap<String, Int>()
    private val loadingUnitIdToComponentNames = SparseArray<String>()
    private val loadingUnitIdToSharedLibraryNames = SparseArray<String>()

    private val listener = SplitInstallStateUpdatedListener { state -> onStateUpdate(state) }

    init {
        splitInstallManager.registerListener(listener)
        val metaData = context.packageManager
            .getApplicationInfo(context.packageName, PackageManager.GET_META_DATA).metaData
        val mapping = metaData?.getString(MAPPING_KEY, null)
        if (mapping == null) {
            Log.e(TAG, "No loading unit to dynamic feature module name found in $MAPPING_KEY")
        } else if (mapping.isNotEmpty()) {
            for (entry in mapping.split(",")) {
                val parts = entry.split(":")
                val id = parts[0].toInt()
                loadingUnitIdToComponentNames.put(id, parts[1])
                if (parts.size > 2) loadingUnitIdToSharedLibraryNames.put(id, parts[2])
            }
        }
    }

    private fun onStateUpdate(state: SplitInstallSessionState) {
        val sessionId = state.sessionId()
        val name = sessionIdToName.get(sessionId) ?: return
        val unit = sessionIdToLoadingUnitId.get(sessionId)
        fun finish(result: String) {
            sessionIdToName.delete(sessionId)
            sessionIdToLoadingUnitId.delete(sessionId)
            sessionIdToState.put(sessionId, result)
        }
        when (state.status()) {
            SplitInstallSessionStatus.FAILED -> {
                Log.e(TAG, "Module \"$name\" install failed with ${state.errorCode()}")
                flutterJNI?.deferredComponentInstallFailure(unit, "Module install failed with ${state.errorCode()}", true)
                channel?.completeInstallError(name, "Android Deferred Component failed to install.")
                finish("failed")
            }
            SplitInstallSessionStatus.INSTALLED -> {
                loadAssets(unit, name)
                if (unit > 0) loadDartLibrary(unit, name)
                channel?.completeInstallSuccess(name)
                finish("installed")
            }
            SplitInstallSessionStatus.CANCELED -> {
                channel?.completeInstallError(name, "Android Deferred Component installation canceled.")
                finish("cancelled")
            }
            SplitInstallSessionStatus.CANCELING -> sessionIdToState.put(sessionId, "canceling")
            SplitInstallSessionStatus.PENDING -> sessionIdToState.put(sessionId, "pending")
            SplitInstallSessionStatus.REQUIRES_USER_CONFIRMATION ->
                sessionIdToState.put(sessionId, "requiresUserConfirmation")
            SplitInstallSessionStatus.DOWNLOADING -> sessionIdToState.put(sessionId, "downloading")
            SplitInstallSessionStatus.DOWNLOADED -> sessionIdToState.put(sessionId, "downloaded")
            SplitInstallSessionStatus.INSTALLING -> sessionIdToState.put(sessionId, "installing")
            else -> Log.d(TAG, "Unknown status: ${state.status()}")
        }
    }

    override fun setJNI(flutterJNI: FlutterJNI) {
        this.flutterJNI = flutterJNI
    }

    override fun setDeferredComponentChannel(channel: DeferredComponentChannel) {
        this.channel = channel
    }

    private fun resolve(loadingUnitId: Int, componentName: String?): String? =
        componentName ?: loadingUnitIdToComponentNames.get(loadingUnitId)
            ?: null.also { Log.e(TAG, "Deferred component name could not be resolved from loading unit $loadingUnitId") }

    override fun installDeferredComponent(loadingUnitId: Int, componentName: String?) {
        val name = resolve(loadingUnitId, componentName) ?: return
        if (name.isEmpty() && loadingUnitId > 0) {
            loadDartLibrary(loadingUnitId, name)
            return
        }
        val request = SplitInstallRequest.newBuilder().addModule(name).build()
        splitInstallManager.startInstall(request)
            .addOnSuccessListener { sessionId ->
                sessionIdToName.put(sessionId, name)
                sessionIdToLoadingUnitId.put(sessionId, loadingUnitId)
                nameToSessionId[name]?.let { sessionIdToState.remove(it) }
                nameToSessionId[name] = sessionId
                sessionIdToState.put(sessionId, "Requested")
            }
            .addOnFailureListener { e ->
                val code = (e as? SplitInstallException)?.errorCode ?: SplitInstallErrorCode.INTERNAL_ERROR
                val (message, transient) = when (code) {
                    SplitInstallErrorCode.NETWORK_ERROR -> "failed with a network error" to true
                    SplitInstallErrorCode.MODULE_UNAVAILABLE -> "failed as it is unavailable" to false
                    else -> "failed with error $code: ${e.message}" to false
                }
                flutterJNI?.deferredComponentInstallFailure(
                    loadingUnitId,
                    "Install of deferred component module \"$name\" $message",
                    transient,
                )
            }
    }

    override fun getDeferredComponentInstallState(loadingUnitId: Int, componentName: String?): String {
        val name = resolve(loadingUnitId, componentName) ?: return "unknown"
        val sessionId = nameToSessionId[name]
            ?: return if (splitInstallManager.installedModules.contains(name)) "installedPendingLoad" else "unknown"
        return sessionIdToState.get(sessionId) ?: "unknown"
    }

    override fun loadAssets(loadingUnitId: Int, componentName: String) {
        val jni = flutterJNI ?: run {
            Log.e(TAG, "No FlutterJNI to load assets with")
            return
        }
        // A new package context sees the newly installed split's assets.
        context = context.createPackageContext(context.packageName, 0)
        jni.updateJavaAssetManager(context.assets, info.flutterAssetsDir)
    }

    override fun loadDartLibrary(loadingUnitId: Int, componentName: String) {
        val jni = flutterJNI ?: run {
            Log.e(TAG, "No FlutterJNI to load Dart libraries with")
            return
        }
        if (loadingUnitId < 0) return
        val library = loadingUnitIdToSharedLibraryNames.get(loadingUnitId)
            ?: "${info.aotSharedLibraryName}-$loadingUnitId.part.so"
        val abi = Build.SUPPORTED_ABIS[0]
        val pathAbi = abi.replace("-", "_")
        val apkPaths = mutableListOf<String>()
        val soPaths = mutableListOf<String>()
        val queue = ArrayDeque<File>()
        queue.add(context.filesDir)
        context.applicationInfo.splitSourceDirs?.forEach { queue.add(File(it)) }
        while (queue.isNotEmpty()) {
            val file = queue.removeFirst()
            val children = if (file.isDirectory) file.listFiles() else null
            if (children != null) {
                queue.addAll(children)
                continue
            }
            val name = file.name
            if (name.endsWith(".apk") && (name.startsWith(componentName) || name.startsWith("split_config")) &&
                name.contains(pathAbi)
            ) {
                apkPaths.add(file.absolutePath)
            } else if (name == library) {
                soPaths.add(file.absolutePath)
            }
        }
        val searchPaths = listOf(library) + apkPaths.map { "$it!lib/$abi/$library" } + soPaths
        jni.loadDartDeferredLibrary(loadingUnitId, searchPaths.toTypedArray())
        // Loaded by name here, so the C side's dlopen of the same name finds them inside the split.
        for (lib in nativeLibraries[componentName].orEmpty()) {
            try {
                SplitInstallHelper.loadLibrary(context, lib)
            } catch (e: UnsatisfiedLinkError) {
                Log.w(TAG, "$lib not in $componentName: ${e.message}")
            }
        }
    }

    override fun uninstallDeferredComponent(loadingUnitId: Int, componentName: String?): Boolean {
        val name = resolve(loadingUnitId, componentName) ?: return false
        splitInstallManager.deferredUninstall(listOf(name))
        nameToSessionId[name]?.let { sessionIdToState.delete(it) }
        return true
    }

    override fun destroy() {
        splitInstallManager.unregisterListener(listener)
        channel = null
        flutterJNI = null
    }

    companion object {
        private const val TAG = "PlayDeferredComponents"

        // LiteRT ships in the AI module with the model; see app/android/mpe/build.gradle.kts.
        private val nativeLibraries = mapOf(
            "mpe" to listOf("tensorflowlite_jni", "tensorflowlite_gpu_jni"),
            "mpe_npu_qualcomm" to BuildConfig.QNN_LIBS.split(",").filter { it.isNotEmpty() },
        )
        private val MAPPING_KEY = DeferredComponentManager::class.java.name + ".loadingUnitMapping"
    }
}
