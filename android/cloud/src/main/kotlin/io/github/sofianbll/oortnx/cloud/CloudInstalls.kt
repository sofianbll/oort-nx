package io.github.sofianbll.oortnx.cloud

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.DocumentsContract
import io.github.sofianbll.oortnx.shelf.Json
import io.github.sofianbll.oortnx.shelf.ShelfBuild
import io.github.sofianbll.oortnx.shelf.ShelfCrypto
import io.github.sofianbll.oortnx.shelf.ShelfError
import io.github.sofianbll.oortnx.shelf.ShelfNames
import io.github.sofianbll.oortnx.shelf.ShelfStore
import io.github.sofianbll.oortnx.shelf.fail
import io.github.sofianbll.oortnx.shelf.hex
import io.github.sofianbll.oortnx.shelf.jsonObject
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest

/** What was installed from here: the build, its package, and the files it put in the shared folder. */
internal data class Receipt(val digest: String, val version: String, val packageName: String, val code: Long, val files: List<String>, val present: Boolean)

/** Checks an APK before Android is asked to install it, and puts a game's data where the player chose. Saves and Drive are never touched. */
internal class CloudInstalls(private val context: Context, private val store: ShelfStore, private val receipts: File) {
    private val prefs get() = context.getSharedPreferences("cloud", Context.MODE_PRIVATE)

    /** The folder the player chose for the games' data, kept between two runs by Android itself. */
    var folder: Uri?
        get() = prefs.getString("folder", null)?.let(Uri::parse)?.takeIf { uri -> context.contentResolver.persistedUriPermissions.any { it.uri == uri && it.isReadPermission && it.isWritePermission } }
        set(value) { prefs.edit().putString("folder", value?.toString()).commit() }

    fun all(): Map<String, Receipt> = receipts.listFiles().orEmpty().filter {
        it.extension == "json" && ShelfNames.isTitleID(it.nameWithoutExtension)
    }.mapNotNull { file ->
        try { readReceipt(file)?.let { file.nameWithoutExtension to it } } catch (_: IOException) { null }
    }.toMap()

    private fun readReceipt(file: File): Receipt? {
        if (Files.notExists(file.toPath())) return null
        val map = Json.read(file.readBytes()).jsonObject() ?: throw IOException("Unreadable receipt")
        val name = map["package"] as? String ?: throw IOException("Unreadable receipt")
        val code = map["code"] as? Long ?: throw IOException("Unreadable receipt")
        val digest = map["digest"] as? String ?: throw IOException("Unreadable receipt")
        val version = map["version"] as? String ?: throw IOException("Unreadable receipt")
        val files = (map["files"] as? List<*>)?.map {
            (it as? String)?.takeIf { path -> isDataPath("data/$path") } ?: throw IOException("Unreadable receipt")
        } ?: throw IOException("Unreadable receipt")
        return Receipt(digest, version, name, code, files, info(name)?.longVersionCode == code)
    }

    fun digests(): Map<String, String> = all().filterValues { it.present }.mapValues { it.value.digest }

    fun info(name: String): PackageInfo? = try { context.packageManager.getPackageInfo(name, 0) } catch (_: PackageManager.NameNotFoundException) { null }

    fun apk(build: ShelfBuild) = File(store.visible(build), build.packagePath)
    fun data(build: ShelfBuild) = build.entries.filter { it.path != build.packagePath }

    /** Relaunch after a lost installer callback: the installed APK must be the exact verified one. */
    fun alreadyInstalled(build: ShelfBuild): Boolean {
        val installed = build.packageID?.let(::info) ?: return false
        if (installed.longVersionCode != build.packageVersion) return false
        val base = installed.applicationInfo?.sourceDir?.let(::File) ?: return false
        val entry = build.entries.first { it.path == build.packagePath }
        return try { base.length() == entry.size && digest(base) == entry.sha256 } catch (_: IOException) { false }
    }

