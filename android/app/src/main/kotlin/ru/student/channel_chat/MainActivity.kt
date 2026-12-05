package ru.student.channel_chat

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelId = "new_messages"
    private val manager get() = getSystemService(NotificationManager::class.java)
    private lateinit var bridge: MethodChannel
    private var permissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        bridge = MethodChannel(engine.dartExecutor.binaryMessenger, "channel_chat/notifications")
        bridge.setMethodCallHandler { call, result ->
            when (call.method) {
                "request" -> {
                    if (Build.VERSION.SDK_INT >= 26) {
                        manager.createNotificationChannel(NotificationChannel(channelId, getString(R.string.messages_channel), NotificationManager.IMPORTANCE_DEFAULT))
                    }
                    if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        if (permissionResult != null) result.success(false)
                        else {
                            permissionResult = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4104)
                        }
                    } else result.success(manager.areNotificationsEnabled())
                }
                "show" -> {
                    val tag = call.argument<String>("account")!!
                    val chat = call.argument<String>("chat")!!
                    val uri = Uri.Builder().scheme("channelchat").authority("notification").appendPath(tag).appendPath(chat).build()
                    val open = Intent(this, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(uri)
                        .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    val tap = PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                    @Suppress("DEPRECATION")
                    val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channelId) else Notification.Builder(this)
                    val note = builder.setSmallIcon(android.R.drawable.ic_dialog_email).setContentTitle(chat)
                        .setContentText(getString(R.string.new_message_count, call.argument<Int>("count")))
                        .setContentIntent(tap).setAutoCancel(true).build()
                    if (manager.areNotificationsEnabled()) manager.notify(uri.toString(), 1, note)
                    result.success(null)
                }
                "clear" -> {
                    val account=call.argument<String>("account")
                    for (n in manager.activeNotifications) {
                        if (n.tag != null && Uri.parse(n.tag).pathSegments.firstOrNull() == account) manager.cancel(n.tag,n.id)
                    }
                    result.success(null)
                }
                "takeTap" -> {
                    val uri=intent.data
                    val parts=uri?.pathSegments
                    if (uri?.scheme=="channelchat" && uri.authority=="notification" && parts?.size==2) {
                        intent.data=null
                        result.success(parts)
                    } else result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (::bridge.isInitialized) bridge.invokeMethod("tap", null)
    }

    override fun onRequestPermissionsResult(code:Int,permissions:Array<String>,results:IntArray) {
        super.onRequestPermissionsResult(code,permissions,results)
        if(code==4104){
            permissionResult?.success(results.firstOrNull()==PackageManager.PERMISSION_GRANTED && manager.areNotificationsEnabled())
            permissionResult=null
        }
    }
}
