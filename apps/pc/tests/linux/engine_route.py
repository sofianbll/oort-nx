"""Drive the installed Tauri window through WebKitGTK's WebDriver on the proof's virtual display."""
import base64
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


def request(method, path, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = Request("http://127.0.0.1:4644" + path, data=data, method=method, headers={"Content-Type": "application/json"})
    try:
        with urlopen(req, timeout=40) as response:
            return json.load(response)["value"]
    except HTTPError as error:
        raise RuntimeError(error.read().decode()) from error


def run(app, bank, output):
    driver = subprocess.Popen(["WebKitWebDriver", "--port=4644"], env={**os.environ, "TAURI_WEBVIEW_AUTOMATION": "true"})
    session = None
    try:
        for _ in range(50):
            try:
                if request("GET", "/status")["ready"]:
                    break
            except URLError:
                pass
            time.sleep(0.1)
        else:
            raise RuntimeError("WebKitWebDriver did not become ready")
        options = {"webkitgtk:browserOptions": {"binary": app}}
        session = "/session/" + request("POST", "/session", {"capabilities": {"alwaysMatch": options}})["sessionId"]
        request("POST", session + "/window/rect", {"width": 1440, "height": 900})

        def execute(script, *args, asynchronous=False):
            return request("POST", session + "/execute/" + ("async" if asynchronous else "sync"),
                           {"script": script, "args": args})

        for _ in range(100):
            if execute("return document.documentElement.dataset.ready === '1'"):
                break
            time.sleep(0.1)
        else:
            raise RuntimeError("The installed Oort window did not finish starting")
        source = Path(__file__).resolve().parents[1].joinpath("engine-route.js").read_text()
        execute(source + "\nwindow.engineSteps = engineRoute(arguments[0]);", json.loads(bank.read_text())["engine"])
        while True:
            step = execute("const done = arguments[0]; window.engineSteps.next().then(done, e => done({error:String(e)}));",
                           asynchronous=True)
            if "error" in step:
                raise RuntimeError(step["error"])
            if step["done"]:
                break
            png = base64.b64decode(request("GET", session + "/screenshot"), validate=True)
            assert png.startswith(b"\x89PNG\r\n\x1a\n"), "WebKitGTK screenshot"
            (output / (step["value"] + ".png")).write_bytes(png)
            print("ok", step["value"], flush=True)
    finally:
        try:
            if session:
                request("DELETE", session)
        finally:
            driver.terminate()
            driver.wait(timeout=10)


if __name__ == "__main__":
    run(sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3]))
