package com.lightwick.handbook

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.webkit.WebView
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileOutputStream
import java.util.UUID
import java.util.concurrent.Executors

/**
 * 壳的入口，除了装 Flutter 还管两件「手机分享」的事：
 *
 * - 分享出去：Dart 那边叫一声，这里唤起系统分享面板（ACTION_SEND，纯文本）。
 * - 分享进来：系统分享菜单里选「存进小花手帐」，文本 / 图片 / 视频 / PDF 都能进。
 *   文本原样交给 Flutter 弹输入层；图片先缩到 2048 长边、按 EXIF 摆正、压成
 *   JPEG 存进缓存；视频、PDF、文档这类**原样抄字节**进缓存（不转码、不压缩），
 *   再把文件路径交过去，Flutter 那边统一传进收藏夹。
 *
 * 冷启动和「App 已经开着」两条路都要通：onCreate 里收一次，onNewIntent 里收一次，
 * Flutter 侧另外用 getInitialShare 主动拿一次，三处共用一个 id 去重。
 */
class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.lightwick.handbook/share"
        private const val PATHS_CHANNEL = "com.lightwick.handbook/paths"
        private const val MAX_IMAGE_BYTES = 60 * 1024 * 1024
        private const val MAX_SIDE = 2048
    }

    private var channel: MethodChannel? = null
    private var pending: Map<String, Any?>? = null
    private val worker = Executors.newSingleThreadExecutor()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // 调试包才开 WebView 远程调试：release 包不暴露。（真机排查页面问题、
        // 或者没有鼠标键盘可用时，靠它从电脑那边直接点页面。）
        if ((applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
            WebView.setWebContentsDebuggingEnabled(true)
        }
        handleShareIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialShare" -> {
                    // 冷启动时 intent 比 Flutter 引擎先到：这里把攒下的那份交出去。
                    val payload = pending
                    pending = null
                    result.success(payload)
                }
                "share" -> {
                    val title = call.argument<String>("title") ?: ""
                    val text = call.argument<String>("text") ?: ""
                    val url = call.argument<String>("url") ?: ""
                    result.success(shareOut(title, text, url))
                }
                else -> result.notImplemented()
            }
        }
        // 给 Dart 侧一个能写文件的地方（聊天的状态存在这里）。
        // 本来该用 path_provider，但它的安卓实现现在迁到了 JNI，会引出一串新依赖；
        // 这里只需要一个目录名，不如直接问一句，省一次网络下载和一堆 Gradle 麻烦。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PATHS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "filesDir" -> result.success(filesDir.absolutePath)
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent)
    }

    // ---------------- 分享出去 ----------------

    private fun shareOut(title: String, text: String, url: String): Boolean {
        val t = title.trim()
        var content = text.trim()
        if (url.isNotBlank() && !content.contains(url)) {
            content = if (content.isEmpty()) url else "$content\n$url"
        }
        if (content.isEmpty()) return false
        val body = StringBuilder()
        if (t.isNotEmpty()) body.append(t).append("\n\n")
        body.append(content)
        return try {
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, body.toString())
                if (t.isNotEmpty()) putExtra(Intent.EXTRA_SUBJECT, t)
            }
            startActivity(Intent.createChooser(send, "分享到"))
            true
        } catch (_: Exception) {
            false
        }
    }

    // ---------------- 分享进来 ----------------

    private fun handleShareIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action ?: return
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return
        val type = (intent.type ?: "").lowercase()
        val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: ""
        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
            ?: intent.getStringExtra(Intent.EXTRA_TITLE)
            ?: ""
        val id = UUID.randomUUID().toString()

        val uris = collectStreams(intent)
        if (uris.isNotEmpty()) {
            // 图片要解码、缩放、压缩；视频 / PDF 直接抄字节。都别卡主线程。
            worker.execute {
                val prepared = prepareFiles(uris, id, type)
                runOnUiThread {
                    if (prepared.paths.isEmpty()) {
                        // 一个都没读出来时退回文本路径，至少别把分享吞掉。
                        if (text.isNotBlank()) deliverText(id, text, subject)
                    } else {
                        deliver(
                            mapOf(
                                "id" to id,
                                "type" to if (prepared.images == prepared.paths.size) {
                                    "images"
                                } else {
                                    "files"
                                },
                                "text" to text,
                                "subject" to subject,
                                "files" to prepared.paths,
                                "failed" to (uris.size - prepared.paths.size),
                            )
                        )
                    }
                }
            }
            return
        }

        if (text.isNotBlank()) {
            deliverText(id, text, subject)
        }
    }

    private fun deliverText(id: String, text: String, subject: String) {
        deliver(
            mapOf(
                "id" to id,
                "type" to "text",
                "text" to text,
                "subject" to subject,
                "files" to emptyList<String>(),
                "failed" to 0,
            )
        )
    }

    private fun deliver(payload: Map<String, Any?>) {
        pending = payload
        val ch = channel ?: return
        ch.invokeMethod("incomingShare", payload, object : MethodChannel.Result {
            override fun success(result: Any?) {
                // Dart 已经收到，清掉暂存，免得下次 getInitialShare 又拿到同一份。
                if (pending === payload) pending = null
            }

            override fun error(code: String, message: String?, details: Any?) {}

            override fun notImplemented() {}
        })
    }

    @Suppress("DEPRECATION")
    private fun collectStreams(intent: Intent): List<Uri> {
        val out = mutableListOf<Uri>()
        if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)?.let { out.addAll(it) }
        } else {
            intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)?.let { out.add(it) }
        }
        return out.filterNotNull()
    }

    private class Prepared(val paths: List<String>, val images: Int)

    /**
     * 一次分享里的文件全抄进缓存：图片压成 JPEG，其它原样抄。
     * 每一个坏掉只跳过它，不影响别的；名字沿用系统给的显示名（收藏夹里好认）。
     */
    private fun prepareFiles(uris: List<Uri>, id: String, fallbackType: String): Prepared {
        val folder = File(cacheDir, "share-in/$id")
        if (!folder.exists() && !folder.mkdirs()) return Prepared(emptyList(), 0)
        val paths = mutableListOf<String>()
        var images = 0
        uris.forEachIndexed { index, uri ->
            val mime = (try {
                contentResolver.getType(uri)
            } catch (_: Exception) {
                null
            })?.lowercase() ?: fallbackType
            val display = displayName(uri)
            val base = safeBase(display, "分享-${index + 1}")
            val dir = File(folder, index.toString()).apply { mkdirs() }
            try {
                if (mime.startsWith("image/")) {
                    val target = File(dir, "$base.jpg")
                    if (saveImage(uri, target)) {
                        paths.add(target.absolutePath)
                        images++
                    }
                } else {
                    val target = File(dir, "$base${extFor(display, mime)}")
                    if (copyRaw(uri, target)) paths.add(target.absolutePath)
                }
            } catch (_: Exception) {
                // 跳过这个
            }
        }
        return Prepared(paths, images)
    }

    /** 视频 / PDF / 文档：原样抄字节，不转码。 */
    private fun copyRaw(uri: Uri, target: File): Boolean {
        return try {
            val source = contentResolver.openInputStream(uri) ?: return false
            source.use { input ->
                FileOutputStream(target).use { out ->
                    val buf = ByteArray(256 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        out.write(buf, 0, n)
                    }
                }
            }
            true
        } catch (_: Exception) {
            target.delete()
            false
        }
    }

    /** 系统给的显示名（相册是 IMG_…，微信是文件名）。拿不到就退回 URI 尾巴。 */
    private fun displayName(uri: Uri): String {
        try {
            contentResolver.query(
                uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null,
            )?.use { cursor ->
                if (cursor.moveToFirst() && !cursor.isNull(0)) {
                    return cursor.getString(0) ?: ""
                }
            }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment ?: ""
    }

    /** 文件名去掉扩展名、剔掉安卓不允许的字符；空的话用「分享-N」。 */
    private fun safeBase(raw: String, fallback: String): String {
        val name = raw.substringAfterLast('/').substringBeforeLast('.').trim()
        val cleaned = name
            .replace(Regex("[\\\\/:*?\"<>|\u0000-\u001f]"), "_")
            .trim()
            .trimStart('.')
        val out = if (cleaned.isEmpty()) fallback else cleaned
        return if (out.length > 60) out.substring(0, 60) else out
    }

    /** 扩展名：先看原文件名，再看 MIME；都没有就不带扩展名。 */
    private fun extFor(raw: String, mime: String): String {
        val dot = raw.lastIndexOf('.')
        if (dot in 0 until raw.length - 1) {
            val ext = raw.substring(dot).lowercase()
            if (Regex("^\\.[a-z0-9]{1,5}$").matches(ext)) return ext
        }
        return when {
            mime.contains("pdf") -> ".pdf"
            mime.startsWith("video/") -> if (mime.contains("quicktime")) ".mov" else ".mp4"
            mime.startsWith("audio/") -> if (mime.contains("mpeg")) ".mp3" else ".m4a"
            mime.contains("wordprocessingml") -> ".docx"
            mime.contains("msword") -> ".doc"
            mime.contains("spreadsheetml") -> ".xlsx"
            mime.contains("presentationml") -> ".pptx"
            mime.contains("zip") -> ".zip"
            mime.contains("epub") -> ".epub"
            mime.startsWith("text/") -> ".txt"
            else -> ""
        }
    }

    private fun saveImage(uri: Uri, target: File): Boolean {
        val raw = contentResolver.openInputStream(uri)?.use { input ->
            // 防呆：别把一段超大视频当图片读进内存。
            val buffer = ByteArray(64 * 1024)
            val out = java.io.ByteArrayOutputStream()
            var total = 0
            while (true) {
                val n = input.read(buffer)
                if (n <= 0) break
                total += n
                if (total > MAX_IMAGE_BYTES) return false
                out.write(buffer, 0, n)
            }
            out.toByteArray()
        } ?: return false
        if (raw.isEmpty()) return false

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(raw, 0, raw.size, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return false

        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= MAX_SIDE) {
            sample *= 2
        }
        val decoded = BitmapFactory.decodeByteArray(
            raw, 0, raw.size, BitmapFactory.Options().apply { inSampleSize = sample }
        ) ?: return false
        val scaled = if (maxOf(decoded.width, decoded.height) > MAX_SIDE) {
            val ratio = MAX_SIDE.toFloat() / maxOf(decoded.width, decoded.height)
            Bitmap.createScaledBitmap(
                decoded,
                (decoded.width * ratio).toInt().coerceAtLeast(1),
                (decoded.height * ratio).toInt().coerceAtLeast(1),
                true,
            )
        } else {
            decoded
        }
        val upright = rotateByExif(raw, scaled)
        return try {
            FileOutputStream(target).use { out ->
                upright.compress(Bitmap.CompressFormat.JPEG, 86, out)
            }
            upright.recycle()
            if (upright !== scaled) scaled.recycle()
            decoded.recycle()
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun rotateByExif(raw: ByteArray, bitmap: Bitmap): Bitmap {
        val orientation = try {
            ExifInterface(ByteArrayInputStream(raw)).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL,
            )
        } catch (_: Exception) {
            ExifInterface.ORIENTATION_NORMAL
        }
        val degrees = when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
            else -> 0f
        }
        if (degrees == 0f) return bitmap
        val matrix = Matrix().apply { postRotate(degrees) }
        return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }
}