    /** Android checks the signature again when it installs; here the player is told before being asked anything. */
    @Suppress("DEPRECATION")
    fun check(build: ShelfBuild) {
        val file = apk(build)
        val entry = build.entries.first { it.path == build.packagePath }
        if (!file.isFile || digest(file) != entry.sha256) fail(ShelfError.WrongDigest)
        val info = context.packageManager.getPackageArchiveInfo(file.path, PackageManager.GET_SIGNING_CERTIFICATES or PackageManager.GET_SIGNATURES) ?: fail(ShelfError.InvalidManifest)
        // Android 10 gives an APK's signer only under its older name.
        val signers = (info.signingInfo?.apkContentsSigners ?: info.signatures).orEmpty().map { ShelfCrypto.sha256().digest(it.toByteArray()).hex() }
        refusal(build, info.packageName, info.longVersionCode, signers)?.let { fail(it) }
        for (one in data(build)) if (!isDataPath(one.path)) fail(ShelfError.UnsafeName)
    }

    private fun dataPaths(build: ShelfBuild) = data(build).map {
        if (!isDataPath(it.path)) fail(ShelfError.UnsafeName)
        it.path.removePrefix("data/")
    }

    /** Reject a known conflict before asking Android to change the installed package. */
    @Synchronized fun checkPlacement(build: ShelfBuild) {
        prepare(build, dataPaths(build))
    }

    private fun prepare(build: ShelfBuild, files: List<String>): SharedTree? {
        val old = readReceipt(receiptFile(build.titleID))
        CloudFilePlacement.requireNoRemoval(old?.files.orEmpty(), files)
        if (files.isEmpty()) return null
        val tree = SharedTree(folder ?: fail(ShelfError.LocalFile))
        for ((entry, path) in data(build).zip(files)) {
            val parent = tree.folder(build.titleID, path, create = false)
            val placed = parent != null && CloudFilePlacement.alreadyPlaced(parent, path.substringAfterLast('/'), entry.size, entry.sha256)
            if (!placed) {
                try {
                    CloudFilePlacement.verifySource(source(build, entry), entry.size, entry.sha256)
                } catch (_: CloudFilePlacement.MissingSource) {
                    fail(ShelfError.FilesMissing)
                } catch (_: CloudFilePlacement.InvalidCopy) {
                    fail(ShelfError.WrongDigest)
                }
            }
        }
        return tree
    }

