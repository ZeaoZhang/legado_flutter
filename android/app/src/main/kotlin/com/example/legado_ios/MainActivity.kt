package com.example.legado_ios

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "legado/pdf_renderer"
        ).setMethodCallHandler { call, result ->
            if (call.method != "renderPage") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val filePath = call.argument<String>("filePath")
            val outputPath = call.argument<String>("outputPath")
            val pageIndex = call.argument<Int>("pageIndex")
            val maxWidth = call.argument<Int>("maxWidth") ?: 1600

            if (filePath.isNullOrBlank() || outputPath.isNullOrBlank() || pageIndex == null) {
                result.error("bad_args", "缺少PDF渲染参数", null)
                return@setMethodCallHandler
            }

            try {
                renderPdfPage(filePath, pageIndex, outputPath, maxWidth)
                result.success(outputPath)
            } catch (error: Throwable) {
                result.error("render_failed", error.localizedMessage, null)
            }
        }
    }

    private fun renderPdfPage(
        filePath: String,
        pageIndex: Int,
        outputPath: String,
        maxWidth: Int
    ) {
        val pdfFile = File(filePath)
        ParcelFileDescriptor.open(pdfFile, ParcelFileDescriptor.MODE_READ_ONLY).use { descriptor ->
            PdfRenderer(descriptor).use { renderer ->
                require(pageIndex in 0 until renderer.pageCount) { "PDF页码超出范围" }
                renderer.openPage(pageIndex).use { page ->
                    val targetWidth = maxOf(320, maxWidth)
                    val targetHeight = maxOf(1, (targetWidth.toDouble() * page.height / page.width).toInt())
                    val bitmap = Bitmap.createBitmap(
                        targetWidth,
                        targetHeight,
                        Bitmap.Config.ARGB_8888
                    )
                    bitmap.eraseColor(Color.WHITE)
                    page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)

                    val outputFile = File(outputPath)
                    outputFile.parentFile?.mkdirs()
                    FileOutputStream(outputFile).use { stream ->
                        bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
                    }
                    bitmap.recycle()
                }
            }
        }
    }
}
