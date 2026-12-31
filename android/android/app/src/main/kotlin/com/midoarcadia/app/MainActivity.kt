package com.midoarcadia.app

import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Native Android-Brücke (Kotlin) für MidoArcadia.
 * Flutter (UI) <-> Kotlin (Geräteinfo, Core-Verwaltung, Dateizugriff, Spielstände).
 * Fehlercodes: NOT_BUNDLED, INCOMPATIBLE, IO_ERROR, CANCELLED, UNSUPPORTED, INVALID_ARGUMENT.
 */
class MainActivity : FlutterActivity() {

    private val channelName = "midoarcadia/emulator"
    private var pickResult: MethodChannel.Result? = null

    companion object {
        private const val REQ_PICK_ROM = 1001
        private const val REQ_PICK_GENERIC = 1002
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            REQ_PICK_ROM -> handleRomPick(resultCode, data)
            REQ_PICK_GENERIC -> handleGenericPick(resultCode, data)
        }
    }

    private fun handleRomPick(resultCode: Int, data: Intent?) {
        val cb = pickResult ?: return
        pickResult = null
        if (resultCode != Activity.RESULT_OK) {
            cb.success(null)
            return
        }
        val uri: Uri? = data?.data
        if (uri == null) {
            cb.success(null)
            return
        }
        Thread {
            try {
                val info = copyUriToRoms(uri)
                Handler(Looper.getMainLooper()).post {
                    val map = HashMap<String, Any>()
                    map["name"] = info.first
                    map["path"] = info.second.path
                    map["size"] = info.third
                    map["sha256"] = info.fourth
                    cb.success(map)
                }
            } catch (e: Exception) {
                Handler(Looper.getMainLooper()).post {
                    cb.error("IO_ERROR", e.message ?: "Datei konnte nicht kopiert werden", null)
                }
            }
        }.start()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "getDeviceInfo" -> result.success(deviceInfo())
                    "getCoreStatuses" -> {
                        val cores = call.argument<List<*>>("cores") ?: emptyList<Any>()
                        val primaryAbi = call.argument<String>("primaryAbi") ?: primaryAbi()
                        result.success(coreStatuses(cores, primaryAbi))
                    }
                    "pickRomFile" -> pickRomFile(result)
                    "listLocalRoms" -> result.success(listLocalRoms())
                    "saveSaveState" -> threaded(result) { saveState(call) }
                    "listSaveStates" -> result.success(listSaveStates(call))
                    "loadSaveState" -> threaded(result) { loadSaveState(call) }
                    "deleteSaveState" -> threaded(result) { deleteSaveState(call) }
                    "ensureInstallLayout" -> result.success(ensureInstallLayout())
                    "pickCoreFile" -> pickFileGeneric(result, "core")
                    "listManualCores" -> threaded(result) { listManualCores() }
                    "pickBiosFile" -> {
                        val system = call.argument<String>("system") ?: ""
                        pickFileGeneric(result, "bios", system)
                    }
                    "listBios" -> threaded(result) { listBios() }
                    "startRetroGame" -> startRetroGame(call, result)
                    else -> result.notImplemented()
                }
            } catch (e: IllegalArgumentException) {
                result.error("INVALID_ARGUMENT", e.message, null)
            } catch (e: Exception) {
                result.error("IO_ERROR", e.message, null)
            }
        }
    }

    private fun threaded(result: MethodChannel.Result, block: () -> Any?) {
        Thread {
            try {
                val value = block()
                Handler(Looper.getMainLooper()).post { result.success(value) }
            } catch (e: Exception) {
                Handler(Looper.getMainLooper()).post {
                    result.error("IO_ERROR", e.message, null)
                }
            }
        }.start()
    }

    private fun primaryAbi(): String =
        Build.SUPPORTED_ABIS.firstOrNull() ?: "unknown"

    private fun deviceInfo(): Map<String, Any> {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val mem = ActivityManager.MemoryInfo()
        am.getMemoryInfo(mem)
        val map = HashMap<String, Any>()
        map["primaryAbi"] = primaryAbi()
        map["allAbis"] = Build.SUPPORTED_ABIS.toList()
        map["androidSdk"] = Build.VERSION.SDK_INT
        map["androidRelease"] = Build.VERSION.RELEASE ?: ""
        map["model"] = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
        map["totalRamMb"] = (mem.totalMem / (1024 * 1024)).toInt()
        return map
    }

    @Suppress("UNCHECKED_CAST")
    private fun coreStatuses(cores: List<*>, primaryAbi: String): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        val bundledDir = File(installBase(), "cores")
        for (raw in cores) {
            val core = raw as? Map<*, *> ?: continue
            val id = core["id"]?.toString() ?: continue
            val lib = core["libraryFile"]?.toString()
            val archs = (core["architectures"] as? List<*>)?.map { it.toString() } ?: emptyList()
            val status: String = when {
                lib.isNullOrEmpty() -> "bundled"
                File(applicationInfo.nativeLibraryDir, lib).exists() || File(bundledDir, lib).exists() -> "bundled"
                archs.isNotEmpty() && !archs.contains(primaryAbi) -> "incompatible"
                else -> "not-bundled"
            }
            val m = HashMap<String, Any>()
            m["id"] = id
            m["status"] = status
            out.add(m)
        }
        return out
    }

    private fun pickRomFile(result: MethodChannel.Result) {
        if (pickResult != null) {
            result.error("INVALID_ARGUMENT", "Dateiauswahl läuft bereits", null)
            return
        }
        pickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        try {
            startActivityForResult(intent, REQ_PICK_ROM)
        } catch (e: Exception) {
            pickResult = null
            result.error("UNSUPPORTED", "Kein Dateiauswahl-Dialog verfügbar: ${e.message}", null)
        }
    }

    private fun installBase(): File {
        val dir = File(filesDir, "mgv")
        if (!dir.exists()) dir.mkdirs()
        return dir
    }

    private fun romsDir(): File {
        val dir = File(installBase(), "roms")
        if (!dir.exists()) dir.mkdirs()
        return dir
    }

    private fun safeName(raw: String): String {
        val clean = raw.replace(Regex("[^A-Za-z0-9._-]"), "_")
        return clean.ifEmpty { "rom.bin" }
    }

    private fun copyUriToRoms(uri: Uri): Quadruple<String, File, Long, String> {
        var displayName = "rom.bin"
        contentResolver.query(uri, null, null, null, null)?.use { cursor ->
            val idx = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
            if (idx >= 0 && cursor.moveToFirst()) {
                cursor.getString(idx)?.let { displayName = it }
            }
        }
        displayName = safeName(displayName)
        val dir = romsDir()
        var target = File(dir, displayName)
        var counter = 1
        while (target.exists()) {
            val dot = displayName.lastIndexOf('.')
            val base = if (dot > 0) displayName.substring(0, dot) else displayName
            val ext = if (dot > 0) displayName.substring(dot) else ""
            target = File(dir, "${base}_$counter$ext")
            counter++
        }
        val digest = MessageDigest.getInstance("SHA-256")
        var size = 0L
        contentResolver.openInputStream(uri)?.use { input ->
            target.outputStream().use { output ->
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val read = input.read(buf)
                    if (read <= 0) break
                    output.write(buf, 0, read)
                    digest.update(buf, 0, read)
                    size += read
                }
            }
        } ?: throw IllegalStateException("Datei konnte nicht geöffnet werden")
        val hash = digest.digest().joinToString("") { "%02x".format(it) }
        return Quadruple(target.name, target, size, hash)
    }

    private fun listLocalRoms(): List<Map<String, Any>> {
        val dir = romsDir()
        val files = dir.listFiles()?.sortedBy { it.lastModified() }?.reversed() ?: emptyList()
        return files.map { f ->
            val m = HashMap<String, Any>()
            m["name"] = f.name
            m["path"] = f.absolutePath
            m["size"] = f.length()
            m["sha256"] = sha256Hex(f)
            m
        }
    }

    private fun sha256Hex(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buf = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buf)
                if (read <= 0) break
                digest.update(buf, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun stateDir(gameId: String, system: String, emulatorId: String): File {
        val dir = File(File(File(installBase(), "savestates"), safeName(system)), "${safeName(emulatorId)}/${safeName(gameId)}")
        if (!dir.exists()) dir.mkdirs()
        return dir
    }

    private fun metaMap(file: File, gameId: String, system: String, emulatorId: String, slot: String): Map<String, Any> {
        val metaFile = File(file.parentFile, "$slot.json")
        var updatedAt = ""
        var size = file.length()
        if (metaFile.exists()) {
            try {
                val obj = JSONObject(metaFile.readText())
                updatedAt = obj.optString("updatedAt", "")
                size = obj.optLong("size", size)
            } catch (_: Exception) { /* Metadaten optional */ }
        }
        val m = HashMap<String, Any>()
        m["gameId"] = gameId
        m["system"] = system
        m["emulatorId"] = emulatorId
        m["slot"] = slot
        m["size"] = size
        m["updatedAt"] = updatedAt
        return m
    }

    private fun saveState(call: io.flutter.plugin.common.MethodCall): Map<String, Any> {
        val gameId = call.argument<String>("gameId") ?: throw IllegalArgumentException("gameId fehlt")
        val system = call.argument<String>("system") ?: throw IllegalArgumentException("system fehlt")
        val emulatorId = call.argument<String>("emulatorId") ?: throw IllegalArgumentException("emulatorId fehlt")
        val slot = safeName(call.argument<String>("slot") ?: "auto")
        val b64 = call.argument<String>("dataBase64") ?: throw IllegalArgumentException("dataBase64 fehlt")
        val bytes = Base64.decode(b64, Base64.NO_WRAP)
        val dir = stateDir(gameId, system, emulatorId)
        val file = File(dir, "$slot.state")
        file.writeBytes(bytes)
        val ts = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).format(Date())
        val meta = JSONObject()
        meta.put("gameId", gameId); meta.put("system", system); meta.put("emulatorId", emulatorId)
        meta.put("slot", slot); meta.put("size", bytes.size); meta.put("updatedAt", ts)
        File(dir, "$slot.json").writeText(meta.toString())
        return metaMap(file, gameId, system, emulatorId, slot)
    }

    private fun listSaveStates(call: io.flutter.plugin.common.MethodCall): List<Map<String, Any>> {
        val gameId = call.argument<String>("gameId") ?: return emptyList()
        val system = call.argument<String>("system") ?: return emptyList()
        val emulatorId = call.argument<String>("emulatorId") ?: return emptyList()
        val dir = File(File(File(installBase(), "savestates"), safeName(system)), "${safeName(emulatorId)}/${safeName(gameId)}")
        if (!dir.exists()) return emptyList()
        val files = dir.listFiles { f -> f.name.endsWith(".state") } ?: return emptyList()
        return files.map { f ->
            val slot = f.name.removeSuffix(".state")
            metaMap(f, gameId, system, emulatorId, slot)
        }.sortedByDescending { it["updatedAt"].toString() }
    }

    private fun loadSaveState(call: io.flutter.plugin.common.MethodCall): String {
        val gameId = call.argument<String>("gameId") ?: throw IllegalArgumentException("gameId fehlt")
        val system = call.argument<String>("system") ?: ""
        val emulatorId = call.argument<String>("emulatorId") ?: ""
        val slot = safeName(call.argument<String>("slot") ?: "auto")
        val file = File(stateDir(gameId, system, emulatorId), "$slot.state")
        if (!file.exists()) throw IllegalStateException("Spielstand nicht gefunden: $slot")
        return Base64.encodeToString(file.readBytes(), Base64.NO_WRAP)
    }

    private fun deleteSaveState(call: io.flutter.plugin.common.MethodCall): Boolean {
        val gameId = call.argument<String>("gameId") ?: return false
        val system = call.argument<String>("system") ?: ""
        val emulatorId = call.argument<String>("emulatorId") ?: ""
        val slot = safeName(call.argument<String>("slot") ?: "auto")
        val dir = stateDir(gameId, system, emulatorId)
        val f1 = File(dir, "$slot.state").delete()
        val f2 = File(dir, "$slot.json").delete()
        return f1 || f2
    }


    // --- Installationslayout, manuelle Cores/BIOS, Retro-Start ---

    private fun ensureInstallLayout(): Map<String, Any> {
        val base = installBase()
        val systems = listOf("psx", "gb", "gba", "genesis", "arcade", "nes", "snes", "n64", "homecomputers")
        val dirs = mutableListOf("roms", "cores", "savestates", "downloads", "bios")
        for (sys in systems) dirs.add("bios/$sys")
        val created = ArrayList<String>()
        val guides = mapOf(
            "roms" to "Eigene ROM-Dateien hier ablegen oder in der App ueber 'Datei importieren' / Cloud-URL hinzufuegen. Nur rechtmaessig verwendbare Dateien.",
            "cores" to "Manuell hinzugefuegte Libretro-Cores (.so, arm64-v8a). Gebuendelte Cores liegen in der APK (jniLibs).",
            "savestates" to "Spielstaende je System/Emulator/Spiel (automatisch verwaltet).",
            "downloads" to "Downloads aus dem Download-Manager (Cloud-Importe).",
            "bios" to "BIOS-Dateien je System (psx, gb, gba, genesis, arcade...). BIOS-Dateien werden von der App NICHT mitgeliefert — nur eigene, rechtmaessig beschaffte Dateien hier ablegen/importieren."
        )
        for (rel in dirs) {
            val dir = File(base, rel)
            if (!dir.exists()) { dir.mkdirs(); created.add(rel) }
            val readme = File(dir, "README.txt")
            if (!readme.exists()) {
                val text = guides[rel] ?: guides[rel.removePrefix("bios/")] ?: "MidoArcadia Installationsordner."
                readme.writeText(text + "\nErstellt von MidoArcadia bei der Ersteinrichtung.\n")
            }
        }
        val m = HashMap<String, Any>()
        m["base"] = base.absolutePath
        m["created"] = created
        m["dirs"] = dirs
        return m
    }

    private var genericResult: MethodChannel.Result? = null
    private var genericKind: String = ""
    private var genericSystem: String = ""
    private fun handleGenericPick(resultCode: Int, data: Intent?) {
        val cb = genericResult ?: return
        genericResult = null
        if (resultCode != Activity.RESULT_OK) { cb.success(null); return }
        val uri: Uri? = data?.data
        if (uri == null) { cb.success(null); return }
        val kind = genericKind
        val system = genericSystem
        Thread {
            try {
                val destDir = when (kind) {
                    "core" -> File(installBase(), "cores")
                    "bios" -> File(File(installBase(), "bios"), safeName(system.ifEmpty { "misc" }))
                    else -> romsDir()
                }
                if (!destDir.exists()) destDir.mkdirs()
                val info = copyUriToDir(uri, destDir)
                Handler(Looper.getMainLooper()).post {
                    val map = HashMap<String, Any>()
                    map["name"] = info.first
                    map["path"] = info.second.absolutePath
                    map["size"] = info.third
                    map["sha256"] = info.fourth
                    map["kind"] = kind
                    map["system"] = system
                    cb.success(map)
                }
            } catch (e: Exception) {
                Handler(Looper.getMainLooper()).post { cb.error("IO_ERROR", e.message, null) }
            }
        }.start()
    }

    private fun pickFileGeneric(result: MethodChannel.Result, kind: String, system: String = "") {
        if (genericResult != null) {
            result.error("INVALID_ARGUMENT", "Dateiauswahl laeuft bereits", null)
            return
        }
        genericResult = result
        genericKind = kind
        genericSystem = system
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        try {
            startActivityForResult(intent, REQ_PICK_GENERIC)
        } catch (e: Exception) {
            genericResult = null
            result.error("UNSUPPORTED", "Kein Dateiauswahl-Dialog: ${e.message}", null)
        }
    }

    private fun copyUriToDir(uri: Uri, destDir: File): Quadruple<String, File, Long, String> {
        var displayName = "datei.bin"
        contentResolver.query(uri, null, null, null, null)?.use { cursor ->
            val idx = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
            if (idx >= 0 && cursor.moveToFirst()) cursor.getString(idx)?.let { displayName = it }
        }
        displayName = safeName(displayName)
        var target = File(destDir, displayName)
        var counter = 1
        while (target.exists()) {
            val dot = displayName.lastIndexOf('.')
            val base = if (dot > 0) displayName.substring(0, dot) else displayName
            val ext = if (dot > 0) displayName.substring(dot) else ""
            target = File(destDir, "${base}_$counter$ext")
            counter++
        }
        val digest = MessageDigest.getInstance("SHA-256")
        var size = 0L
        contentResolver.openInputStream(uri)?.use { input ->
            target.outputStream().use { output ->
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val read = input.read(buf)
                    if (read <= 0) break
                    output.write(buf, 0, read)
                    digest.update(buf, 0, read)
                    size += read
                }
            }
        } ?: throw IllegalStateException("Datei konnte nicht geoeffnet werden")
        val hash = digest.digest().joinToString("") { "%02x".format(it) }
        return Quadruple(target.name, target, size, hash)
    }

    private fun listManualCores(): List<Map<String, Any>> {
        val dir = File(installBase(), "cores")
        if (!dir.exists()) return emptyList()
        val files = dir.listFiles()?.sortedBy { it.lastModified() }?.reversed() ?: emptyList()
        return files.map { f ->
            val m = HashMap<String, Any>()
            m["name"] = f.name
            m["path"] = f.absolutePath
            m["size"] = f.length()
            m["sha256"] = sha256Hex(f)
            m
        }
    }

    private fun listBios(): List<Map<String, Any>> {
        val base = File(installBase(), "bios")
        val out = ArrayList<Map<String, Any>>()
        val subdirs = base.listFiles()?.filter { it.isDirectory } ?: emptyList()
        for (sub in subdirs) {
            val files = sub.listFiles() ?: continue
            for (f in files) {
                if (f.name == "README.txt") continue
                val m = HashMap<String, Any>()
                m["system"] = sub.name
                m["name"] = f.name
                m["path"] = f.absolutePath
                m["size"] = f.length()
                m["sha256"] = sha256Hex(f)
                out.add(m)
            }
        }
        return out
    }

    private fun startRetroGame(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        val romPath = call.argument<String>("romPath") ?: ""
        val libraryFile = call.argument<String>("coreLibraryFile") ?: ""
        if (romPath.isEmpty() || !File(romPath).exists()) {
            result.error("IO_ERROR", "ROM-Datei nicht gefunden: $romPath", null); return
        }
        if (libraryFile.isEmpty()) {
            result.error("INVALID_ARGUMENT", "coreLibraryFile fehlt", null); return
        }
        val manual = File(File(installBase(), "cores"), libraryFile)
        val bundled = File(applicationInfo.nativeLibraryDir, libraryFile)
        val corePath = when {
            manual.exists() -> manual.absolutePath
            bundled.exists() -> bundled.absolutePath
            else -> null
        }
        if (corePath == null) {
            result.error("NOT_BUNDLED", "Core $libraryFile ist nicht gebuendelt und nicht manuell vorhanden. Bitte Core manuell importieren oder App-Update abwarten.", null); return
        }
        val intent = Intent(this, RetroPlayerActivity::class.java)
        intent.putExtra("romPath", romPath)
        intent.putExtra("corePath", corePath)
        intent.putExtra("gameId", File(romPath).nameWithoutExtension)
        try {
            startActivity(intent)
            result.success("started:$corePath")
        } catch (e: Exception) {
            result.error("IO_ERROR", "Retro-Player konnte nicht gestartet werden: ${e.message}", null)
        }
    }

    data class Quadruple<A, B, C, D>(val first: A, val second: B, val third: C, val fourth: D)
}