    /** Publish the receipt only after every shared file is verified. Sources remain available for retry. */
    @Synchronized fun finish(build: ShelfBuild) {
        val files = dataPaths(build)
        val tree = prepare(build, files)
        if (tree != null) {
            for ((entry, path) in data(build).zip(files)) {
                val parent = tree.folder(build.titleID, path, create = true) ?: fail(ShelfError.LocalFile)
                try {
                    CloudFilePlacement.place(parent, path.substringAfterLast('/'), entry.size, entry.sha256, source(build, entry))
                } catch (_: CloudFilePlacement.MissingSource) {
                    fail(ShelfError.FilesMissing)
                } catch (_: CloudFilePlacement.InvalidCopy) {
                    fail(ShelfError.WrongDigest)
                } catch (failure: IOException) {
                    if (failure.message.orEmpty().contains("ENOSPC")) fail(ShelfError.NoSpace(entry.size))
                    throw failure
                }
            }
        }
        val content = CloudQueue.write(mapOf(
            "digest" to build.digest, "version" to build.gameVersion, "package" to build.packageID, "code" to build.packageVersion, "files" to files,
        )).toByteArray()
        Files.createDirectories(receipts.toPath())
        val candidate = File.createTempFile(build.titleID, ".new", receipts)
        candidate.outputStream().use { out -> out.write(content); out.fd.sync() }
        if (!candidate.readBytes().contentEquals(content)) throw IOException("Unreadable receipt candidate")
        val destination = receiptFile(build.titleID)
        Files.move(candidate.toPath(), destination.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        if (!destination.readBytes().contentEquals(content)) throw IOException("Receipt publication not confirmed")
    }

    private fun source(build: ShelfBuild, entry: ShelfBuild.Entry) = CloudFilePlacement.Source {
        val source = File(store.visible(build), entry.path)
        if (Files.notExists(source.toPath())) null else source.inputStream()
    }

    /** A legacy receipt names paths, not their current contents or which folder owns them. */
    @Synchronized fun clean(id: String) {
        if (!ShelfNames.isTitleID(id)) return
        val receipt = readReceipt(receiptFile(id)) ?: return
        if (!receipt.present) CloudFilePlacement.requireNoRemoval(receipt.files, emptyList())
    }

    private fun receiptFile(id: String): File {
        if (!ShelfNames.isTitleID(id)) fail(ShelfError.UnsafeName)
        return File(receipts, "$id.json")
    }

    private inner class SharedTree(private val tree: Uri) {
        private val resolver = context.contentResolver
        private val top = document(DocumentsContract.getTreeDocumentId(tree))
        private val directory = DocumentsContract.Document.MIME_TYPE_DIR

        fun folder(title: String, path: String, create: Boolean): CloudFilePlacement.Folder<Uri>? {
            var parent = top
            for (part in (listOf(title) + path.split('/').dropLast(1))) {
                parent = child(parent, part, folder = true)
                    ?: if (create) createDocument(parent, part, directory) else return null
            }
            val here = parent
            return object : CloudFilePlacement.Folder<Uri> {
                override fun findFile(name: String): Uri? = child(here, name, folder = false)
                override fun createFile(name: String): Uri = createDocument(here, name, "application/octet-stream")
                override fun read(document: Uri): InputStream = resolver.openInputStream(document) ?: throw IOException("Document unreadable")
                override fun write(document: Uri): OutputStream = resolver.openOutputStream(document, "w") ?: throw IOException("Document not writable")
                // The check build uses this adapter. SAF does not promise atomic no-replace against other writers.
                override fun rename(staged: Uri, name: String): Uri? = DocumentsContract.renameDocument(resolver, staged, name)
                    ?.let { renamed -> document(DocumentsContract.getDocumentId(renamed)) }
            }
        }

        private fun document(id: String) = DocumentsContract.buildDocumentUriUsingTree(tree, id)

        private fun child(parent: Uri, name: String, folder: Boolean): Uri? {
            val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, DocumentsContract.getDocumentId(parent))
            val columns = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE)
            val cursor = resolver.query(children, columns, null, null, null) ?: throw IOException("Folder unreadable")
            return cursor.use {
                var match: Uri? = null
                val wanted = ShelfNames.folded(name)
                while (it.moveToNext()) {
                    val actualName = it.getString(1) ?: throw IOException("Document name missing")
                    if (ShelfNames.folded(actualName) != wanted) continue
                    val type = it.getString(2) ?: throw IOException("Document type missing")
                    if (match != null || actualName != name || (type == directory) != folder) throw IOException("Conflicting document")
                    match = document(it.getString(0) ?: throw IOException("Document identifier missing"))
                }
                match
            }
        }

        private fun createDocument(parent: Uri, name: String, type: String): Uri {
            if (child(parent, name, folder = type == directory) != null) throw IOException("Document already exists")
            val created = DocumentsContract.createDocument(resolver, parent, type, name) ?: throw IOException("Document not created")
            val expected = document(DocumentsContract.getDocumentId(created))
            if (child(parent, name, folder = type == directory) != expected) throw IOException("Document creation not confirmed")
            return expected
        }
    }

    private fun digest(file: File): String {
        val hash: MessageDigest = ShelfCrypto.sha256()
        file.inputStream().use { input ->
            val buffer = ByteArray(1 shl 20)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                hash.update(buffer, 0, count)
            }
        }
        return hash.digest().hex()
    }

    companion object {
        /** The signed manifest names the package, its version and its signer: the APK must be that one. */
        fun refusal(build: ShelfBuild, name: String?, code: Long, signers: List<String>): ShelfError? = when {
            name != build.packageID || code != build.packageVersion -> ShelfError.WrongDigest
            signers != listOf(build.packageSigner) -> ShelfError.Unsigned
            else -> null
        }

        fun isDataPath(path: String): Boolean = path.startsWith("data/") && ShelfNames.isSafePath(path) && !path.removePrefix("data/").lowercase().startsWith("save")
    }
}
