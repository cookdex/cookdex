package com.sylph.cookdex

import android.app.Activity
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** Stateless, memory-only transport. Each chat/build owns its cancellation. */
class SousChefHost(
    private val activity: Activity,
    private val channel: MethodChannel,
    private val readKey: () -> String,
) {
    private class Operation {
        val cancelled = AtomicBoolean(false)
        @Volatile var connection: HttpURLConnection? = null
        @Volatile var future: Future<*>? = null
        fun cancel() {
            cancelled.set(true)
            connection?.disconnect()
            future?.cancel(true)
        }
    }
    private val operations = ConcurrentHashMap<String, Operation>()
    private val workers = Executors.newFixedThreadPool(3)
    private val deadlines = Executors.newSingleThreadScheduledExecutor()
    @Volatile private var closed = false

    init { channel.setMethodCallHandler(::handle) }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id")
        if (id.isNullOrEmpty() || id.length > 128) {
            result.error("other", "Invalid request.", null); return
        }
        if (call.method == "cancel") {
            operations.remove(id)?.cancel()
            result.success(null); return
        }
        if (call.method != "start") { result.notImplemented(); return }
        val body = call.argument<ByteArray>("body")
        if (closed || body == null || body.isEmpty() || body.size >= 16 * 1024 * 1024) {
            result.error("other", "Could not start request.", null); return
        }
        val operation = Operation()
        if (operations.putIfAbsent(id, operation) != null) {
            result.error("other", "Could not start request.", null); return
        }
        try {
            operation.future = workers.submit { run(id, operation, body) }
            if (operation.cancelled.get()) operation.future?.cancel(true)
            result.success(null)
        } catch (_: Exception) {
            operations.remove(id, operation)
            operation.cancel()
            result.error("other", "Could not start request.", null)
        }
    }

    private fun emit(id: String, operation: Operation, event: Map<String, Any>, terminal: Boolean = false) {
        activity.runOnUiThread {
            if (!closed && !operation.cancelled.get() && operations[id] === operation) {
                channel.invokeMethod("event", event + ("id" to id))
            }
            if (terminal) operations.remove(id, operation)
        }
    }

    private fun run(id: String, operation: Operation, body: ByteArray) {
        var cause = "other"
        try {
            if (closed || operation.cancelled.get()) return
            cause = "key"
            val key = readKey()
            check(key.isNotEmpty())
            cause = "offline"
            val request = URL("https://generativelanguage.googleapis.com/v1beta/interactions")
                .openConnection() as HttpURLConnection
            operation.connection = request
            if (closed || operation.cancelled.get()) { request.disconnect(); return }
            val deadline = deadlines.schedule({ request.disconnect() }, 180, TimeUnit.SECONDS)
            try {
                request.instanceFollowRedirects = false
                request.requestMethod = "POST"
                request.connectTimeout = 30000
                request.readTimeout = 180000
                request.doOutput = true
                request.setRequestProperty("Content-Type", "application/json")
                request.setRequestProperty("Accept", "text/event-stream, application/json")
                request.setRequestProperty("x-goog-api-key", key)
                request.setFixedLengthStreamingMode(body.size)
                request.outputStream.use { it.write(body) }
                val status = request.responseCode
                emit(id, operation, mapOf("type" to "headers", "status" to status))
                var total = 0L
                var pending = ByteArray(0)
                val secret = key.toByteArray(Charsets.UTF_8)
                try {
                    (if (status in 200..299) request.inputStream else request.errorStream)?.use { input ->
                        val buffer = ByteArray(8192)
                        while (!closed && !operation.cancelled.get()) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            if (count == 0) continue
                            total += count
                            if (total > 2 * 1024 * 1024) {
                                cause = "other"; throw IllegalArgumentException()
                            }
                            pending += buffer.copyOf(count)
                            // Retain the overlapping tail and fail closed on an
                            // exact credential echo; never rewrite signatures.
                            if (contains(pending, secret)) {
                                cause = "other"; throw IllegalArgumentException()
                            }
                            val safe = (pending.size - secret.size + 1).coerceAtLeast(0)
                            if (safe > 0) {
                                emit(id, operation, mapOf("type" to "data", "bytes" to pending.copyOf(safe)))
                                pending = pending.copyOfRange(safe, pending.size)
                            }
                        }
                    }
                    if (!closed && !operation.cancelled.get()) {
                        if (pending.isNotEmpty()) emit(id, operation, mapOf("type" to "data", "bytes" to pending))
                        emit(id, operation, mapOf("type" to "end"), terminal = true)
                    }
                } finally { secret.fill(0) }
            } finally {
                deadline.cancel(false)
                request.disconnect()
                operation.connection = null
            }
        } catch (_: Exception) {
            emit(id, operation, mapOf("type" to "error", "cause" to cause), terminal = true)
        } finally {
            if (closed || operation.cancelled.get()) operations.remove(id, operation)
        }
    }

    private fun contains(bytes: ByteArray, secret: ByteArray): Boolean {
        if (bytes.size < secret.size) return false
        for (at in 0..bytes.size - secret.size) {
            if (secret.indices.all { bytes[at + it] == secret[it] }) return true
        }
        return false
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        operations.values.forEach { it.cancel() }
        operations.clear()
        workers.shutdownNow()
        deadlines.shutdownNow()
    }
}
