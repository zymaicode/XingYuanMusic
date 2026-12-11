package com.md3music.md3music

import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

/**
 * [XY] 应用内更新：APK 校验与安装桥（v0.1.2）。
 *
 * 职责边界：**只负责「校验这个 APK 是不是可信的升级包」和「拉起系统安装器」**。
 * 下载、镜像择优、SHA-256 校验都在 Dart 侧（lib/modules/update/）。
 *
 * ## inspect 为什么必要（移植自 dsh-Go 的 ApkInstaller.inspect）
 *
 * 镜像链路多了一层第三方转发。即使多镜像都过了 SHA-256，仍有「Release 资产本身
 * 配错」的可能（比如把别的包名/更旧版本发上去）。装错包的后果是用户装完打不开，
 * 或者更糟：被一个签名不同的同名包覆盖失败后反复弹窗。
 *
 * 所以安装前用 `getPackageArchiveInfo` 读 APK 自身声明的包名/版本/签名，
 * 与我们已安装的这包对比：包名必须相同、签名必须匹配、版本必须更高。
 *
 * 可逆性：删本文件 + 移除 MainActivity 里的一行注册 = 回到「只能跳浏览器」。
 */
class XyUpdatePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL = "com.md3music.md3music/xy_update"
        private const val AUTHORITY_SUFFIX = ".xyupdate.fileprovider"

        private fun versionCodeOf(info: PackageInfo): Long =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
    }

    private var channel: MethodChannel? = null
    private var appContext: Context? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        appContext = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = appContext
        if (ctx == null) {
            result.error("no_context", "插件未绑定上下文", null)
            return
        }
        when (call.method) {
            "canRequestInstall" -> result.success(canRequestInstall(ctx))
            "openInstallSettings" -> {
                try {
                    openInstallSettings(ctx)
                    result.success(true)
                } catch (t: Throwable) {
                    result.error("settings_failed", t.message, null)
                }
            }
            // [XY] v0.1.2：安装前自检（包名/版本/签名）
            "probeApk" -> {
                val path = call.argument<String>("path")
                if (path.isNullOrBlank()) {
                    result.error("bad_args", "path 为空", null)
                    return
                }
                try {
                    result.success(probeApk(ctx, path))
                } catch (t: Throwable) {
                    result.error("probe_failed", t.message, null)
                }
            }
            // [XY] v0.1.15：下载期间的前台服务（保活 + 进度通知）
            "startDownloadForeground" -> {
                val title = call.argument<String>("title") ?: "正在下载更新"
                try {
                    UpdateDownloadService.start(ctx, title)
                    result.success(true)
                } catch (t: Throwable) {
                    result.error("fg_start_failed", t.message, null)
                }
            }
            "updateDownloadProgress" -> {
                val percent = call.argument<Int>("percent") ?: 0
                val text = call.argument<String>("text") ?: ""
                try {
                    // 通过静态单例拿不到实例，这里用 startService 传参最简单可靠
                    val intent = Intent(ctx, UpdateDownloadService::class.java).apply {
                        putExtra("title", "正在下载更新")
                        putExtra("percent", percent)
                        putExtra("text", text)
                    }
                    ctx.startService(intent)
                    result.success(true)
                } catch (t: Throwable) {
                    result.error("fg_update_failed", t.message, null)
                }
            }
            "stopDownloadForeground" -> {
                try {
                    UpdateDownloadService.stop(ctx)
                    result.success(true)
                } catch (t: Throwable) {
                    result.error("fg_stop_failed", t.message, null)
                }
            }
            "install" -> {
                val path = call.argument<String>("path")
                if (path.isNullOrBlank()) {
                    result.error("bad_args", "path 为空", null)
                    return
                }
                try {
                    result.success(install(ctx, path))
                } catch (t: Throwable) {
                    result.error("install_failed", t.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }

    /**
     * 读 APK 自身声明的包信息，并与已安装的这包对比。
     *
     * 返回 `valid=false` 表示读不出来（截断/非 APK）；`signatureMatches=null` 表示
     * 某侧读不到签名（老系统/异常包），此时上层按「无法判定」处理而不是直接放行安装。
     */
    private fun probeApk(ctx: Context, path: String): Map<String, Any?> {
        val file = File(path)
        if (!file.exists() || file.length() <= 0L) {
            return mapOf("valid" to false, "reason" to "安装包不存在或为空")
        }
        val pm = ctx.packageManager
        val archive = archiveInfo(pm, file)
            ?: return mapOf("valid" to false, "reason" to "无法解析安装包")
        val installed = installedInfo(pm, ctx.packageName)
        return mapOf(
            "valid" to true,
            "packageName" to archive.packageName,
            "versionName" to archive.versionName,
            "versionCode" to versionCodeOf(archive),
            "samePackage" to (archive.packageName == ctx.packageName),
            "signatureMatches" to
                (if (installed == null) null else signaturesAgree(archive, installed)),
        )
    }

    private fun archiveInfo(pm: PackageManager, apk: File): PackageInfo? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = pm.getPackageArchiveInfo(
                apk.absolutePath,
                PackageManager.GET_SIGNING_CERTIFICATES,
            )
            // Android 9 上 archives 的 signingInfo 可能为空，需要回退旧接口
            if (info?.signingInfo != null) return info
        }
        @Suppress("DEPRECATION")
        return pm.getPackageArchiveInfo(apk.absolutePath, PackageManager.GET_SIGNATURES)
    }

    private fun installedInfo(pm: PackageManager, pkg: String): PackageInfo? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pm.getPackageInfo(pkg, PackageManager.GET_SIGNING_CERTIFICATES)
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(pkg, PackageManager.GET_SIGNATURES)
            }
        } catch (t: Throwable) {
            null
        }
    }

    /**
     * 当前签名者集合（SHA-256 hex）。
     *
     * 本项目是自签名分发、不做密钥轮换，所以只比「当前签名者」即可：
     * 换签名必然导致覆盖安装失败，那本来就该拦。
     */
    private fun currentSigners(info: PackageInfo): Set<String>? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signing = info.signingInfo ?: return null
            val signers = signing.apkContentsSigners ?: return null
            if (signers.isEmpty()) return null
            return signers.map(::fingerprint).toSet()
        }
        @Suppress("DEPRECATION")
        val legacy = info.signatures ?: return null
        if (legacy.isEmpty()) return null
        return legacy.map(::fingerprint).toSet()
    }

    /** 系统是否会把 [archive] 当作 [installed] 的升级：签名者集合必须完全相同。 */
    private fun signaturesAgree(archive: PackageInfo, installed: PackageInfo): Boolean? {
        val a = currentSigners(archive) ?: return null
        val b = currentSigners(installed) ?: return null
        return a == b
    }

    private fun fingerprint(signature: android.content.pm.Signature): String =
        MessageDigest.getInstance("SHA-256")
            .digest(signature.toByteArray())
            .joinToString("") { "%02x".format(it) }

    /** Android 8.0+ 需要用户为「本应用」打开「安装未知应用」；更低版本默认允许。 */
    private fun canRequestInstall(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        return try {
            ctx.packageManager.canRequestPackageInstalls()
        } catch (t: Throwable) {
            true
        }
    }

    private fun openInstallSettings(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val intent = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:" + ctx.packageName),
        ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
        ctx.startActivity(intent)
    }

    /** 触发系统安装器。返回 false 表示「权限未授予」，此时已跳到设置页。 */
    private fun install(ctx: Context, path: String): Boolean {
        val file = File(path)
        if (!file.exists() || file.length() <= 0L) {
            throw IllegalArgumentException("安装包不存在或为空: " + path)
        }
        if (!canRequestInstall(ctx)) {
            openInstallSettings(ctx)
            return false
        }
        val authority = ctx.packageName + AUTHORITY_SUFFIX
        val uri: Uri = FileProvider.getUriForFile(ctx, authority, file)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        ctx.startActivity(intent)
        return true
    }
}
