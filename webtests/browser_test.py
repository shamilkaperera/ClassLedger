"""Uses the web app like a person would, in Chrome at iPhone size. Pictures go to /tmp/web."""
import functools, http.server, os, sys, pathlib, re, shutil, threading
from playwright.sync_api import sync_playwright, expect

WEB = pathlib.Path(__file__).parent.parent / "web"
OUT = pathlib.Path("/tmp/web"); shutil.rmtree(OUT, ignore_errors=True); OUT.mkdir()
class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=str(WEB)))
threading.Thread(target=server.serve_forever, daemon=True).start()
URL = f"http://localhost:{server.server_port}/"
PIN, count = "493817", 0
SAFARI = "webkit" in sys.argv  # Safari's engine. It has no stand-in for Face ID, so those steps are skipped.

def shot(page, name):
    global count; count += 1
    page.wait_for_timeout(350); page.screenshot(path=str(OUT / f"{count:02d}-{name}.png"))
def pin(page, code=PIN):
    for d in code: page.locator(f'[data-key="{d}"]').last.click()
def see(page, text): expect(page.get_by_text(text).last).to_be_visible(timeout=10_000)
def button(page, name): return page.get_by_role("button", name=name, exact=True).last

with sync_playwright() as p:
    browser = p.webkit.launch() if SAFARI else p.chromium.launch(executable_path=shutil.which("google-chrome"), args=["--no-sandbox"])
    phone = dict(viewport={"width": 393, "height": 800}, device_scale_factor=2, has_touch=True, is_mobile=True, accept_downloads=True,
                 user_agent="Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1")
    plain = browser.new_context(**phone); page = plain.new_page(); page.goto(URL)
    see(page, "Add to Home Screen"); shot(page, "install"); plain.close()

    context = browser.new_context(**phone)
    context.add_init_script("Object.defineProperty(navigator,'standalone',{value:true}); window.shared=[]; navigator.share=async d=>{window.shared.push(d)}; navigator.canShare=()=>false; Object.defineProperty(navigator,'clipboard',{value:{writeText:async t=>{window.copied=t}}});")
    page = context.new_page(); problems = []
    page.on("console", lambda m: problems.append(m.text) if m.type == "error" else None)
    page.on("pageerror", lambda e: problems.append(str(e)))
    requests = []; page.on("request", lambda r: requests.append(r.url))
    if not SAFARI:
        cdp = context.new_cdp_session(page); cdp.send("WebAuthn.enable")
        cdp.send("WebAuthn.addVirtualAuthenticator", {"options": {"protocol": "ctap2", "ctap2Version": "ctap2_1", "transport": "internal", "hasResidentKey": True, "hasUserVerification": True, "isUserVerified": True, "automaticPresenceSimulation": True, "hasPrf": True}})
    page.goto(URL); see(page, "Welcome to ClassLedger"); shot(page, "setup")
    pin(page, "123456"); see(page, "too easy"); pin(page); see(page, "same PIN again"); pin(page, "493818"); see(page, "didn't match")
    pin(page); see(page, "same PIN again"); pin(page); see(page, "Create your first batch"); shot(page, "first-open")

    button(page, "New batch").click(); page.get_by_label("Batch name").fill("2027 Theory"); page.get_by_label("Place name 1").fill("Panala")
    button(page, "Add place").click(); page.get_by_label("Place name 2").fill("Kuliyapitiya"); shot(page, "new-batch"); button(page, "Save").click()
    see(page, "No students yet")
    for name, place in [("Nimal Perera", "Panala"), ("Kasuni Silva", "Panala"), ("Ruwan <b>Fernando</b>", "Kuliyapitiya"), ("නිමාලි Jayawardena Mudiyanselage Dissanayake", "Panala")]:
        button(page, "Add student").click(); page.get_by_label("Full name").fill(name); page.get_by_label("Class place").last.select_option(label=place)
        if name.startswith("Nimal"): shot(page, "new-student")
        button(page, "Save").click(); see(page, name)
    see(page, "0 of 4 paid"); shot(page, "students")
    assert page.locator("b:text('Fernando')").count() == 0, "Names must never become HTML"

    button(page, "Mark Nimal Perera as paid").dblclick(); see(page, "Receipt code"); shot(page, "receipt")
    code = page.locator(".code b").inner_text(); assert re.fullmatch(r"[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}", code), code
    button(page, "Copy").click(); see(page, "Copied"); assert page.evaluate("copied") == code
    button(page, "Share").click(); assert page.evaluate("shared[0].text") == f"Payment received\nNimal Perera\n{page.evaluate('new Date().toLocaleString(`en`,{month:`long`,year:`numeric`})')}\nReceipt code: {code}"
    button(page, "Done").click(); see(page, "1 of 4 paid")
    button(page, "Mark Kasuni Silva as paid").click(); button(page, "Marked by mistake? Undo").click(); shot(page, "undo"); button(page, "Mark as unpaid").click(); see(page, "1 of 4 paid")

    page.get_by_label("Search by name").fill("kas"); expect(page.locator(".student")).to_have_count(1); page.get_by_label("Search by name").fill("")
    page.get_by_label("Batch", exact=True).select_option(label="2027 Theory"); page.get_by_label("Class place").select_option(label="Kuliyapitiya"); see(page, "0 of 1 paid"); shot(page, "filtered")
    page.locator("[data-open]").click(); see(page, "CL-0003"); button(page, "Edit").click(); page.get_by_label("Class place").last.select_option(label="Panala"); button(page, "Save").click()
    expect(page.locator("main .card").first).to_contain_text("Panala"); shot(page, "student"); page.go_back(); see(page, "No students found")
    button(page, "Batches").click(); see(page, "4 students"); shot(page, "batches")
    button(page, "Edit 2027 Theory").click(); button(page, "Delete batch").click(); button(page, "Delete").click(); see(page, "still has 4 students"); button(page, "OK").click(); button(page, "Cancel").click()

    button(page, "Payments").click(); see(page, code); shot(page, "payments"); button(page, "Unpaid").click(); expect(page.locator("main .student")).to_have_count(3)
    button(page, "Start new period").click(); shot(page, "new-period"); button(page, "Start").click(); button(page, "Students").click(); page.get_by_label("Class place").select_option(""); see(page, "0 of 4 paid")
    button(page, "Payments").click(); page.locator("#period").select_option(index=1); button(page, "Paid").click(); see(page, code)

    button(page, "Settings").click()
    if not SAFARI: expect(page.get_by_role("switch")).to_be_visible()
    shot(page, "settings")
    button(page, "Create backup").click(); page.get_by_label("Backup password").fill("correct horse"); page.get_by_label("Repeat the password").fill("correct horse"); button(page, "Create").click(); see(page, "Backup created and checked")
    with page.expect_download() as got: button(page, "Save the file").click()
    backup = OUT / got.value.suggested_filename; got.value.save_as(backup); assert backup.suffix == ".classledger" and b"Nimal" not in backup.read_bytes(); button(page, "Done").click()

    if not SAFARI: page.get_by_role("switch").click(); expect(page.get_by_role("switch")).to_have_attribute("aria-checked", "true", timeout=10_000)
    button(page, "Change PIN").click(); pin(page); see(page, "New PIN"); pin(page, "204865"); see(page, "same PIN again"); pin(page, "204865"); see(page, "PIN changed"); button(page, "OK").click()
    button(page, "Lock now").click(); see(page, "Enter your PIN"); assert "Nimal" not in page.content(); shot(page, "locked")
    pin(page, "204865") if SAFARI else button(page, "Use Face ID").click()
    see(page, "0 of 4 paid")

    # Without internet, after a full restart.
    page.evaluate("navigator.serviceWorker.ready.then(()=>1)"); context.set_offline(True); server.shutdown(); page.reload()
    if SAFARI: see(page, "Enter your PIN"); pin(page, "204865")
    see(page, "0 of 4 paid"); shot(page, "offline-after-face"); assert not [r for r in requests if not r.startswith((URL, "data:", "blob:"))], "No outside requests"
    saved = page.evaluate("new Promise(r=>{const q=indexedDB.open('ClassLedger');q.onsuccess=()=>{const g=q.result.transaction('vault').objectStore('vault').get('main');g.onsuccess=()=>r(new TextDecoder('latin1').decode(g.result.box.data))}})")
    assert "Nimal" not in saved and len(saved) > 500, "Records must be encrypted where they are stored"

    if not SAFARI: button(page, "Settings").click(); page.get_by_role("switch").click(); expect(page.get_by_role("switch")).to_have_attribute("aria-checked", "false")
    page.reload(); see(page, "Enter your PIN")
    pin(page, PIN); see(page, "Wrong PIN")
    for _ in range(4): pin(page, "000001"); page.wait_for_timeout(100); expect(page.locator(".dots .on")).to_have_count(0, timeout=10_000)
    see(page, "Wait"); shot(page, "waiting"); page.reload(); see(page, "Wait"); page.wait_for_timeout(31_000); pin(page, "204865"); see(page, "0 of 4 paid")

    button(page, "Mark Kasuni Silva as paid").click(); button(page, "Done").click()
    button(page, "Settings").click(); page.locator("#file").set_input_files(str(backup)); page.get_by_label("Backup password").fill("wrong horse"); button(page, "Open backup").click(); see(page, "password is wrong"); button(page, "OK").click()
    page.get_by_label("Backup password").fill("correct horse"); button(page, "Open backup").click(); see(page, "In this backup"); shot(page, "restore"); button(page, "Restore").click(); button(page, "Replace").click(); pin(page, "204865"); see(page, "Backup restored"); button(page, "OK").click()
    button(page, "Students").click(); see(page, "0 of 4 paid")

    # Two open windows must not overwrite each other.
    other = context.new_page(); other.goto(URL); see(other, "Enter your PIN"); pin(other, "204865"); see(other, "0 of 4 paid"); button(other, "Mark Kasuni Silva as paid").click(); see(other, "Receipt code")
    button(page, "Mark Nimal Perera as paid").click(); see(page, "Enter your PIN"); pin(page, "204865"); see(page, "1 of 4 paid"); other.close()

    page.emulate_media(color_scheme="dark"); shot(page, "dark-students"); button(page, "Show receipt for Kasuni Silva").click(); shot(page, "dark-receipt"); button(page, "Done").click()
    page.set_viewport_size({"width": 320, "height": 568}); shot(page, "small-phone"); assert page.evaluate("document.documentElement.scrollWidth") <= 320
    # The app has no inline styles. In WebKit this message comes from the screenshot tool adding its own.
    if SAFARI: problems = [m for m in problems if not m.startswith("Refused to apply a stylesheet")]
    noise = [m for m in problems if "ERR_INTERNET_DISCONNECTED" not in m and "Failed to update a ServiceWorker" not in m]
    assert not noise, noise
    browser.close()
print("Everything passed")
