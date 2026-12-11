package com.md3music.md3music

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

/**
 * [XY] v0.1.15：更新下载的前台服务（`dataSync`）。
 *
 * ## 它解决什么
 *
 * 用户点了「立即更新」之后切到微信、锁屏、或者把手机放一边 —— 系统会把进程判为后台。
 * 后台进程会被 Doze / 后台网络限制挂起，表现就是「切出去就暂停了、回来才动」。
 *
 * 前台服务是最轻量的解法：
 * - 系统不会回收带前台服务的进程；
 * - 通知栏能看到下载进度（用户知道它还在跑）；
 * - `stopWithTask=false`：用户划掉最近任务也不会中止下载。
 *
 * ## 职责边界
 *
 * **本服务不碰网络，也不做下载。** 下载仍在 Flutter 侧（`ApkDownloadService`）跑，
 * 这里只负责「把进程钉住 + 显示进度」。这样出问题时下载逻辑不用跨语言调试。
 *
 * ## 可逆性
 *
 * 删本文件 + manifest 里的 `<service>` 声明 + Dart 侧三个调用 = 回到「切后台就暂停」。
 */
class UpdateDownloadService : Service() {

    companion object {
        private const val CHANNEL_ID = "xy_update_download"
        private const val CHANNEL_NAME = "更新下载"
        private const val NOTIFICATION_ID = 0x5F17

        fun start(context: Context, title: String) {
            val intent = Intent(context, UpdateDownloadService::class.java)
            intent.putExtra("title", title)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, UpdateDownloadService::class.java))
        }
    }

    private var progressPercent = 0
    private var subtitle = "准备中…"

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra("title") ?: "正在下载更新"
        // 同一次下载里「启动」与「更新进度」都走 startService，靠 intent 里有没有
        // percent 区分：没有 = 首次启动；有 = 更新进度。
        val hasProgress = intent?.hasExtra("percent") == true
        if (hasProgress) {
            progressPercent = (intent?.getIntExtra("percent", 0) ?: 0).coerceIn(0, 100)
            subtitle = intent?.getStringExtra("text") ?: subtitle
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (!isForeground) {
                // 万一服务被系统回收后又被 startService 拉起，先补一次 startForeground
                createChannel()
                startForeground(NOTIFICATION_ID, buildNotification(title))
                isForeground = true
            } else {
                manager.notify(NOTIFICATION_ID, buildNotification(title))
            }
        } else {
            createChannel()
            startForeground(NOTIFICATION_ID, buildNotification(title))
            isForeground = true
        }
        // START_NOT_STICKY：被系统杀掉后不要自动重启（重试由 Dart 侧决定）
        return START_NOT_STICKY
    }

    private var isForeground = false

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "应用内更新包下载进度"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(title: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val pending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pending)
        if (progressPercent > 0) {
            builder.setProgress(100, progressPercent, false)
        } else {
            builder.setProgress(0, 0, true)
        }
        return builder.build()
    }
}
