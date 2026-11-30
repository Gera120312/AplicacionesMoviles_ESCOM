package mx.ipn.escom.p7.inventario

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        crearCanalAvisos()
    }

    /** Canal "avisos" que usa el backend (android.notification.channel_id). Android 8+. */
    private fun crearCanalAvisos() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val canal = NotificationChannel(
            "avisos",
            "Avisos del administrador",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply { description = "Notificaciones enviadas desde el panel de administración" }
        getSystemService(NotificationManager::class.java).createNotificationChannel(canal)
    }
}
