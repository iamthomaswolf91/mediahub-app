package org.thomaswolf.bookshelf

import android.app.DownloadManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity: a háttér-lejátszás (lezárt képernyő, értesítés) ugyanahhoz a Flutter motorhoz kapcsolódik.
class MainActivity : AudioServiceActivity() {
    private val manager get() = getSystemService(DOWNLOAD_SERVICE) as DownloadManager

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Nagy fájlok mentése a rendszer letöltéskezelőjével: az app bezárása után is fut, és megszakadás után folytatódik.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bookshelf/files").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> result.success(start(call))
                    "status" -> result.success(status(call.argument<List<Number>>("ids")!!.map { it.toLong() }.toLongArray()))
                    "remove" -> { manager.remove(call.argument<Number>("id")!!.toLong()); result.success(null) }
                    "open" -> { send(call, Intent.ACTION_VIEW); result.success(null) }
                    "share" -> { send(call, Intent.ACTION_SEND); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: ActivityNotFoundException) {
                result.error("no_app", "Nincs telepített alkalmazás ehhez a fájltípushoz.", null)
            } catch (e: Exception) {
                result.error("failed", e.message ?: "A művelet nem sikerült.", null)
            }
        }
    }

    private fun start(call: MethodCall): Long {
        val name = call.argument<String>("name")!!
        val request = DownloadManager.Request(Uri.parse(call.argument<String>("url")!!))
            .setTitle(name)
            .setMimeType(call.argument<String>("mime"))
            .setAllowedOverMetered(call.argument<Boolean>("mobile") == true)
            .setAllowedOverRoaming(false)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
        call.argument<Map<String, String>>("headers")?.forEach { (k, v) -> request.addRequestHeader(k, v) }
        // Android 10-től a közös Letöltések mappa külön engedély nélkül írható; régebbin az app saját mappája.
        if (Build.VERSION.SDK_INT >= 29) request.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, "MediaHub/$name")
        else request.setDestinationInExternalFilesDir(this, Environment.DIRECTORY_DOWNLOADS, name)
        return manager.enqueue(request)
    }

    private fun status(ids: LongArray): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        if (ids.isEmpty()) return out
        manager.query(DownloadManager.Query().setFilterById(*ids))?.use { c ->
            fun col(n: String) = c.getColumnIndexOrThrow(n)
            while (c.moveToNext()) out.add(mapOf(
                "id" to c.getLong(col(DownloadManager.COLUMN_ID)),
                "status" to c.getInt(col(DownloadManager.COLUMN_STATUS)),
                "reason" to c.getInt(col(DownloadManager.COLUMN_REASON)),
                "done" to c.getLong(col(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)),
                "total" to c.getLong(col(DownloadManager.COLUMN_TOTAL_SIZE_BYTES)),
            ))
        }
        return out
    }

    private fun send(call: MethodCall, action: String) {
        val uri = manager.getUriForDownloadedFile(call.argument<Number>("id")!!.toLong()) ?: throw IllegalStateException("A fájl már nincs a telefonon.")
        val mime = call.argument<String>("mime") ?: "*/*"
        val intent = Intent(action).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (action == Intent.ACTION_SEND) {
            intent.setType(mime).putExtra(Intent.EXTRA_STREAM, uri)
            intent.clipData = ClipData.newRawUri(null, uri)
            startActivity(Intent.createChooser(intent, null))
        } else {
            startActivity(intent.setDataAndType(uri, mime))
        }
    }
}
