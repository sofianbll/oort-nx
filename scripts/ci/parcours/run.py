"""Play the eight Parcours scenes and keep a verdict even when one fails."""

import html
import json
import os
from pathlib import Path
import platform
import signal
import subprocess
import sys
import tempfile
import time

from prepare import prepare


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
GAMES = ["Jardin solaire", "Îlot de papier", "Rallye lunaire", "Phare de brume", "Port de minuit"]
WITNESS = "Témoin fictif Parcours\n".encode()
BLOCKED = "Le jeu a maintenant des fichiers locaux. Rouvre les options"
SANDBOX = """
(version 1)
(allow default)
(deny network*)
(deny file-read-data (subpath (param "ACCOUNT_HOME")) (subpath "/Volumes"))
(allow file-read-data (subpath (param "PACKAGE")) (subpath (param "FIXTURE")))
(deny file-write* (subpath (param "ACCOUNT_HOME")) (subpath "/Applications") (subpath "/Volumes"))
(allow file-write* (subpath (param "FIXTURE")))
"""


def command(*args, timeout=20, **options):
    return subprocess.run(args, check=True, timeout=timeout, text=True, **options).stdout


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def until(read, matches, description, seconds=7):
    deadline = time.monotonic() + seconds
    latest = read()
    while not matches(latest) and time.monotonic() < deadline:
        time.sleep(0.10)
        latest = read()
    check(matches(latest), f"{description}; dernière observation : {str(latest)[:1200]}")
    return latest


