"""Play the eight Parcours scenes and keep a verdict even when one fails."""

from datetime import datetime
import html
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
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
    def __init__(self, process, home, driver, binary, folder, mode, headless):
        self.process, self.home, self.driver = process, home, driver
        self.binary, self.folder, self.mode = binary, folder, mode
        self.headless = headless
        self.serial = 0

    def drive(self, name, *args):
        return command(self.driver, name, str(self.process.pid), *args,
                       env=dict(os.environ, OORT_PARCOURS_BINARY=str(self.binary)), capture_output=True)

    def ready(self):
        if self.headless:
            if self.process.poll() is not None:
                raise AppUnavailable(f"Le harnais hors écran s’est arrêté (code {self.process.returncode})")
            return (self.home / "offscreen-ready").is_file()
        try:
            self.drive("ready")
            return True
        except subprocess.CalledProcessError as error:
            if self.process.poll() is not None:
                raise AppUnavailable(f"L’app de séance s’est arrêtée (code {self.process.returncode})") from error
            return error.stderr.strip() or "Fenêtre pas encore disponible"

    def fixture(self, scenario="read"):
        self.serial += 1
        request = self.home / "request.next"
        request.write_text(f"{self.serial} {scenario}", encoding="utf-8")
        request.replace(self.home / "request")

        def response():
            path = self.home / "state.json"
            return json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {}

        state = until(response, lambda value: value.get("request") == str(self.serial), f"Réponse à {scenario}")
        if scenario != "read":
            print(f"{self.folder.name}: fixture {scenario}", flush=True)
        return state

    def wait(self, **expected):
        return until(self.fixture, lambda state: all(state[key] == value for key, value in expected.items()),
                     f"État attendu : {expected}")

    def keys(self, *keys):
        print(f"{self.folder.name}: {self.mode} {' '.join(keys)}", flush=True)
        if self.headless or self.mode == "manette-injectee":
            for key in keys:
                self.fixture(f"key-{key}" if self.headless and self.mode == "clavier" else key)
                time.sleep(0.08)
        else:
            self.drive("key", *keys)

    def seek(self, key, value, direction="down", count=24):
        for _ in range(count):
            if self.fixture()[key] == value:
                return
            self.keys(direction)
        self.wait(**{key: value})

    def snapshot(self, name):
        image = self.folder / f"{name}.png"
        if self.headless:
            state = self.fixture("capture")
            shutil.copyfile(self.home / "offscreen.png", image)
            ax = (self.home / "offscreen.ax.json").read_text(encoding="utf-8")
        else:
            self.drive("ready")
            state = self.fixture()
            window_id = state["windowNumber"]
            check(int(window_id) > 0, "La fenêtre Parcours n’a pas de numéro de capture")
            command("/usr/sbin/screencapture", "-x", "-o", "-l", window_id, image)
            ax = self.drive("tree")
        check(image.stat().st_size > 1024, "Capture de fenêtre vide")
        (self.folder / f"{name}.ax.json").write_text(ax, encoding="utf-8")
        (self.folder / f"{name}.state.json").write_text(
            json.dumps(state, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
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
    scene.wait(resultRow="0", refreshRequests="0")
    scene.snapshot("01-premiere-ligne")
    scene.keys("confirm")
    scene.wait(resultRow="0", refreshRequests="0")
    scene.keys("down")
    scene.wait(resultRow="1")
    scene.snapshot("02-fiche-illisible")
    scene.keys("down", "confirm")
    scene.wait(resultRow="2", refreshRequests="0")
    scene.snapshot("03-sans-action")
    scene.keys("up", "confirm")
    scene.wait(notice="Reprise fictive demandée", refreshRequests="1")
    scene.snapshot("04-reprise-unique")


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
    scene.fixture("e17")
    scene.wait(noticeFocus="retry")
    scene.keys("confirm")
    until(scene.fixture, lambda state: "permissions" in state["route"], "Page Autorisations")
    ax = scene.snapshot("01-autorisations")
    visible(ax, "Notifications", "À demander")
    action(ax, "Autoriser")
    for _ in range(4):
        if scene.fixture()["route"] == "library":
            break
        scene.keys("cancel")
    scene.wait(route="library")
    scene.fixture("result")
    ax = scene.snapshot("02-bilan")
    visible(ax, "Jardin solaire", "Îlot de papier", "Fiche cloud illisible", "Port de minuit", "Fichiers ambigus")
    action(ax, "Actualiser")
    scene.keys("cancel")
    scene.wait(notice="")
    scene.fixture("removal")
    open_removal(scene)
    ax = scene.snapshot("03-retrait")
    visible(ax, "La fiche du jeu et ses réglages", "Ta copie cloud et tes sauvegardes")
    action(ax, "Annuler")
    action(ax, "Retirer de la bibliothèque")
    scene.keys("cancel", "cancel", "cancel")
    scene.wait(route="library")
    scene.fixture("update")
    scroll_notes(scene)
    ax = scene.snapshot("04-mise-a-jour")
    visible(ax, "FIN DES NOTES DE LA SÉANCE", "Mettre à jour")
    action(ax, "Plus tard")
    scene.keys("cancel")
    scene.wait(updateOffered="false")
    scene.fixture("recovery")
    ax = scene.snapshot("05-recuperation")
    visible(ax, "Drive", "ouvre le journal")
    action(ax, "Réessayer")
    scene.keys("cancel")
    scene.wait(notice="")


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


class AppUnavailable(RuntimeError):
    """The app did not reach the requested display mode."""


def fixture_environment(home):
    env = {
        "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": str(home), "CFFIXED_USER_HOME": str(home),
        "OORT_TRASH": str(home / "Corbeille"), "OORT_HEADLESS_INPUT": "1",
        "GITHUB_ACTIONS": "true", "RUNNER_ENVIRONMENT": "github-hosted",
    }
    if "TMPDIR" in os.environ:
        env["TMPDIR"] = os.environ["TMPDIR"]
    return env


def fixture_folders(home):
    (home / "Corbeille").mkdir()
    (home / "Library/Preferences").mkdir(parents=True)


def play(test, folder, mode, app, driver, account_home, foundation_temp, headless=False):
    with tempfile.TemporaryDirectory(prefix="audit-probe-parcours-", dir=foundation_temp) as directory:
        home = Path(directory).resolve()
        fixture_folders(home)
        env = fixture_environment(home)
        binary = app / "Contents/MacOS/Oort NX"
        with (folder / "app.log").open("w") as log:
            flags = ["--parcours-headless"] if headless else []
            process = subprocess.Popen(
                ["/usr/bin/sandbox-exec", "-D", f"ACCOUNT_HOME={account_home}", "-D", f"PACKAGE={app}",
                 "-D", f"FIXTURE={home}", "-p", SANDBOX, binary, *flags],
                env=env, stdout=log, stderr=subprocess.STDOUT,
            )
            scene = Scene(process, home, driver, binary, folder, mode, headless)
            try:
                try:
                    display = "Montage hors écran" if headless else "Ouverture de la fenêtre Parcours"
                    until(scene.ready, lambda result: result is True, display, seconds=18)
                except AssertionError as error:
                    raise AppUnavailable(str(error)) from error
                test(scene)
            except Exception:
                try:
                    scene.snapshot("99-echec")
                except Exception as error:
                    print(f"{folder.name}: capture d’échec indisponible : {error_detail(error)}", flush=True)
                raise
            finally:
                if process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=4)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait(timeout=4)


def build(scratch, proof, headless_only):
    sha = command("git", "-C", ROOT, "rev-parse", "HEAD", capture_output=True).strip()
    check(sha == os.environ["GITHUB_SHA"], "Le checkout n’est pas celui du run")
    tree_hash = command("git", "-C", ROOT, "rev-parse", "HEAD^{tree}", capture_output=True).strip()
    os_version = command("sw_vers", capture_output=True)
    (proof / "identite.txt").write_text(f"SHA={sha}\nArbre={tree_hash}\n{os_version}{platform.machine()}\n")
    driver = scratch / "parcours-driver"
    command("xcrun", "swiftc", HERE / "Driver.swift", "-o", driver, timeout=120)
    if not headless_only:
        command(driver, "preflight")
    tree = scratch / "source"
    # Packaging's publication check needs the tracked-file inventory of a real checkout.
    command("git", "-C", ROOT, "worktree", "add", "--detach", tree, sha, timeout=120)
    prepare(tree, HERE / "Fixture.swift")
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


def diagnostic(mode, proof, app, driver, account_home, foundation_temp):
    binary = app / "Contents/MacOS/Oort NX"
    started = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    epoch = time.time()
    with tempfile.TemporaryDirectory(prefix="audit-probe-parcours-", dir=foundation_temp) as directory:
        home = Path(directory).resolve()
        fixture_folders(home)
        env = fixture_environment(home)
        driver_env = dict(os.environ, OORT_PARCOURS_BINARY=str(binary))
        with (proof / "observations.log").open("w") as log, (proof / "app.stdout.log").open("w") as out, (
            proof / "app.stderr.log"
        ).open("w") as err:
            def observe(*args, environment=None):
                print(f"\n== {list(map(str, args))} ==", file=log, flush=True)
                try:
                    result = subprocess.run(args, timeout=20, stdout=log, stderr=subprocess.STDOUT, env=environment)
                    print(f"exit={result.returncode}", file=log, flush=True)
                except subprocess.TimeoutExpired:
                    print("timeout", file=log, flush=True)

            observe("/usr/bin/codesign", "-dv", "--verbose=4", app)
            observe("/usr/bin/xattr", "-l", app)
            observe("/usr/sbin/spctl", "--status")
            if mode == "direct":
                launch = ["/usr/bin/sandbox-exec", "-D", f"ACCOUNT_HOME={account_home}", "-D", f"PACKAGE={app}",
                          "-D", f"FIXTURE={home}", "-p", SANDBOX, binary]
                process = subprocess.Popen(launch, env=env, stdout=out, stderr=err)
            else:
                options = []
                env.update(OORT_PARCOURS_SANDBOX=SANDBOX, OORT_PARCOURS_ACCOUNT_HOME=str(account_home))
                for key, value in env.items():
                    options.extend(["--env", f"{key}={value}"])
                launch = ["/usr/bin/open", "--stdout", out.name, "--stderr", err.name, *options, app,
                          "--args", "--parcours-launchservices"]
                process = subprocess.Popen(launch, stdout=log, stderr=subprocess.STDOUT)
            try:
                for sample, delay in enumerate((2, 6, 10), start=1):
                    time.sleep(delay)
                    print(f"\n== {mode}, observation {sample}, process launch status {process.poll()} ==",
                          file=log, flush=True)
                    observe("/bin/ps", "-axo", "pid,ppid,stat,comm")
                    observe("/usr/bin/lsappinfo", "list")
                    observe(driver, "diagnostic", environment=driver_env)
                    observe("/usr/sbin/screencapture", "-x", "-t", "png", proof / f"ecran-{sample}.png")
            finally:
                pids = subprocess.run(["/bin/ps", "-axo", "pid=,comm="], text=True,
                                      capture_output=True, check=True, timeout=10).stdout.splitlines()
                for line in pids:
                    fields = line.strip().split(maxsplit=1)
                    if len(fields) == 2 and fields[1] == str(binary):
                        try:
                            os.kill(int(fields[0]), 15)
                        except ProcessLookupError:
                            pass
                if process.poll() is None:
                    process.terminate()
                process.wait(timeout=10)
            observe("/usr/bin/log", "show", "--start", started, "--style", "compact", "--info", "--predicate",
                    'process == "Oort NX" OR ((process == "syspolicyd" OR process == "tccd" OR process == "lsd") '
                    'AND eventMessage CONTAINS[c] "parcours")')
        reports = list((account_home / "Library/Logs/DiagnosticReports").glob("Oort NX*"))
        for path in reports:
            if path.is_file() and path.stat().st_mtime >= epoch:
                shutil.copyfile(path, proof / path.name)


def error_detail(error):
    if isinstance(error, subprocess.CalledProcessError) and error.stderr:
        return error.stderr.strip()
    return str(error)


def report(proof, verdicts):
    lines = ["# Parcours — Mac GitHub", "", "| Étape et entrée | Preuve | Verdict | Détail |", "|---|---|---|---|"]
    cards = []
    for folder, display, result, detail in verdicts:
        name = folder.name
        lines.append(f"| {name} | {display} | {result} | {detail.replace('|', '/').replace(chr(10), ' ')} |")
        images = []
        for image in sorted(folder.glob("*.png")):
            path = image.relative_to(proof).as_posix()
            images.append(f'<a href="{path}"><img loading="lazy" src="{path}" alt="{image.stem}"></a>')
        cards.append(f"<section><h2>{name} · {display} · {result}</h2><p>{html.escape(detail)}</p>{''.join(images)}</section>")
    limits = ("Vraie fenêtre : frappes macOS. Substitut : mêmes vues et gestionnaires clavier, "
              "événements injectés dans le harnais ; pas de frappe traversant macOS ni de focus de fenêtre. "
              "Dans les deux cas, manette injectée après la couche matérielle, aucune annonce VoiceOver entendue. "
              "Profil, fichiers, réponses Notifications, Drive et mise à jour fictifs.")
    lines.extend(["", limits, "", "Artefact : ouvrir `index.html` pour les captures. Journaux AX et états à côté des PNG."])
    markdown = "\n".join(lines) + "\n"
    (proof / "verdict.md").write_text(markdown, encoding="utf-8")
    with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a", encoding="utf-8") as summary:
        summary.write(markdown)
    (proof / "index.html").write_text(
        '<!doctype html><html lang="fr"><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
        '<title>Parcours — Mac GitHub</title><style>body{font:16px system-ui;margin:2rem}'
        'img{max-width:min(100%,360px);margin:0 1rem 1rem 0}section{margin:2rem 0}</style>'
        f'<h1>Parcours — Mac GitHub</h1><p>{limits}</p><p><a href="verdict.md">Verdicts</a> · '
        f'<a href="runner.log">Journal</a> · <a href="identite.txt">Identité</a></p>{"".join(cards)}</html>',
        encoding="utf-8",
    )


def play_plan(plan, proof, app, driver, account_home, foundation_temp, *, headless):
    display = "Substitut hors écran" if headless else "Vraie fenêtre"
    base = proof / ("hors-ecran" if headless else "fenetre")
    verdicts = [(base / name, display, "NON JOUÉ", "Le banc n’a pas démarré.") for name, _, _ in plan]
    unavailable = False
    for index, (_, test, mode) in enumerate(plan):
        folder = verdicts[index][0]
        folder.mkdir(parents=True)
        try:
            play(test, folder, mode, app, driver, account_home, foundation_temp, headless=headless)
            verdicts[index] = (folder, display, "AX SEUL" if test is accessibility else "OK", "")
        except Exception as error:
            detail = error_detail(error)
            print(f"{display} · {folder.name}: {detail}", flush=True)
            verdicts[index] = (folder, display, "ÉCHEC", detail)
            if isinstance(error, AppUnavailable):
                unavailable = True
                if index == 0:
                    break
    return verdicts, unavailable


def main():
    check(platform.system() == "Darwin" and os.environ.get("GITHUB_ACTIONS") == "true"
          and os.environ.get("RUNNER_ENVIRONMENT") == "github-hosted", "Ce test exige un Mac GitHub jetable")
    proof = Path(os.environ["RUNNER_TEMP"]).resolve() / "oort-parcours-proof"
    scratch = Path(tempfile.mkdtemp(prefix="oort-parcours-build-", dir=proof.parent)).resolve()
    plan = [(f"{step}-{mode}", test, mode) for step, test in STEPS
            for mode in (["clavier"] if test in [depart, accessibility] else ["clavier", "manette-injectee"])]
    diagnostic_mode = os.environ.get("PARCOURS_DIAGNOSTIC")
    headless = os.environ.get("PARCOURS_OFFSCREEN") == "1"
    verdicts = []
    try:
        if not headless:
            check(command("stat", "-f", "%Su", "/dev/console", capture_output=True).strip()
                  == command("id", "-un", capture_output=True).strip(), "Pas de session graphique du compte runner")
        app, driver = build(scratch, proof, headless)
        foundation_temp = Path(command(driver, "temporary-root", capture_output=True).strip()).resolve(strict=True)
        check(foundation_temp.is_dir(), "Foundation n’a pas donné de dossier temporaire")
        account_home = Path.home().resolve()
        if diagnostic_mode in {"direct", "launchservices"}:
            diagnostic(diagnostic_mode, proof, app, driver, account_home, foundation_temp)
            return 0
        verdicts, unavailable = play_plan(plan, proof, app, driver, account_home, foundation_temp, headless=headless)
        accepted = verdicts
        if unavailable and not headless:
            accepted, _ = play_plan(plan, proof, app, driver, account_home, foundation_temp, headless=True)
            verdicts.extend(accepted)
    except Exception as error:
        print(error_detail(error), flush=True)
        if not diagnostic_mode and not verdicts:
            verdicts = [(proof / name, "Aucune", "NON JOUÉ", error_detail(error)) for name, _, _ in plan]
        raise
    finally:
        if not diagnostic_mode:
            report(proof, verdicts)
    return int(any(status not in {"OK", "AX SEUL"} for _, _, status, _ in accepted))


if __name__ == "__main__":
    raise SystemExit(main())
