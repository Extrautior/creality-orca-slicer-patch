"""Load the Creality device page in the distribution's WebKitGTK with a fake printer.

Uses the setting names and page scripts found in the patched PrinterWebView.cpp. Runs twice: with WebKit's
defaults, to show what they block, and with the settings the patch turns on.
"""
import argparse
import base64
import hashlib
import http.server
import json
from pathlib import Path
import re
import socketserver
import threading
import urllib.parse

import gi
gi.require_version('Gtk', '3.0')
gi.require_version('WebKit2', '4.1')
from gi.repository import GLib, Gtk, WebKit2

p = argparse.ArgumentParser()
p.add_argument('--source', type=Path, required=True)
p.add_argument('--resources', type=Path, required=True)
p.add_argument('--screenshot', type=Path)
a = p.parse_args()
cpp = (a.source / 'src/slic3r/GUI/PrinterWebView.cpp').read_text(encoding='utf-8')
body = cpp[cpp.index('static void enable_creality_page_features('):]
settings_names = re.findall(r'"([a-z-]+)"', body[:body.index('})')])
assert 'enable-webrtc' in settings_names, settings_names
page_scripts = cpp[cpp.index('void PrinterWebView::configure_page_scripts()'):]
alias = ''.join(re.findall(r'"((?:[^"\\]|\\.)*)"', re.search(r'AddUserScript\(("if \(window\.chrome[\s\S]*?)\);', page_scripts).group(1)))
bridge = re.search(r'AddUserScript\(R"JS\(([\s\S]*?)\)JS"\)', page_scripts).group(1)