class Scene:
    def __init__(self, process, home, driver, binary, folder, mode):
        self.process, self.home, self.driver = process, home, driver
        self.binary, self.folder, self.mode = binary, folder, mode
        self.pid = None
        self.serial = 0

    def drive(self, name, *args):
        return command(self.driver, name, str(self.pid), *args,
                       env=dict(os.environ, OORT_PARCOURS_BINARY=str(self.binary)), capture_output=True)

    def ready(self):
        if self.process.poll() not in (0, None):
            raise AppUnavailable(f"LaunchServices a refusé la copie (code {self.process.returncode})")
        pid_file = self.home / "fixture.pid"
        if not pid_file.is_file():
            return "La copie n’a pas confirmé le profil isolé"
        self.pid = int(pid_file.read_text())
        try:
            self.drive("ready")
            return True
        except subprocess.CalledProcessError as error:
            return error.stderr.strip() or "Fenêtre pas encore disponible"

    def fixture(self, scenario="read"):
        self.serial += 1
        request = self.home / "request.next"
        request.write_text(f"{self.serial} {scenario}", encoding="utf-8")
        request.replace(self.home / "request")

        def response():
            path = self.home / "state.json"
            return json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {}

        try:
            state = until(response, lambda value: value.get("request") == str(self.serial), f"Réponse à {scenario}")
        except AssertionError as error:
            raise FixtureUnavailable(str(error)) from error
        if scenario != "read":
            print(f"{self.folder.name}: fixture {scenario}", flush=True)
        return state

    def wait(self, **expected):
        return until(self.fixture, lambda state: all(state[key] == value for key, value in expected.items()),
                     f"État attendu : {expected}")

    def keys(self, *keys, observe=None):
        print(f"{self.folder.name}: {self.mode} {' '.join(keys)}", flush=True)
        if self.mode == "manette-injectee":
            for key in keys:
                state = self.fixture(key)
                if observe is not None and not observe(key, state):
                    return
                time.sleep(0.08)
        else:
            self.drive("key", *keys)

    def seek(self, key, value, direction="down", count=24):
        for _ in range(count):
            if self.fixture()[key] == value:
                return
            self.keys(direction)
        self.wait(**{key: value})

    def capture(self, name):
        image = self.folder / f"{name}.png"
        if sys.argv[1:]:
            self.drive("foreground")
        else:
            ready = self.ready()
            if ready is not True:
                raise AppUnavailable(ready)
        state = self.fixture()
        window_id = state["windowNumber"]
        if int(window_id) <= 0:
            raise FixtureUnavailable("La fenêtre Parcours n’a pas de numéro de capture")
        command("/usr/sbin/screencapture", "-x", "-o", "-l", window_id, image)
        check(image.stat().st_size > 1024, "Capture de fenêtre vide")
        (self.folder / f"{name}.state.json").write_text(
            json.dumps(state, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        return image

    def snapshot(self, name):
        self.capture(name)
        ax = self.drive("tree")
        (self.folder / f"{name}.ax.json").write_text(ax, encoding="utf-8")
        return json.loads(ax)

    def catalog_names(self):
        catalog = self.home / "Library/Application Support/Oort NX Dev/catalog.json"
        return sorted(item["data"]["name"] for item in json.loads(catalog.read_text())["games"])


def visible(nodes, *labels):
    text = "\n".join(label for node in nodes for label in node["text"])
    for label in labels:
        check(label in text, f"Texte absent de l’arbre AX : {label}")


def action(nodes, label):
    matches = [node for node in nodes if label in node["text"] and "AXPress" in node["actions"]
               and node.get("enabled") is not False]
    check(len(matches) == 1, f"Action AX attendue une fois : {label} (observée {len(matches)} fois)")


def depart(scene):
    scene.wait(profile="Parcours fictif", route="library", notice="")
    until(scene.fixture, lambda state: sorted(state["visibleGames"].split("|")) == sorted(GAMES),
          "Les cinq fiches doivent apparaître dans la bibliothèque")
    scene.snapshot("01-bibliotheque")
    check(scene.catalog_names() == sorted(GAMES), "Le catalogue de départ ne contient pas les cinq fiches fictives")


def permissions(scene):
    scene.fixture("e17")
    scene.wait(notice="Autorisations après la mise à jour", noticeFocus="retry", permissionRequests="0")
    scene.snapshot("01-e17")
    scene.keys("left", "confirm")
    scene.wait(route="library", notice="", permissionRequests="0")
    scene.snapshot("02-plus-tard")
    scene.fixture("e17")
    scene.wait(noticeFocus="retry")
    scene.keys("confirm")
    until(scene.fixture, lambda state: "permissions" in state["route"], "Page Autorisations")
    scene.wait(permissionRequests="0", permission="notAsked")
    scene.snapshot("03-autorisations")
    if not scene.fixture()["settingsFocus"]:
        scene.keys("right")
    scene.seek("settingsFocus", "permissionNotifications", count=12)
    scene.keys("confirm", "confirm")
    scene.wait(permissionChecking="true", permissionRequests="1")
    scene.snapshot("04-demande-en-cours")
    scene.wait(permissionChecking="false", permission="allowed", permissionRequests="1")
    scene.snapshot("05-autorise")
    if not scene.fixture()["settingsFocus"]:
        scene.keys("right")
    first = scene.fixture()["settingsFocus"]
    scene.keys("up" if first == "permissionGameFolders" else "down")
    until(scene.fixture, lambda state: state["settingsFocus"] not in ("", first), "La sélection bouge après la demande")
    for _ in range(4):
        if scene.fixture()["route"] == "library":
            break
        scene.keys("cancel")
    scene.wait(route="library", permissionRequests="1")
    scene.snapshot("06-retour-bibliotheque")


def compilation(scene):
    for index, name in enumerate(GAMES[:3]):
        scene.fixture(f"build-{index}")
        scene.wait(selectedGame=name, spotlightFocus="row")
        scene.keys("down")
        scene.wait(spotlightFocus="pills", pill="0", selectedGame=name)
        ax = scene.snapshot(f"{index+1}a-premiere-action")
        primary = ["Relancer la compilation", "Ouvrir la configuration"] if index < 2 else ["Jouer"]
        buttons = [label for node in ax if node["role"] == "AXButton" for label in node["text"]]
        relevant = [label for label in buttons
                    if label in ("Relancer la compilation", "Ouvrir la configuration", "Jouer", "Ouvrir le journal")]
        check(relevant and relevant[0] in primary, f"Première action inattendue pour {name} : {relevant}")
        has_log = "Ouvrir le journal" in relevant
        check(has_log == (index != 1), f"Présence du journal incorrecte : {name}")
        scene.keys("right")
        # Without a log, the cloud pill follows the sole build action.
        scene.wait(spotlightFocus="pills", pill="1", selectedGame=name)
        scene.snapshot(f"{index+1}b-action-suivante")
        scene.keys("cancel")
        scene.wait(spotlightFocus="row", selectedGame=name)
        scene.snapshot(f"{index+1}c-retour")


def activity(scene):
    scene.fixture("activity")
    scene.wait(activityFocus="refresh", refreshRunning="true")
    scene.snapshot("01-en-cours")
    scene.keys("secondary")
    scene.wait(refreshRunning="false")
    scene.snapshot("02-arret")
    scene.seek("activityFocus", "cloud-failure", count=5)
    visible(scene.snapshot("03-echec"), "Phare de brume", "Ouvrir Stockage")
    scene.keys("confirm")
    until(scene.fixture, lambda state: "portingStorage" in state["route"], "Action Stockage de l’échec")
    scene.snapshot("04-stockage")
    scene.wait(menuOpen="false")


def result(scene):
    scene.fixture("result")
    scene.wait(resultRow="1", refreshRequests="0")
    scene.snapshot("01-fiche-illisible-au-depart")
    scene.keys("up")
    scene.wait(resultRow="0", refreshRequests="0")
    scene.snapshot("02-premiere-ligne")
    scene.keys("confirm")
    scene.wait(resultRow="0", refreshRequests="0")
    scene.keys("down")
    scene.wait(resultRow="1")
    scene.snapshot("03-fiche-illisible")
    scene.keys("down", "confirm")
    scene.wait(resultRow="2", refreshRequests="0")
    scene.snapshot("04-sans-action")
    scene.keys("up", "confirm")
    scene.wait(notice="Reprise fictive demandée", refreshRequests="1")
    scene.snapshot("05-reprise-unique")


def scroll_notes(scene):
    state = until(scene.fixture, lambda value: int(value["scrollEnd"]) > 0, "Les notes doivent défiler")
    for _ in range(int(state["scrollEnd"]) + 1):
        state = scene.fixture()
        if state["scroll"] == state["scrollEnd"]:
            return
        scene.keys("down")
    raise AssertionError("Fin des notes non atteinte")


def update(scene):
    scene.fixture("update")
    scene.wait(updateOffered="true", updateEnabled="false", updateFocus="later", scroll="0")
    scene.snapshot("01-bloque")
    scroll_notes(scene)
    scene.wait(updateEnabled="false", updateFocus="later")
    visible(scene.snapshot("02-fin-des-notes"), "FIN DES NOTES DE LA SÉANCE")
    scene.fixture("finish-transfer")
    scene.wait(updateEnabled="true", updateAvailable="true", updateFocus="later")
    time.sleep(0.4)
    scene.wait(updateAvailable="true")
    scene.snapshot("03-disponible")
    scene.keys("right")
    scene.wait(updateFocus="update")
    scene.snapshot("04-bouton-actualiser")
    scene.keys("left")
    scene.wait(updateFocus="later")
    scene.keys("confirm")
    scene.wait(updateOffered="false")
    scene.snapshot("05-ferme")


def open_removal(scene):
    scene.seek("removeRowFocused", "true")
    scene.keys("confirm")
    scene.wait(removalFocus="cancel")


def accessibility(scene):
    issues = []

    def inspect(name, text, actions):
        ax = scene.snapshot(name)
        try:
            visible(ax, *text)
        except AssertionError as error:
            issues.append(f"{name}: {error}")
        for label in actions:
            try:
                action(ax, label)
            except AssertionError as error:
                issues.append(f"{name}: {error}")

    scene.fixture("e17")
    scene.wait(noticeFocus="retry")
    scene.keys("confirm")
    until(scene.fixture, lambda state: "permissions" in state["route"], "Page Autorisations")
    inspect("01-autorisations", ("Notifications", "À demander"), ("Autoriser",))
    for _ in range(4):
        if scene.fixture()["route"] == "library":
            break
        scene.keys("cancel")
    scene.wait(route="library")
    scene.fixture("result")
    inspect("02-bilan", ("Jardin solaire", "Îlot de papier", "Fiche cloud illisible", "Port de minuit", "Fichiers ambigus"),
            ("Actualiser",))
    scene.keys("cancel")
    scene.wait(notice="")
    scene.fixture("removal")
    open_removal(scene)
    inspect("03-retrait", ("La fiche du jeu et ses réglages", "Ta copie cloud et tes sauvegardes"),
            ("Annuler", "Retirer de la bibliothèque"))
    scene.keys("cancel", "cancel", "cancel")
    scene.wait(route="library")
    scene.fixture("update")
    scroll_notes(scene)
    inspect("04-mise-a-jour", ("FIN DES NOTES DE LA SÉANCE", "Mettre à jour"), ("Plus tard",))
    scene.keys("cancel")
    scene.wait(updateOffered="false")
    scene.fixture("recovery")
    inspect("05-recuperation", ("Drive", "ouvre le journal"), ("Réessayer",))
    scene.keys("cancel")
    scene.wait(notice="")
    check(not issues, "; ".join(issues))


def removal(scene):
    scene.fixture("removal")
    open_removal(scene)
    scene.snapshot("01-annuler-selectionne")
    # Return/A at the initial focus must cancel, as must Escape/B.
    scene.keys("confirm")
    scene.wait(removalFocus="")
    check(scene.catalog_names() == sorted(GAMES), "La fiche a disparu en validant Annuler")
    open_removal(scene)
    scene.keys("cancel")
    scene.wait(removalFocus="")
    open_removal(scene)
    scene.keys("right")
    scene.wait(removalFocus="remove")
    scene.keys("confirm")
    after = sorted(set(GAMES) - {"Phare de brume"})
    until(scene.catalog_names, lambda names: names == after, "Seule la fiche Phare de brume est retirée")
    scene.snapshot("02-fiche-retiree")
    scene.fixture("late-removal")
    open_removal(scene)
    late = scene.home / "Apps/Port de minuit.app/Témoin.txt"
    check(not late.exists(), "Le témoin doit être absent au moment de la confirmation")
    scene.snapshot("03-avant-fichier-tardif")
    scene.fixture("late-file")
    check(late.read_bytes() == WITNESS, "Le fichier n’est pas apparu dans la confirmation ouverte")
    scene.wait(removalFocus="cancel")
    scene.keys("right")
    scene.wait(removalFocus="remove")
    scene.keys("confirm")
    scene.wait(removalFocus="")
    until(scene.fixture, lambda state: state["notice"] or state["alert"], "Refus affiché")
    visible(scene.snapshot("04-refus-fichier-tardif"), BLOCKED)
    check(scene.catalog_names() == after and late.read_bytes() == WITNESS, "La fiche et le fichier tardif doivent rester")
    check((scene.home / "Témoin.txt").read_bytes() == WITNESS, "Le témoin indépendant a changé")
    check(not list((scene.home / "Corbeille").iterdir()), "La Corbeille de séance n’est plus vide")
    (scene.folder / "fichiers.txt").write_text(
        "Phare de brume : seule fiche retirée\nPort de minuit : fiche et fichier présents\n"
        "Témoin et Corbeille : inchangés\n", encoding="utf-8")


STEPS = [
    ("01-depart", depart), ("02-e17", permissions), ("03-compilation", compilation),
    ("04-activite", activity), ("05-resultat", result), ("06-mise-a-jour", update),
    ("07-voiceover-ax", accessibility), ("08-retrait", removal),
]


def controllers(scene):
    scene.fixture("pads-settings")
    scene.wait(padCount="0")
    visible(scene.snapshot("01-sans-manette"), "Manettes", "Clavier du Mac")
    scene.fixture("pads-pro")
    scene.wait(padCount="1")
    visible(scene.snapshot("02-carte-large"), "Pro fictive", "Joueur 1")
    scene.fixture("pads-xbox")
    scene.wait(padCount="2")
    visible(scene.snapshot("03-deux-cartes"), "Pro fictive", "Xbox fictive", "Joueur 2", "USB", "Bluetooth")
    scene.fixture("pads-move-pro")
    scene.wait(**{"left-Pro fictive": "0.4", "button-Pro fictive": "true", "left-Xbox fictive": "0.0"})
    scene.fixture("pads-pull-xbox")
    scene.wait(**{"trigger-Xbox fictive": "0.55", "trigger-Pro fictive": "0.0", "button-Xbox fictive": "false"})
    scene.snapshot("04-stick-bouton-et-gachette")


def identify_controllers(scene):
    scene.fixture("pads-pro")
    scene.fixture("pads-xbox")
    scene.fixture("pads-powera")
    scene.fixture("pads-settings")
    scene.wait(padCount="3")
    nodes = scene.snapshot("01-batterie-et-transport-ax")
    visible(nodes, "en charge", "Niveau de batterie inconnu", "Lic Pro Controller", "Identifier")
    scene.keys("right")
    scene.wait(settingsFocus="controllerCards-0")
    scene.keys("right", "secondary")
    scene.wait(gcIdentify="Xbox fictive", hidIdentify="")
    scene.snapshot("02-identifier-xbox")
    scene.keys("down", "secondary")
    scene.wait(hidIdentify="Lic Pro Controller")
    scene.snapshot("03-identifier-powera")


def controller_focus(scene):
    scene.fixture("pads-pro")
    scene.fixture("pads-xbox")
    scene.fixture("pads-settings")
    xbox = scene.wait(padCount="2")["padIDs"].split("|")[1]
    scene.keys("right")
    scene.wait(settingsFocus="controllerCards-0")
    scene.keys("right")
    scene.wait(controllerFocus=xbox)
    scene.keys("confirm")
    scene.wait(playersFocus="player(2)")
    visible(scene.snapshot("01-joueur-2"), "Joueurs", "Place libre")
    scene.keys("cancel")
    scene.wait(playersFocus="", controllerFocus=xbox)
    scene.snapshot("02-retour-carte")
    scene.fixture("pads-remove-pro")
    scene.wait(padCount="1", controllerFocus=xbox)
    scene.snapshot("03-focus-apres-retrait")
    scene.fixture("pads-pro")
    scene.wait(padCount="2", controllerFocus=xbox)
    scene.snapshot("04-focus-apres-retour")
    scene.fixture("removal")
    open_removal(scene)
    action(scene.snapshot("05-action-de-retrait-unique"), "Retirer de la bibliothèque")


def controller_grid(scene):
    for model in ("pro", "xbox", "powera"):
        scene.fixture(f"pads-{model}")
    scene.fixture("pads-settings")
    scene.wait(padCount="3")
    scene.keys("right", "down", "right")
    scene.wait(controllerFocus="controllerStatus")
    visible(scene.snapshot("01-ajouter-accessible"), "Ajouter une manette")
    refreshes = int(scene.fixture()["refreshes"])
    scene.keys("confirm")
    scene.wait(refreshes=str(refreshes + 1))
    scene.fixture("pads-four")
    scene.wait(padCount="4")
    visible(scene.snapshot("02-quatre"), "DualSense fictive")
    scene.fixture("pads-eight")
    scene.wait(padCount="8")
    visible(scene.snapshot("03-huit"), "Manette fictive 8")


def draft_keyboard_player(scene):
    scene.fixture("pads-pro")
    scene.fixture("pads-xbox")
    scene.fixture("pads-keyboard")
    scene.wait(controllerFocus="keyboardPlays", keyboardPlays="withPlayerOne")
    scene.keys("right")
    scene.wait(keyboardDraft="ownPlayer", keyboardPlays="withPlayerOne")


def controller_keyboard_player(scene):
    draft_keyboard_player(scene)
    scene.keys("save")
    scene.wait(settingsDecision="true")
    visible(scene.snapshot("00-confirmer-enregistrement"), "Réglages non enregistrés")
    scene.keys("confirm")
    scene.wait(keyboardPlays="ownPlayer", **{"lights-Pro fictive": "2", "lights-Xbox fictive": "3"})
    visible(scene.snapshot("01-clavier-joueur-1"), "Joueur 1", "Clavier du Mac", "Joueur 2", "Joueur 3")
    stored = scene.home / "Library/Application Support/Oort NX Dev/settings.json"
    check(json.loads(stored.read_text())["keyboardPlays"] == "ownPlayer", "Le réglage doit être écrit")
    scene.fixture("pads-game-busy")
    scene.fixture("pads-four")
    scene.wait(**{"padCount": "3", "lights-Pro fictive": ""})
    scene.snapshot("02-jeu-fictif-en-cours")
    scene.fixture("pads-game-ended")
    scene.wait(**{"lights-Pro fictive": "2", "lights-Xbox fictive": "3"})
    scene.snapshot("03-voyants-demandes-au-retour")


def controller_keys(scene):
    scene.fixture("pads-pro")
    scene.fixture("pads-keys")
    scene.wait(controllerFocus="keyboardKeys")
    scene.keys("confirm")
    names = scene.fixture()["keyNames"]
    visible(scene.snapshot("01-guide-en-jeu"), "Stick gauche", " · ".join(names))
    scene.keys("cancel")
    scene.wait(controllerFocus="keyboardKeys")
    scene.snapshot("02-retour-au-clavier")


def open_onscreen_keyboard(scene):
    scene.fixture("pads-azerty")
    scene.wait(keyboardLayout="AZERTY")
    scene.fixture("pads-search")
    scene.wait(textFieldFocused="true", keyboardOpen="false")
    scene.fixture("pads-pro")


def type_az(scene):
    scene.keys("confirm", "right", "confirm")
    scene.wait(keyboardText="az")


def controller_onscreen_keyboard(scene):
    failures = []

    def verify(label, test):
        try:
            test()
        except (AssertionError, subprocess.SubprocessError) as error:
            failures.append(f"{label} : {error_detail(error)}")

    def screen(name):
        image = scene.capture(name)
        text = command(scene.driver, "ocr", image, capture_output=True)
        (scene.folder / f"{name}.ocr.txt").write_text(text, encoding="utf-8")
        check("AZERTY" in text.upper(), "AZERTY absent des pixels de la fenêtre")

    def stays_open():
        observe_for(lambda: scene.fixture()["keyboardOpen"] == "true", 2, "Le clavier s’est refermé")

    def accessibility():
        nodes = scene.snapshot("02-apres-saisie-ax")
        visible(nodes, "AZERTY")
        for letter in ("a", "z"):
            check(any(node["role"] == "AXButton" and
                      any(label.lower() == letter for label in node["text"]) for node in nodes),
                  f"Touche {letter} absente de l’arbre AX")
        check(any(node["role"] == "AXTextField" and "az" in node["text"] for node in nodes),
              "Saisie az absente du champ de recherche")

    open_onscreen_keyboard(scene)
    verify("Ouverture après la connexion", lambda: scene.wait(controllerInHand="true", keyboardOpen="true"))
    verify("Présence à l’écran", lambda: screen("01-azerty"))
    verify("Maintien deux secondes sans lecture AX", stays_open)
    verify("Saisie par la manette", lambda: type_az(scene))
    verify("Accessibilité", accessibility)

    def close_and_reopen():
        scene.keys("cancel")
        scene.wait(keyboardOpen="false", searchOpen="true")
        scene.snapshot("03-retour-sans-clavier")
        scene.keys("cancel")
        scene.wait(searchOpen="false", textFieldFocused="false")
        scene.fixture("pads-diag-y")
        scene.wait(textFieldFocused="true", controllerInHand="true", keyboardOpen="true")

    verify("Retour puis ouverture par Y, manette déjà en main", close_and_reopen)
    verify("Maintien après Y", stays_open)
    verify("Présence après Y", lambda: screen("04-azerty-apres-y"))
    check(not failures, " ; ".join(failures))


def observe_for(condition, seconds, message):
    deadline = time.monotonic() + seconds
    while True:
        check(condition(), message)
        if time.monotonic() >= deadline:
            return
        time.sleep(0.08)


def return_trip(scene, destination, bundle, *, refuse=None):
    scene.fixture("pads-pro")
    scene.fixture("pads-settings")
    initial = scene.wait(route="settings(OortLibrary.SettingsSection.controllers)",
                         padCount="1", controllerInHand="true")
    pro = initial["padIDs"]
    check(pro.strip() and "|" not in pro and "number-Pro fictive" in initial,
          "Manette Pro fictive unique avec identifiant attendue")
    scene.keys("right")
    before = scene.wait(route=initial["route"], padCount="1", padIDs=pro,
                        settingsFocus="controllerCards-0", controllerFocus=pro)
    scene.snapshot("01-avant-sortie")

    def front_is(expected):
        return command(scene.driver, "frontmost", capture_output=True).strip() == expected

    scene.fixture(f"pads-return-{destination}")
    until(lambda: front_is(bundle), bool, f"Premier plan : {bundle}")
    scene.wait(controllerBackground="true")

    if refuse == "other-app":
        scene.fixture("pads-switch-browser")
        bundle = "com.apple.Safari"
        until(lambda: front_is(bundle), bool, "Safari ouvert sans passer par Oort")
        scene.wait(controllerBackground="false")
    if refuse == "disconnect":
        scene.fixture("pads-menu-down")
        scene.fixture("pads-remove-pro")
        observe_for(lambda: front_is(bundle), 1.3, "Un maintien a survécu au débranchement")
        return

    # A short press never recalls Oort; a held press does so only from the named destination.
    scene.fixture("pads-menu-tap")
    observe_for(lambda: front_is(bundle), 1.3, "Un appui court a changé le premier plan")
    scene.fixture("pads-menu-down")
    if refuse == "other-app":
        observe_for(lambda: front_is(bundle), 1.3, "Menu a repris la main depuis une autre app")
        scene.fixture("pads-menu-up")
    else:
        until(scene.ready, lambda result: result is True, "Retour de la fenêtre Oort")
        scene.fixture("pads-menu-up")
        scene.wait(route=before["route"], controllerFocus=before["controllerFocus"],
                   menuOpen=before["menuOpen"], controllerBackground="false")
        scene.snapshot("02-meme-focus-au-retour")


def controller_preview(scene):
    scene.fixture("pads-pro")
    scene.fixture("pads-preview")
    scene.wait(previewOrder="clavier-au-joueur-1")
    scene.keys("confirm")
    until(scene.fixture, lambda state: bool(state["playersFocus"]), "Écran Joueurs du jeu fictif")
    scene.keys("down")
    scene.wait(playersFocus="player(1)")
    visible(scene.snapshot("01-place-clavier"), "Le réglage clavier du jeu occupe cette place.")


def controller_bad_plan(scene):
    scene.fixture("pads-bad-plan")
    scene.fixture("pads-players")
    scene.wait(controllerFocus="players")
    scene.keys("confirm")
    until(scene.fixture, lambda state: bool(state["playersFocus"]), "Écran Joueurs avec plan illisible")
    visible(scene.snapshot("01-plan-illisible"), "Impossible de lire les réglages des joueurs", "Réessayer")
    scene.keys("confirm")
    visible(scene.snapshot("02-reessai-sans-ecriture"), "Impossible de lire les réglages des joueurs")
    plan = scene.home / "Library/Application Support/Oort NX Dev/players.json"
    check(plan.read_bytes() == b"{", "Le plan illisible doit rester intact")


CONTROLLERS = [
    ("01-cartes", controllers, "clavier"),
    ("02-identifier-et-ax", identify_controllers, "manette-injectee"),
    ("03-joueurs-et-focus", controller_focus, "manette-injectee"),
    ("04-grille", controller_grid, "clavier"),
    ("05-clavier-et-retour", controller_keyboard_player, "manette-injectee"),
    ("06-aide-clavier", controller_keys, "clavier"),
    ("07-clavier-ecran", controller_onscreen_keyboard, "manette-injectee"),
    ("08-apercu-joueurs", controller_preview, "clavier"),
    ("09-plan-illisible", controller_bad_plan, "clavier"),
    ("10-retour-finder", lambda scene: return_trip(scene, "finder", "com.apple.finder"), "manette-injectee"),
    ("11-retour-navigateur", lambda scene: return_trip(scene, "browser", "com.apple.Safari"), "manette-injectee"),
    ("12-refus-autre-app", lambda scene: return_trip(scene, "finder", "com.apple.finder", refuse="other-app"),
     "manette-injectee"),
    ("13-refus-debranchement", lambda scene: return_trip(scene, "browser", "com.apple.Safari", refuse="disconnect"),
     "manette-injectee"),
]


def keyboard_trace_scene(scene):
    scenario = scene.folder.name.split("-")[0]
    samples = []

    def observe(label, state=None):
        state = scene.fixture() if state is None else state
        samples.append({"phase": label, **state})

    scene.fixture("pads-azerty")
    scene.wait(keyboardLayout="AZERTY")
    observe("initial")
    try:
        if scenario in {"01", "02"}:
            scene.fixture("pads-search")
            scene.wait(textFieldFocused="true")
            observe("field before pad")
            observe("connection reply", scene.fixture("pads-pro"))
            if scenario == "01":
                try:
                    state = until(scene.fixture, lambda s: s["keyboardOpen"] == "true", "Ouverture initiale", seconds=2)
                    observe("initially open", state)
                except AssertionError:
                    observe("not observed open by the driver")
                scene.snapshot("01-screencapture-et-ax-immediats")
                observe("after early capture and AX")
        else:
            scene.fixture("pads-pro")
            observe("pad before field")
            if scenario == "03":
                scene.fixture("pads-diag-y")
            else:
                scene.drive("key", "find")
            scene.wait(textFieldFocused="true")
            observe("field focused")
            if scenario == "05":
                scene.fixture("pads-diag-right")
                observe("after pad takeover")
                scene.fixture("pads-diag-left")
        # Observe both stable and transient behavior without an AX request or capture.
        for sample in range(8):
            observe(f"before AX {sample + 1}")
        if scenario == "04":
            scene.drive("key", "a", "z")
        else:
            for button in ("a", "right", "a"):
                scene.fixture(f"pads-diag-{button}")
        observe("after typing, before AX")
        scene.snapshot("02-apres-saisie")
        observe("after AX")
    finally:
        (scene.folder / "chronologie.json").write_text(json.dumps(samples, indent=2) + "\n")


KEYBOARD_DIAGNOSTIC = [
    (name, keyboard_trace_scene, mode) for name, mode in [
        ("01-focus-puis-connexion-capture-immediate", "manette-injectee"),
        ("02-focus-puis-connexion-sans-ax", "manette-injectee"),
        ("03-bouton-y-ouvre-recherche", "manette-injectee"),
        ("04-cmd-f-et-frappe", "clavier"),
        ("05-cmd-f-puis-bouton-manette", "mixte"),
    ]
]


class AppUnavailable(RuntimeError):
    """The app did not reach the requested display mode."""


class FixtureUnavailable(AssertionError):
    """The isolated fixture did not acknowledge a request or lost its window."""


def fixture_environment(home):
    env = {
        "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": str(home), "CFFIXED_USER_HOME": str(home),
        "OORT_TRASH": str(home / "Corbeille"), "OORT_HEADLESS_INPUT": "1",
        "GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted",
    }
    if "TMPDIR" in os.environ:
        env["TMPDIR"] = os.environ["TMPDIR"]
    if sys.argv[1:] == ["manettes-diagnostic"]:
        env["OORT_KEYBOARD_DIAGNOSTIC"] = "1"
    return env


def fixture_folders(home):
    (home / "Corbeille").mkdir()
    (home / "Library/Preferences").mkdir(parents=True)


def fixture_pids(binary):
    rows = command("/bin/ps", "-axo", "pid=,comm=", capture_output=True).splitlines()
    fields = [row.strip().split(maxsplit=1) for row in rows]
    return {int(row[0]) for row in fields if len(row) == 2 and row[1] == str(binary)}


def stop_fixture(binary):
    for kind in (signal.SIGTERM, signal.SIGKILL):
        pids = fixture_pids(binary)
        if not pids:
            return
        for pid in pids:
            try:
                os.kill(pid, kind)
            except ProcessLookupError:
                continue
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            if not fixture_pids(binary):
                return
            time.sleep(0.10)
    raise AppUnavailable("La copie de séance ne s’est pas fermée")


def play(test, folder, mode, app, driver, account_home, foundation_temp, *, ax_variant=None):
    with tempfile.TemporaryDirectory(prefix="audit-probe-parcours-", dir=foundation_temp) as directory:
        home = Path(directory).resolve()
        fixture_folders(home)
        env = fixture_environment(home)
        if ax_variant is not None:
            env["OORT_AX_DIAGNOSTIC"] = ax_variant
        binary = app / "Contents/MacOS/Oort NX"
        with (folder / "app.log").open("w") as log, (folder / "app.stderr.log").open("w") as errors:
            env.update(OORT_PARCOURS_SANDBOX=SANDBOX, OORT_PARCOURS_ACCOUNT_HOME=str(account_home))
            options = [part for key, value in env.items() for part in ("--env", f"{key}={value}")]
            process = subprocess.Popen(["/usr/bin/open", "--stdout", log.name, "--stderr", errors.name,
                                        *options, app, "--args", "--parcours-launchservices"])
            scene = Scene(process, home, driver, binary, folder, mode)
            try:
                try:
                    until(scene.ready, lambda result: result is True, "Ouverture de la fenêtre Parcours", seconds=18)
                except AssertionError as error:
                    raise AppUnavailable(str(error)) from error
                return test(scene)
            except Exception:
                try:
                    scene.snapshot("99-echec")
                except Exception as error:
                    print(f"{folder.name}: capture d’échec indisponible : {error_detail(error)}", flush=True)
                raise
            finally:
                try:
                    stop_fixture(binary)
                finally:
                    if process.poll() is None:
                        process.terminate()
                        try:
                            process.wait(timeout=4)
                        except subprocess.TimeoutExpired:
                            process.kill()
                            process.wait(timeout=4)


def build(scratch, proof, *, manettes=False, diagnostic=False):
    sha = command("git", "-C", ROOT, "rev-parse", "HEAD", capture_output=True).strip()
    check(sha == os.environ["GITHUB_SHA"], "Le checkout n’est pas celui du run")
    tree_hash = command("git", "-C", ROOT, "rev-parse", "HEAD^{tree}", capture_output=True).strip()
    os_version = command("sw_vers", capture_output=True)
    (proof / "identite.txt").write_text(f"SHA={sha}\nArbre={tree_hash}\n{os_version}{platform.machine()}\n")
    driver = scratch / "parcours-driver"
    command("xcrun", "swiftc", HERE / "Driver.swift", "-o", driver, timeout=120)
    tree = scratch / "source"
    # Packaging's publication check needs the tracked-file inventory of a real checkout.
    command("git", "-C", ROOT, "worktree", "add", "--detach", tree, sha, timeout=120)
    prepare(tree, HERE / "Fixture.swift", manettes=manettes, keyboard_diagnostic=diagnostic)
    app = scratch / "Parcours.app"
    env = dict(os.environ, NX_BUILD_CONFIG="debug", NX_RELEASE="0", NX_DEV_COMMIT="", NX_DEV_TRIAL2="0",
               ARCANE_GOOGLE_CLIENT_ID="", ARCANE_GOOGLE_CLIENT_SECRET="", DM_NEXTENDO_CLIENT_ID="")
    with (proof / "build.log").open("w") as log:
        command("xcodebuild", "-version", stdout=log, stderr=subprocess.STDOUT)
        command("bash", "scripts/build_app.sh", app, cwd=tree, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=1200)
    command("plutil", "-replace", "CFBundleIdentifier", "-string", "org.example.oort.parcours-fixture",
            app / "Contents/Info.plist")
    command("plutil", "-insert", "NXLibraryBuildCommit", "-string", sha, app / "Contents/Info.plist")
    command("codesign", "--force", "--deep", "--sign", "-", app)
    command("codesign", "--verify", "--deep", "--strict", app)
    return app, driver


def error_detail(error):
    if isinstance(error, subprocess.CalledProcessError) and error.stderr:
        return error.stderr.strip()
    return str(error)


def report(proof, verdicts, manettes, diagnostic):
    title = "Diagnostic clavier — Mac GitHub" if diagnostic else "Manettes et Retour — Mac GitHub" if manettes else "Parcours — Mac GitHub"
    lines = [f"# {title}", "", "| Étape et entrée | Preuve | Verdict | Détail |", "|---|---|---|---|"]
    cards = []
    for folder, display, result, detail in verdicts:
        name = folder.name
        lines.append(f"| {name} | {display} | {result} | {detail.replace('|', '/').replace(chr(10), ' ')} |")
        images = []
        for image in sorted(folder.glob("*.png")):
            path = image.relative_to(proof).as_posix()
            images.append(f'<a href="{path}"><img loading="lazy" src="{path}" alt="{image.stem}"></a>')
        cards.append(f"<section><h2>{name} · {display} · {result}</h2><p>{html.escape(detail)}</p>{''.join(images)}</section>")
    limits = "Frappes macOS et lecture AX sans annonce VoiceOver ; profil, données et périphériques fictifs. "
    if manettes:
        limits += "Entrées injectées à la source ou au routeur, sorties demandées à la source factice. Aucun matériel ni moteur lancé."
        if diagnostic:
            limits += " « OK » indique une trace recueillie, pas un verdict sur la stabilité du clavier."
    else:
        limits += "Boutons manette injectés après la couche matérielle ; réponses Notifications, Drive et mise à jour fictives."
    lines.extend(["", limits, "", "Artefact : ouvrir `index.html` pour les captures. Journaux AX et états à côté des PNG."])
    markdown = "\n".join(lines) + "\n"
    (proof / "verdict.md").write_text(markdown, encoding="utf-8")
    with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a", encoding="utf-8") as summary:
        summary.write(markdown)
    (proof / "index.html").write_text(
        '<!doctype html><html lang="fr"><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
        f'<title>{title}</title><style>body{{font:16px system-ui;margin:2rem}}'
        'img{max-width:min(100%,360px);margin:0 1rem 1rem 0}section{margin:2rem 0}</style>'
        f'<h1>{title}</h1><p>{limits}</p><p><a href="verdict.md">Verdicts</a> · '
        f'<a href="runner.log">Journal</a> · <a href="identite.txt">Identité</a></p>{"".join(cards)}</html>',
        encoding="utf-8",
    )


def play_plan(plan, proof, app, driver, account_home, foundation_temp):
    display = "Vraie fenêtre"
    verdicts = [(proof / "fenetre" / name, display, "NON JOUÉ", "Le banc n’a pas démarré.") for name, _, _ in plan]
    for index, (_, test, mode) in enumerate(plan):
        folder = verdicts[index][0]
        folder.mkdir(parents=True)
        try:
            play(test, folder, mode, app, driver, account_home, foundation_temp)
            verdicts[index] = (folder, display, "AX SEUL" if test is accessibility else "OK", "")
        except Exception as error:
            detail = error_detail(error)
            print(f"{display} · {folder.name}: {detail}", flush=True)
            verdicts[index] = (folder, display, "ÉCHEC", detail)
            if index == 0 and isinstance(error, AppUnavailable):
                break
    return verdicts


def ax_marks(nodes, stage, background):
    text = {label for node in nodes for label in node["text"]}
    buttons = {label for node in nodes if node["role"] == "AXButton" for label in node["text"]}
    marks = {"fond_present": any(background in label for label in text)}
    if stage == "05":
        answers = ("Abandonner", "Continuer à modifier", "Enregistrer")
        action_nodes = [node for node in nodes if node["role"] == "AXButton"]
        marks.update(dialogue="Réglages non enregistrés" in text,
                     resume=any(label.startswith("Le clavier joue :") for label in text),
                     boutons=sorted(buttons.intersection(answers)),
                     actions={label: sum(label in node["text"] and "AXPress" in node["actions"]
                                         and node.get("enabled") is not False for node in action_nodes)
                              for label in answers},
                     focus=sorted({label for node in action_nodes if node.get("selected") or node.get("focused")
                                   for label in answers if label in node["text"]}))
    else:
        marks.update(azerty=any("AZERTY" in label for label in text),
                     touches=sorted({label.lower() for label in buttons} & {"a", "z"}),
                     recherche_az=any(node["role"] == "AXTextField" and "az" in node["text"] for node in nodes))
    return marks


def diagnostic_tree(scene, command, destination=None):
    try:
        data = scene.drive(command)
    except subprocess.CalledProcessError as error:
        if error_detail(error).startswith("Parcours window is foreground but AXWindows returned "):
            raise AssertionError(error_detail(error)) from error
        raise
    if destination is not None:
        destination.write_text(data, encoding="utf-8")
    try:
        return json.loads(data)
    except json.JSONDecodeError as error:
        raise AssertionError(f"Arbre AX illisible : {error.msg}") from error


def keyboard_state(state):
    return {key: state.get(key) for key in ("request", "uptime", "windowNumber", "searchOpen", "keyboardOpen",
                                            "textFieldFocused", "controllerInHand", "keyboardLayout",
                                            "keyboardText", "axClosures")}


def trace_typing(scene, opened, result):
    trace = result["saisie"] = [{"avant": keyboard_state(opened)}]

    def still_open(state):
        return (state["searchOpen"] == state["keyboardOpen"] == state["textFieldFocused"] == "true"
                and all(state[key] == opened[key] for key in ("windowNumber", "keyboardLayout", "axClosures")))

    def observe(key, state):
        trace.append({"entree": key, "apres": keyboard_state(state)})
        return still_open(state)

    scene.keys("confirm", "right", "confirm", observe=observe)
    final = scene.fixture()
    trace.append({"final": keyboard_state(final)})
    stayed_open = all(still_open(row["apres"]) for row in trace[1:-1]) and still_open(final)
    result["saisie_az"] = len(trace) == 5 and stayed_open and final["keyboardText"] == "az"
    if not stayed_open:
        result["saisie_interrompue"] = "La Recherche, le clavier ou le focus a changé pendant la saisie."


def sample_ax(scene, stage, result):
    if stage == "05":
        background = "Choix suivant pour Le clavier joue"
        draft_keyboard_player(scene)
        before = diagnostic_tree(scene, "tree")
        scene.keys("save")
        scene.wait(settingsDecision="true")
    else:
        background = "Îlot de papier"
        before = diagnostic_tree(scene, "tree")
        open_onscreen_keyboard(scene)
        scene.wait(controllerInHand="true", searchOpen="true", keyboardOpen="true",
                   textFieldFocused="true", keyboardLayout="AZERTY", keyboardText="")

    image = scene.capture("observation")
    opening = json.loads(image.with_suffix(".state.json").read_text(encoding="utf-8"))
    ax = diagnostic_tree(scene, "tree-diagnostic", scene.folder / "observation.ax-diagnostic.json")
    after = scene.fixture()
    background_witness = ax_marks(before, stage, background)["fond_present"]
    primary = ax_marks(ax["primary"], stage, background)
    result.update({
        "fond_temoin_avant": background_witness,
        "fond_masque": None,
        "arbre_principal": primary,
        "branches_alternatives": ax_marks(ax["trace"]["alternate"], stage, background),
        "arbre_principal_plafonne": ax["trace"]["capped"],
        "parents_ax_echantillonnes": ax["trace"]["sampled"],
    })
    if stage == "05":
        check(opening["settingsDecision"] == after["settingsDecision"] == "true"
              and opening["windowNumber"] == after["windowNumber"], "Dialogue fermé pendant la lecture AX")
        result["fond_masque"] = not primary["fond_present"] if background_witness else None
        scene.keys("cancel")
        returned = scene.wait(settingsDecision="false", controllerFocus="keyboardPlays",
                              keyboardPlays="withPlayerOne", keyboardDraft="ownPlayer")
        result["retour"] = {
            "focus": returned["controllerFocus"],
            "fond_present": ax_marks(diagnostic_tree(scene, "tree"), stage, background)["fond_present"],
        }
    else:
        result["etats_ax"] = [keyboard_state(state) for state in (opening, after)]
        for state in (opening, after):
            check(state["searchOpen"] == state["keyboardOpen"] == state["textFieldFocused"] == state["controllerInHand"] == "true"
                  and state["keyboardText"] == "" and state["keyboardLayout"] == "AZERTY"
                  and state["windowNumber"] == opening["windowNumber"] and state["axClosures"] == "0",
                  "État ouvert initial non conservé pendant la lecture AX")
        result["fond_masque"] = not primary["fond_present"] if background_witness else None
        trace_typing(scene, after, result)


def observe_ax(scene, stage):
    result = {}
    try:
        sample_ax(scene, stage, result)
    except FixtureUnavailable:
        raise
    except AssertionError as error:
        result["inconcluant"] = error_detail(error)
    return result


def ocr_witnesses(folder, driver, deadline):
    folder.mkdir()
    try:
        command(driver, "ocr-witnesses", capture_output=True)
    except subprocess.CalledProcessError as error:
        if error_detail(error) not in {"OCR witness bitmap unavailable", "OCR witness PNG unavailable"}:
            raise
        return {"erreur": error_detail(error)}
    outcomes = {}
    for name, expected in (("positif", "AZERTY"), ("negatif", "QWERTY")):
        if time.monotonic() >= deadline:
            break
        image = folder / f"{name}.png"
        with image.open("rb") as png:
            header = png.read(26)
        outcome = outcomes[name] = {
            # IHDR: 1100 × 732, 8-bit RGBA, like the archived runner captures.
            "format_run": header[16:26] == b"\x00\x00\x04\x4c\x00\x00\x02\xdc\x08\x06",
        }
        try:
            text = command(driver, "ocr", image, capture_output=True).strip()
        except subprocess.CalledProcessError as error:
            if not error_detail(error).startswith(("OCR read failed:", "OCR PNG decode failed",
                                                   "OCR decoded PNG has no CGImage", "OCR Vision failed",
                                                   "OCR Vision returned no results object")):
                raise
            outcome["erreur"] = error_detail(error)
        else:
            outcome.update(texte=text, attendu=expected in text.upper(),
                           faux_positif=name == "negatif" and "AZERTY" in text.upper())
    return outcomes


def ax_diagnostics(proof, verdicts, app, driver, account_home, foundation_temp, started):
    folder = proof / "diagnostic-ax"
    folder.mkdir()
    since = time.monotonic()
    deadline = min(since + 120, started + 24 * 60)
    observations = {}
    summary = {"observations_sans_verdict": observations}
    try:
        if not verdicts or verdicts[-1][2] == "NON JOUÉ":
            summary["arrete"] = "La séance stricte n’a pas atteint le dernier scénario."
            return
        witness = next(path for path, _, _, _ in verdicts if path.name.startswith("03-"))
        archive = witness / "05-action-de-retrait-unique.ax.json"
        if archive.is_file():
            nodes = json.loads(archive.read_text(encoding="utf-8"))
            summary["temoin_03_action_retrait"] = sum(
                "Retirer de la bibliothèque" in node["text"] and "AXPress" in node["actions"]
                and node.get("enabled") is not False for node in nodes
            )
        else:
            summary["temoin_03_action_retrait"] = None
        for stage, variant in (("05", "reference"), ("05", "decision-sibling"),
                               ("07", "reference"), ("07", "no-search-modal")):
            if time.monotonic() >= deadline:
                summary["arrete"] = "Budget de diagnostic atteint avant le prochain profil."
                break
            name = f"{stage}-{variant}"
            sample = folder / name
            sample.mkdir()
            ax_variant = "keyboard-reference" if name == "07-reference" else variant
            observations[name] = play(lambda scene: observe_ax(scene, stage), sample, "manette-injectee",
                                      app, driver, account_home, foundation_temp, ax_variant=ax_variant)
        if time.monotonic() < deadline:
            summary["temoins_ocr"] = ocr_witnesses(folder / "ocr", driver, deadline)
    except Exception as error:
        summary["arrete"] = error_detail(error)
        raise
    finally:
        summary["secondes"] = round(time.monotonic() - since, 1)
        (folder / "observations.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n",
                                                  encoding="utf-8")


def main():
    check(platform.system() == "Darwin" and os.environ.get("GITHUB_ACTIONS") == "true"
          and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted", "Ce test exige un Mac GitHub jetable")
    proof = Path(os.environ["RUNNER_TEMP"]).resolve() / "oort-parcours-proof"
    scratch = Path(tempfile.mkdtemp(prefix="oort-parcours-build-", dir=proof.parent)).resolve()
    diagnostic = sys.argv[1:] == ["manettes-diagnostic"]
    manettes = diagnostic or sys.argv[1:] == ["manettes"]
    if manettes:
        steps = KEYBOARD_DIAGNOSTIC if diagnostic else CONTROLLERS
    else:
        steps = [(step, test, mode) for step, test in STEPS
                 for mode in (["clavier"] if test in [depart, accessibility] else ["clavier", "manette-injectee"])]
    plan = [(f"{step}-{mode}", test, mode) for step, test, mode in steps]
    verdicts = []
    started = time.monotonic()
    built = None
    try:
        check(command("stat", "-f", "%Su", "/dev/console", capture_output=True).strip()
              == command("id", "-un", capture_output=True).strip(), "Pas de session graphique du compte runner")
        app, driver = build(scratch, proof, manettes=manettes, diagnostic=diagnostic)
        command(driver, "preflight")
        built = time.monotonic()
        foundation_temp = Path(command(driver, "temporary-root", capture_output=True).strip()).resolve(strict=True)
        check(foundation_temp.is_dir(), "Foundation n’a pas donné de dossier temporaire")
        account_home = Path.home().resolve()
        verdicts = play_plan(plan, proof, app, driver, account_home, foundation_temp)
    except Exception as error:
        print(error_detail(error), flush=True)
        if not verdicts:
            verdicts = [(proof / name, "Aucune", "NON JOUÉ", error_detail(error)) for name, _, _ in plan]
        raise
    finally:
        report(proof, verdicts, manettes, diagnostic)
        finished = time.monotonic()
        timing = f"Total: {finished - started:.1f} s\n"
        if built is not None:
            timing += f"Préparation du paquet: {built - started:.1f} s\nSéance: {finished - built:.1f} s\n"
        (proof / "duree.txt").write_text(timing, encoding="utf-8")
    if manettes and not diagnostic:
        ax_diagnostics(proof, verdicts, app, driver, account_home, foundation_temp, started)
    return int(any(status not in {"OK", "AX SEUL"} for _, _, status, _ in verdicts))


if __name__ == "__main__":
    raise SystemExit(main())
