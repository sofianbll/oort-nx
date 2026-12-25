package io.github.sofianbll.oortnx.ui

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class RouteTest {
    @Test fun everyPageSurvivesBeingKept() {
        val pages = listOf(Route.GamePage("org.nx2a.testmaree"), Route.PadTest, Route.Sounds, Route.Buttons, Route.Cloud, Route.WhichGames, Route.Thanks,
            Route.Integrations, Route.CloudLibrary, Route.CloudOff, Route.CloudPage("0100000000000025")) +
            LicenceText.entries.map { Route.Licence(it) }
        for (page in pages) assertEquals(page, routeOf(page.saved))
    }

    @Test fun anUnknownWordIsNoPage() {
        assertNull(routeOf("gone"))
        assertNull(routeOf("licence:gone"))
        assertNull(routeOf("cloud-game:gone"))
    }
}
