package io.github.sofianbll.oortnx.ui

import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource

/** Words on screen: a resource read in the language of the moment, or text that is already words (a game's name). */
sealed interface Label {
    class Res(@param:StringRes val id: Int, vararg val args: Any) : Label
    class Raw(val text: String) : Label
    class Join(val parts: List<Label>, val lines: Boolean = false) : Label

    /** The same words in several languages, from a file rather than the resources. */
    class Words(val words: Map<String, String>) : Label
}

@Composable
fun Label.text(): String = when (this) {
    is Label.Raw -> text
    is Label.Words -> LocalConfiguration.current.locales[0].let { words[it.toLanguageTag()] ?: words[it.language] ?: words["en"].orEmpty() }
    is Label.Join -> parts.map { it.text() }.joinToString(if (lines) "\n" else "  ·  ")
    is Label.Res -> if (args.isEmpty()) stringResource(id) else stringResource(id, *args.map { if (it is Label) it.text() else it }.toTypedArray())
}

/** What a line does. */
sealed interface Kind {
    data object Info : Kind
    class Press(val run: () -> Unit) : Kind
    class Open(val route: Route) : Kind
    /** A page of the web, in the player's browser. */
    class Link(val url: String) : Kind
    /** Opens what follows it in the list, or closes it. */
    class Fold(val open: Boolean, val run: () -> Unit) : Kind
    class Toggle(val on: Boolean, val set: (Boolean) -> Unit) : Kind
    class Pick(val on: Boolean, val run: () -> Unit) : Kind
}

/** One line of a list: what it says and what it does. Every list of the app is made of these, for the finger and the controller alike. */
class RowItem(
    val id: String,
    val title: Label,
    val value: Label? = null,
    val note: Label? = null,
    val glyph: Glyph? = null,
    /** A project's card in place of a line. */
    val credit: CreditFace? = null,
    val danger: Boolean = false,
    val kind: Kind = Kind.Info,
)

/** What a project's card says besides its name; its picture, else its sign. */
class CreditFace(val byline: Label, val role: Label, val glyph: Glyph, @param:DrawableRes val picture: Int?)

/** A section of cards draws each row as a card of its own; `level`: all as tall as the tallest. `close`: near the one before it. */
class RowSection(val title: Label? = null, val footer: Label? = null, val cards: Boolean = false, val level: Boolean = false, val close: Boolean = false, val rows: List<RowItem>)

enum class Section { Home, Library, Controllers, Settings }

/** The keys above the library's covers, in their order. */
enum class LibraryKey { All, Favorites, Search, Sort }

/** A page opened over a section. */
sealed interface Route {
    data class GamePage(val packageName: String) : Route
    data object PadTest : Route
    data object Sounds : Route
    data object Buttons : Route
    data object Cloud : Route
    data object Integrations : Route
    data object CloudLibrary : Route
    data object CloudOff : Route
    data class CloudPage(val title: String) : Route
    data object WhichGames : Route
    data object Thanks : Route
    data class Licence(val text: LicenceText) : Route

    /** A name that says which page it is, to keep the focus of each. */
    val key: String get() = toString()

    /** The page as a word Android can keep while the app is away; [routeOf] reads it back. */
    val saved: String
        get() = when (this) {
            is GamePage -> "game:$packageName"
            is Licence -> "licence:${text.name}"
            PadTest -> "padtest"
            Sounds -> "sounds"
            Buttons -> "buttons"
            Cloud -> "cloud"
            Integrations -> "integrations"
            CloudLibrary -> "cloud-library"
            CloudOff -> "cloud-off"
            is CloudPage -> "cloud-game:$title"
            WhichGames -> "which"
            Thanks -> "thanks"
        }
}

/** Null for a word this version does not know. */
fun routeOf(saved: String): Route? {
    val rest = saved.substringAfter(':', "")
    return when (saved.substringBefore(':')) {
        "game" -> Route.GamePage(rest)
        "licence" -> LicenceText.entries.firstOrNull { it.name == rest }?.let { Route.Licence(it) }
        "padtest" -> Route.PadTest
        "sounds" -> Route.Sounds
        "buttons" -> Route.Buttons
        "cloud" -> Route.Cloud
        "integrations" -> Route.Integrations
        "cloud-library" -> Route.CloudLibrary
        "cloud-off" -> Route.CloudOff
        "cloud-game" -> rest.takeIf { it.length == 16 && it.all { c -> c in '0'..'9' || c in 'A'..'F' } }?.let { Route.CloudPage(it) }
        "which" -> Route.WhichGames
        "thanks" -> Route.Thanks
        else -> null
    }
}

/** A page of words with nothing to choose: up and down scroll it. */
val Route?.isText: Boolean get() = this is Route.Licence || this == Route.WhichGames

/** The texts packaged with the app (assets/licences). */
enum class LicenceText(val file: String, val title: String) {
    Oort("oort-nx.txt", "Oort NX"),
    Notices("notices.txt", "NOTICE"),
    Apache("apache-2.0.txt", "Apache License 2.0"),
}
