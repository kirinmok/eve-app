package com.kirin.eve_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.os.IBinder
import androidx.core.app.NotificationCompat

class MicForegroundService : Service() {

    companion object {
        const val CHANNEL_ID = "eve_mic_channel"
        const val NOTIFICATION_ID = 1001
    }

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        startForeground(NOTIFICATION_ID, buildNotification())
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Service 已在 onCreate 進入前景，這裡不需要額外動作
        // Porcupine / record 套件的錄音邏輯維持在 Flutter 層運行
        return START_STICKY  // 被系統殺掉後自動重啟
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        super.onDestroy()
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    private fun createNotificationChannel() {
        val channel = NotificationChannel(
            CHANNEL_ID,
            "小咪麥克風",
            NotificationManager.IMPORTANCE_LOW  // LOW = 不發聲、不震動
        ).apply {
            description = "小咪正在聆聽喚醒詞"
            setShowBadge(false)
        }
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("小咪")
            .setContentText("正在聆聽中…")
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setOngoing(true)       // 使用者無法手動滑掉
            .setSilent(true)
            .build()
    }
}
