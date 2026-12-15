package com.sylph.cookdex

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.FlutterShellArgs
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

internal fun cameraPermissionAnswer(result: Int?, showRationale: Boolean): String = when {
    result == null -> "cancelled"
    result == PackageManager.PERMISSION_GRANTED -> "granted"
    showRationale -> "denied"
    else -> "blocked"
}

class MainActivity : FlutterFragmentActivity() {
    private var platformChannel: MethodChannel? = null
    private var timerHost: TimerHost? = null
    private var frameHints: FramePerformanceHints? = null
    private val startupSplash = StartupSplash(this)
    private val firstFrame = object : FlutterUiDisplayListener {
        override fun onFlutterUiDisplayed() = startupSplash.firstFrame()
        override fun onFlutterUiNoLongerDisplayed() = Unit
    }

    // Keep Flutter's SurfaceView renderer. The fragment builder exposes the
    // first-draw gate that FlutterActivity hard-codes on for SurfaceView. A
    // native cover must be drawable/removable even if Dart never starts.
    override fun createFlutterFragment(): FlutterFragment = FlutterFragment.withNewEngine()
        .dartEntrypoint(dartEntrypointFunctionName)
        .apply {
            this@MainActivity.dartEntrypointLibraryUri?.let { dartLibraryUri(it) }
            this@MainActivity.dartEntrypointArgs?.let { dartEntrypointArgs(it) }
        }
        .initialRoute(initialRoute)
        .appBundlePath(appBundlePath)
        .flutterShellArgs(FlutterShellArgs.fromIntent(intent))
        .handleDeeplinking(shouldHandleDeeplinking())
        .renderMode(RenderMode.surface)
        .transparencyMode(TransparencyMode.opaque)
        .shouldAttachEngineToActivity(true)
        .shouldAutomaticallyHandleOnBackPressed(true)
        .shouldDelayFirstAndroidViewDraw(false)
        .build()

    override fun onCreate(savedInstanceState: Bundle?) {
        startupSplash.start()
        super.onCreate(savedInstanceState)
        startupSplash.attach()
    }

    private var importHost: ImportHost? = null
    private var nutritionHost: ImportHost? = null
    private var sousChefHost: SousChefHost? = null
    private var incomingShareHost: IncomingShareHost? = null
    private var exportHost: ExportHost? = null
    private var pickerResult: MethodChannel.Result? = null
    private val fileWorker = Executors.newSingleThreadExecutor()
    private val zipRequest = 4505
    private var networkPermission: MethodChannel.Result? = null
    private var cameraPermission: MethodChannel.Result? = null
    private var cameraSettings: MethodChannel.Result? = null
    private val cameraPermissionRequest = 4510
    private val cameraSettingsRequest = 4511

