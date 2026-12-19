package io.github.sofianbll.oortnx.cloud

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Bundle
import io.github.sofianbll.oortnx.shelf.ShelfError
import java.io.IOException

/** The only door of this app: Oort NX asks, Oort NX draws. Nobody else is answered. */
class CloudProvider : ContentProvider() {
    private val engine get() = CloudEngine.of(context!!)

    override fun onCreate(): Boolean = true

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle {
        // Android vouches for the caller's name; the signature says it is ours.
        if (!CloudGuard.allows(context!!, callingPackage)) throw SecurityException("not Oort NX")
        CloudWords.save(context!!, extras?.getString("language"))
        val answer = Bundle()
        when (method) {
            "state" -> Unit
            "turnOn" -> engine.turnOn()
            "code" -> answer.putString("result", engine.take(arg.orEmpty()))
            "changeCode" -> engine.changeCode()
            "turnOff" -> engine.turnOff(arg == "delete")
            "look" -> engine.look()
            "wifiOnly" -> engine.saveWifiOnly(arg == "yes")
            "pause" -> engine.pause(arg.orEmpty())
            "cancel" -> engine.cancel(arg.orEmpty())
            "clean" -> try {
                engine.installs.clean(arg.orEmpty())
            } catch (_: IOException) {
                answer.putString("result", ShelfError.LocalFile.code)
            }
            else -> throw IllegalArgumentException(method)
        }
        answer.putString("state", engine.state())
        return answer
    }

    override fun query(uri: Uri, projection: Array<String>?, selection: String?, args: Array<String>?, order: String?): Cursor? = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, args: Array<String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, args: Array<String>?): Int = 0

    companion object {
        fun uri(context: Context): Uri = Uri.Builder().scheme("content").authority(context.packageName).path("state").build()
    }
}