# The printer: no CORS headers, like the real one, and the port 9999 WebSocket the page reads its state from.
class Info(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        data = json.dumps({'model': 'F018', 'mac': 'AABBCCDDEEFF'}).encode()
        self.send_response(200)
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    def log_message(self, *args):
        pass

sockets = []
class Socket(socketserver.BaseRequestHandler):
    def handle(self):
        request = b''
        while b'\r\n\r\n' not in request:
            chunk = self.request.recv(4096)
            if not chunk:
                return
            request += chunk
        key = re.search(rb'Sec-WebSocket-Key: *(\S+)', request, re.I)
        if not key:
            return
        accept = base64.b64encode(hashlib.sha1(key.group(1) + b'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest())
        self.request.sendall(b'HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n'
                             b'Sec-WebSocket-Accept: ' + accept + b'\r\n\r\n')
        sockets.append(1)
        while self.request.recv(4096):
            pass

socketserver.ThreadingTCPServer.allow_reuse_address = True
socketserver.ThreadingTCPServer.daemon_threads = True
http_server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Info)
ws_server = socketserver.ThreadingTCPServer(('127.0.0.1', 9999), Socket)
for server in (http_server, ws_server):
    threading.Thread(target=server.serve_forever, daemon=True).start()

PROBE = '''
const result = {rtc: typeof RTCPeerConnection, text: document.body.innerText.slice(0, 400), url: location.href.slice(-80),
                body: document.body.innerHTML.slice(0, 600), errors: window.__errors,
                nodes: document.querySelectorAll("body *").length, wx: typeof (window.wx && window.wx.postMessage)};
try { result.http = (await (await fetch("http://127.0.0.1:PORT/info")).json()).model; } catch (e) { result.http = String(e); }
try {
    const pc = new RTCPeerConnection();
    pc.addTransceiver("video", {direction: "recvonly"});
    result.offer = /m=video/.test((await pc.createOffer()).sdp);
    pc.close();
} catch (e) { result.offer = String(e); }
return JSON.stringify(result);
'''.replace('PORT', str(http_server.server_port))

def run(enable):
    manager = WebKit2.UserContentManager()
    messages, errors, out = [], [], {}
    manager.connect('script-message-received::wx', lambda m, r: messages.append(r.get_js_value().to_string()))
    manager.register_script_message_handler('wx')
    capture = 'window.__errors=[];addEventListener("error",e=>__errors.push(String(e.message)));'
    for script in (capture, alias, bridge):
        manager.add_script(WebKit2.UserScript(script, WebKit2.UserContentInjectedFrames.ALL_FRAMES,
                                              WebKit2.UserScriptInjectionTime.START, None, None))
    view = WebKit2.WebView.new_with_user_content_manager(manager)
    if enable:
        for name in settings_names:
            assert view.get_settings().find_property(name), 'WebKitGTK has no setting ' + name
            view.get_settings().set_property(name, True)
    window = Gtk.Window()
    window.set_default_size(1280, 800)
    window.add(view)
    window.show_all()
    loop = GLib.MainLoop()

    def command(name, data):
        text = urllib.parse.quote(json.dumps({'command': name, 'data': data}), safe='')
        view.evaluate_javascript(f"window.handleStudioCmd('{text}');", -1, None, None, None, None)
    def loaded(v, event):
        if event != WebKit2.LoadEvent.FINISHED:
            return
        device = {'address': '127.0.0.1', 'mac': 'AABBCCDDEEFF', 'model': 'F018', 'name': 'Creality Hi-EEFF',
                  'type': 3, 'connectType': 3, 'oldPrinter': False, 'moonrakerPort': 0, 'fluiddPort': 0,
                  'mainsailPort': 0, 'deviceType': 0, 'online': True, 'video': True, 'webrtcSupport': 1, 'data': {}}
        command('init_device', {'groups': [{'group': 'Current Printer', 'list': [device]}],
                                'current_device': {'mac': device['mac']}, 'mergeState': False})
        command('set_current_device', {'device_id': device['mac']})
        command('forward_device_detail', {'ip': device['address'], 'name': device['name']})
        GLib.timeout_add_seconds(8, probe)
    def probe():
        view.call_async_javascript_function(PROBE, -1, None, None, None, None, probed)
        return False
    def probed(v, res):
        try:
            out.update(json.loads(v.call_async_javascript_function_finish(res).to_string()))
        except GLib.Error as e:
            out['error'] = str(e)
        v.get_snapshot(WebKit2.SnapshotRegion.VISIBLE, WebKit2.SnapshotOptions.NONE, None, shot)
    def shot(v, res):
        surface = v.get_snapshot_finish(res)
        if enable and a.screenshot:
            surface.write_to_png(str(a.screenshot))
        loop.quit()
    view.connect('load-changed', loaded)
    view.connect('load-failed', lambda v, event, uri, error: out.update(load_failed=error.message) or False)
    GLib.timeout_add_seconds(25, lambda: (out.setdefault('error', 'timeout'), loop.quit()))
    before = len(sockets)
    view.load_uri('file://' + urllib.parse.quote(str((a.resources / 'web/deviceMgr/index.html').resolve()))
                  + '?version=2.5.4&port=0&os=Linux&customized=0')
    loop.run()
    window.destroy()
    out['messages'] = messages
    out['sockets'] = len(sockets) - before
    return out

default = run(False)
print('WebKit defaults:', json.dumps(default)[:1500])
patched = run(True)
print('With the patch: ', json.dumps(patched)[:3000])
# WebRTC is already on by default in newer versions, requests from local pages are not.
assert default.get('http') != 'F018', 'the settings are no longer needed'
assert patched['wx'] == 'function' and patched['nodes'] > 50, 'the device page did not render'
assert any('command' in m for m in patched['messages']), 'the page cannot talk to OrcaSlicer'
assert patched['http'] == 'F018', 'the page cannot reach the printer over HTTP'
assert patched['offer'] is True, 'WebRTC cannot create a camera offer'
assert patched['sockets'] > 0, 'the page did not open the printer WebSocket'
print('PASS: device page renders in WebKitGTK, talks to OrcaSlicer and the printer, and WebRTC works.')