    private fun hasCameraPermission() =
        checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        frameHints = FramePerformanceHints(this, flutterEngine)
        timerHost = TimerHost(this, MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.sylph.cookdex.dev/timers"))
        if (packageName == "com.sylph.cookdex.dev.profile") {
            // The implementation exists only in the isolated profile source set.
            Class.forName("com.sylph.cookdex.ProfileTouchInput")
                .getMethod("install", Activity::class.java, FlutterEngine::class.java)
                .invoke(null, this, flutterEngine)
        }
        flutterEngine.renderer.addIsDisplayingFlutterUiListener(firstFrame)
        importHost = ImportHost(this)
        // Independent worker and cancellation generation; credentials stay in
        // the existing shared secure store and never cross the channel on read.
        nutritionHost = ImportHost(this)
        sousChefHost = SousChefHost(this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.sylph.cookdex.dev/sous-chef"),
            importHost!!::sousChefKey)
        exportHost = ExportHost(this)
        incomingShareHost = IncomingShareHost(this, importHost!!,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.sylph.cookdex.dev/incoming"))
        if (incomingShareHost!!.accept(intent, true)) setIntent(Intent(Intent.ACTION_MAIN))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.sylph.cookdex.dev/export")
            .setMethodCallHandler { call, result -> exportHost!!.handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.sylph.cookdex.dev/import")
            .setMethodCallHandler { call, result -> importHost!!.handle(call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.sylph.cookdex.dev/nutrition")
            .setMethodCallHandler { call, result -> nutritionHost!!.handle(call, result) }
        platformChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.sylph.cookdex.dev/platform")
        platformChannel!!.setMethodCallHandler { call, result ->
                when (call.method) {
                    "startupReady" -> {
                        startupSplash.ready(call.arguments == true)
                        result.success(null)
                    }
                    "profileAwaitSplashHidden" -> {
                        if (packageName == "com.sylph.cookdex.dev.profile") {
                            startupSplash.whenHidden { result.success(it) }
                        } else result.notImplemented()
                    }
                    "applicationId" -> result.success(packageName)
                    "deviceName" -> result.success(Build.MODEL)
                    "appVersion" -> {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                        result.success("${info.versionName}+$code")
                    }
                    "appInfo" -> {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                        result.success("${applicationInfo.loadLabel(packageManager)}\nVersion: ${info.versionName}\nBuild: $code\nDevice: ${Build.MODEL}\nAndroid: ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})")
                    }
                    "hasLocalNetwork" -> result.success(hasLocalNetwork())
                    "requestCameraPermission" -> {
                        if (hasCameraPermission()) result.success("granted")
                        else if (cameraPermission != null || networkPermission != null) result.success("cancelled")
                        else {
                            cameraPermission = result
                            try { requestPermissions(arrayOf(Manifest.permission.CAMERA), cameraPermissionRequest) }
                            catch (_: Exception) {
                                cameraPermission = null
                                result.error("permission", "Could not request camera access.", null)
                            }
                        }
                    }
                    "openCameraSettings" -> {
                        if (cameraSettings != null) result.error("busy", "App settings are already open.", null)
                        else {
                            cameraSettings = result
                            try {
                                startActivityForResult(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.fromParts("package", packageName, null)), cameraSettingsRequest)
                            } catch (_: Exception) {
                                cameraSettings = null
                                result.error("settings", "Could not open app settings.", null)
                            }
                        }
                    }
                    "requestLocalNetwork" -> {
                        val permission = "android.permission.ACCESS_LOCAL_NETWORK"
                        if (hasLocalNetwork()) result.success(true)
                        else if (networkPermission != null || cameraPermission != null) result.error("busy", "Permission request already open.", null)
                        else { networkPermission = result; requestPermissions(arrayOf(permission), 4509) }
                    }
                    "privateRoot" -> {
                        // OS-owned package directory, with no old-app resolver.
                        PhoneBackupAgent.finishRestore(this)
                        val root = File(filesDir, "flutter-v1")
                        if (!root.exists() && !root.mkdirs()) result.error("storage", "Cannot open private storage.", null)
                        else result.success(root.absolutePath)
                    }
                    "pickRecipeZip" -> {
                        if (pickerResult != null) result.error("busy", "A file picker is already open.", null)
                        else {
                            pickerResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/zip"
                                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/zip", "application/x-zip-compressed", "application/octet-stream"))
                            }
                            try { startActivityForResult(intent, zipRequest) }
                            catch (_: Exception) {
                                pickerResult = null
                                result.error("picker", "Unable to open the file picker.", null)
                            }
                        }
                    }
                    "keepScreenOn" -> {
                        if (call.arguments == true) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        result.success(null)
                    }
                    "backgroundTask" -> { moveTaskToBack(true); result.success(null) }
                    "wallpaperColors" -> result.success(WallpaperColors.read(this, call.arguments == "dark"))
                    "openSource" -> {
                        val uri = Uri.parse(call.arguments as? String ?: "")
                        if (uri.scheme !in listOf("http", "https") || uri.host.isNullOrBlank()) result.error("source", "Invalid source link.", null)
                        else try { startActivity(Intent(Intent.ACTION_VIEW, uri)); result.success(null) }
                        catch (_: Exception) { result.error("source", "No application could open the source link.", null) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        timerHost?.open(intent)
        if (incomingShareHost?.accept(intent, false) == true) setIntent(Intent(Intent.ACTION_MAIN))
    }

    private fun hasLocalNetwork(): Boolean = Build.VERSION.SDK_INT < 37 ||
        checkSelfPermission("android.permission.ACCESS_LOCAL_NETWORK") == android.content.pm.PackageManager.PERMISSION_GRANTED

    @Deprecated("Activity result compatibility with FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == cameraSettingsRequest) {
            val callback = cameraSettings
            cameraSettings = null
            callback?.success(hasCameraPermission())
            return
        }
        if (timerHost?.onActivityResult(requestCode, resultCode, data) == true) return
        if (importHost?.onActivityResult(requestCode, resultCode, data) == true) return
        if (exportHost?.onActivityResult(requestCode, resultCode, data) == true) return
        if (requestCode != zipRequest) return
        val callback = pickerResult ?: return
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pickerResult = null
            callback.success(null)
            return
        }
        fileWorker.execute {
            try {
                // Bound bytes before crossing the channel. Rust validates the whole archive.
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val output = ByteArrayOutputStream()
                    val buffer = ByteArray(64 * 1024)
                    var count: Int
                    while (input.read(buffer).also { count = it } != -1) {
                        if (output.size().toLong() + count > 64L * 1024 * 1024) throw IllegalArgumentException("large")
                        output.write(buffer, 0, count)
                    }
                    output.toByteArray()
                } ?: throw IllegalArgumentException("unreadable")
                runOnUiThread { if (pickerResult === callback) { pickerResult = null; callback.success(bytes) } }
            } catch (_: Exception) {
                runOnUiThread { if (pickerResult === callback) { pickerResult = null; callback.error("zip", "Cannot read ZIP (maximum 64 MiB).", null) } }
            }
        }
    }

    override fun onResume() {
        frameHints?.setResumed(true)
        super.onResume()
        timerHost?.visible(true)
        timerHost?.open(intent)
    }

    override fun onPause() {
        timerHost?.visible(false)
        frameHints?.setResumed(false)
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        super.onPause()
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == TimerHost.REQUEST_NOTIFICATIONS) timerHost?.permissionResult()
        if (requestCode == cameraPermissionRequest) {
            val callback = cameraPermission
            cameraPermission = null
            val answer = grantResults.getOrNull(permissions.indexOf(Manifest.permission.CAMERA))
            callback?.success(cameraPermissionAnswer(answer, shouldShowRequestPermissionRationale(Manifest.permission.CAMERA)))
        }
        if (requestCode == 4509) {
            networkPermission?.success(grantResults.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED)
            networkPermission = null
        }
    }

    override fun onDestroy() {
        timerHost?.close()
        timerHost = null
        frameHints?.close()
        flutterEngine?.renderer?.removeIsDisplayingFlutterUiListener(firstFrame)
        startupSplash.close()
        platformChannel?.setMethodCallHandler(null)
        platformChannel = null
        networkPermission?.success(false); networkPermission = null
        cameraPermission?.success("cancelled"); cameraPermission = null
        cameraSettings?.success(false); cameraSettings = null
        incomingShareHost?.close()
        importHost?.close()
        nutritionHost?.close()
        sousChefHost?.close()
        exportHost?.close()
        pickerResult?.error("cancelled", "File selection was cancelled.", null)
        pickerResult = null
        fileWorker.shutdownNow()
        super.onDestroy()
    }
}
