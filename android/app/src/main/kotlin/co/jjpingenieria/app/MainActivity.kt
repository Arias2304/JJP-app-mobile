package co.jjpingenieria.app

import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingPick: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "general_notifications",
                "Notificaciones",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Avisos sobre tareas, avances y actualizaciones."
            }
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(channel)
        }
    }

    /**
     * Selector de documentos del sistema (Storage Access Framework) para el
     * Excel del cotizador. No requiere permisos de almacenamiento: el usuario
     * elige el archivo y la app solo lee ese documento.
     */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DOCUMENTS_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "pickSpreadsheet") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (pendingPick != null) {
                    result.error("busy", "Ya hay una selección de archivo en curso.", null)
                    return@setMethodCallHandler
                }
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    putExtra(Intent.EXTRA_MIME_TYPES, SPREADSHEET_MIME_TYPES)
                }
                pendingPick = result
                try {
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, PICK_SPREADSHEET_REQUEST)
                } catch (error: ActivityNotFoundException) {
                    pendingPick = null
                    result.error("unavailable", "No hay un selector de archivos disponible.", null)
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_SPREADSHEET_REQUEST) return
        val result = pendingPick ?: return
        pendingPick = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        Thread {
            try {
                val bytes = readLimited(uri)
                val name = displayName(uri)
                runOnUiThread { result.success(mapOf("name" to name, "bytes" to bytes)) }
            } catch (error: Exception) {
                runOnUiThread {
                    result.error("read_failed", error.message ?: "No fue posible leer el archivo.", null)
                }
            }
        }.start()
    }

    private fun readLimited(uri: Uri): ByteArray {
        val stream = contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("No fue posible abrir el archivo.")
        return stream.use { input ->
            val bytes = input.readBytes()
            if (bytes.size > MAX_SPREADSHEET_BYTES) {
                throw IllegalStateException("El archivo supera 15 MB.")
            }
            bytes
        }
    }

    private fun displayName(uri: Uri): String {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (index >= 0) cursor.getString(index)?.let { return it }
                }
            }
        return uri.lastPathSegment ?: "cotizacion.xlsx"
    }

    private companion object {
        const val DOCUMENTS_CHANNEL = "co.jjpingenieria.app/documents"
        const val PICK_SPREADSHEET_REQUEST = 4207
        const val MAX_SPREADSHEET_BYTES = 15 * 1024 * 1024
        val SPREADSHEET_MIME_TYPES = arrayOf(
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            // Algunos gestores de archivos y Drive reportan el .xlsx así.
            "application/octet-stream",
            "application/zip",
        )
    }
}
