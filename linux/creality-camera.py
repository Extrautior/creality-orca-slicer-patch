#!/usr/bin/env python3
"""Creality camera helper for OrcaSlicer on Linux.

The Creality device page asks http://127.0.0.1:PORT/videostream?ip=PRINTER for the camera on Linux.
This receives the printer's WebRTC video and passes it on as MJPEG. WebKitGTK cannot play it itself:
- the printer only accepts ICE candidates that have text after "typ host", as Chromium writes them;
- its RTP timestamps run about 20 times too fast, so a player that follows them appears frozen.
"""
import argparse, base64, http.server, ipaddress, json, os, re, sys, threading, time, urllib.parse, urllib.request
import gi
gi.require_version('Gst', '1.0'); gi.require_version('GstWebRTC', '1.0'); gi.require_version('GstSdp', '1.0')
gi.require_version('GstVideo', '1.0')
from gi.repository import Gst, GstSdp, GstVideo, GstWebRTC

VERBOSE = False
def log(*a):
    if VERBOSE:
        print(*a, file=sys.stderr, flush=True)


class Session:
    """One WebRTC connection to the printer."""
    def __init__(self, ip, on_jpeg):
        self.ip, self.on_jpeg, self.failed = ip, on_jpeg, False
        self.last, self.frames, self.gathered = time.monotonic(), 0, threading.Event()
        self.pipe = Gst.Pipeline()
        self.rtc = Gst.ElementFactory.make('webrtcbin')
        self.rtc.set_property('bundle-policy', GstWebRTC.WebRTCBundlePolicy.MAX_BUNDLE)
        self.pipe.add(self.rtc)
        self.rtc.connect('pad-added', self.pad_added)
        self.rtc.connect('notify::ice-gathering-state', self.gathering)
        self.pipe.set_state(Gst.State.PLAYING)
        caps = Gst.Caps.from_string('application/x-rtp,media=video,encoding-name=H264,clock-rate=90000,payload=102,'
                                    'packetization-mode=(string)1,profile-level-id=(string)42e01f')
        self.rtc.emit('add-transceiver', GstWebRTC.WebRTCRTPTransceiverDirection.RECVONLY, caps)

    def gathering(self, rtc, _):
        if rtc.get_property('ice-gathering-state') == GstWebRTC.WebRTCICEGatheringState.COMPLETE:
            self.gathered.set()

    def connect(self):
        promise = Gst.Promise.new()
        self.rtc.emit('create-offer', None, promise)
        promise.wait()
        reply = promise.get_reply()  # owns the offer, so it has to outlive the call below
        offer = reply.get_value('offer')
        done = Gst.Promise.new()
        self.rtc.emit('set-local-description', offer, done)
        done.wait()
        self.gathered.wait(5)
        local = self.rtc.get_property('local-description')
        sdp = local.sdp.as_text()
        sdp = re.sub(r'(?m)^(a=candidate:(?!.* generation )[^\r\n]*)', r'\1 generation 0 network-cost 999', sdp)
        body = base64.b64encode(json.dumps({'type': 'offer', 'sdp': sdp}).encode())
        request = urllib.request.Request(f'http://{self.ip}:8000/call/webrtc_local', body, {'Content-Type': 'plain/text'})
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        answer = json.loads(base64.b64decode(opener.open(request, timeout=8).read()))['sdp']
        mid = re.search(r'(?m)^a=mid:(\S+)', sdp)
        if mid:
            answer = re.sub(r'(?m)^a=mid:[^\r\n]*', 'a=mid:' + mid[1], answer)
            answer = re.sub(r'(?m)^a=group:BUNDLE[^\r\n]*', 'a=group:BUNDLE ' + mid[1], answer)
        _, message = GstSdp.SDPMessage.new_from_text(answer)
        description = GstWebRTC.WebRTCSessionDescription.new(GstWebRTC.WebRTCSDPType.ANSWER, message)
        done = Gst.Promise.new()
        self.rtc.emit('set-remote-description', description, done)
        done.wait()
        self.last = time.monotonic()

    def pad_added(self, _, pad):
        if pad.get_direction() != Gst.PadDirection.SRC:
            return
        chain = Gst.parse_bin_from_description(
            'rtph264depay ! h264parse ! avdec_h264 ! videoconvert ! jpegenc quality=80 ! '
            'appsink name=out sync=false emit-signals=true max-buffers=2 drop=true', True)
        chain.get_by_name('out').connect('new-sample', self.sample)
        self.pipe.add(chain)
        chain.sync_state_with_parent()
        pad.link(chain.get_static_pad('sink'))
        self.pad = pad
        self.keyframe()

    def keyframe(self):
        self.pad.send_event(GstVideo.video_event_new_upstream_force_key_unit(Gst.CLOCK_TIME_NONE, True, 0))

    def sample(self, sink):
        buffer = sink.emit('pull-sample').get_buffer()
        self.last = time.monotonic()
        self.frames += 1
        self.on_jpeg(buffer.extract_dup(0, buffer.get_size()))
        return Gst.FlowReturn.OK

    def close(self):
        self.pipe.set_state(Gst.State.NULL)


class Camera:
    """Keeps a session open while anyone watches, and reconnects when the picture stops."""
    def __init__(self, ip):
        self.ip, self.viewers, self.jpeg, self.number = ip, 0, None, 0
        self.changed, self.running = threading.Condition(), False

    def on_jpeg(self, data):
        with self.changed:
            self.jpeg, self.number = data, self.number + 1
            self.changed.notify_all()

    def enter(self):
        with self.changed:
            self.viewers += 1
            if not self.running:
                self.running, self.jpeg = True, None
                threading.Thread(target=self.run, daemon=True).start()

    def leave(self):
        with self.changed:
            self.viewers -= 1

    def idle(self):
        """True once nobody has watched for 3 seconds; the page reopens the stream right after testing it."""
        for _ in range(12):
            if self.viewers:
                return False
            time.sleep(0.25)
        with self.changed:
            if self.viewers:
                return False
            self.running = False
            return True

    def run(self):
        while True:
            session = None
            try:
                session = Session(self.ip, self.on_jpeg)
                session.connect()
                while time.monotonic() - session.last < 10:
                    if not self.viewers and self.idle():
                        return
                    if not session.frames and hasattr(session, 'pad'):
                        session.keyframe()
                    time.sleep(0.5)
                log('no picture for 10 seconds, reconnecting')
            except Exception as e:
                log('camera:', repr(e))
            finally:
                if session:
                    session.close()
                    log('closed after', session.frames, 'frames')
            time.sleep(2)
            if not self.viewers and self.idle():
                return


cameras, cameras_lock = {}, threading.Lock()

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        # Only for OrcaSlicer's own page, and only for printers in the local network.
        if (self.headers.get('Referer') or '').startswith('http') or (self.headers.get('Host') or '').split(':')[0] != '127.0.0.1':
            return self.send_error(403)
        try:
            ip = ipaddress.IPv4Address(urllib.parse.parse_qs(url.query)['ip'][0])
        except (KeyError, ValueError):
            return self.send_error(400)
        if url.path != '/videostream' or not ip.is_private or ip.is_loopback:
            return self.send_error(404)
        with cameras_lock:
            camera = cameras.setdefault(str(ip), Camera(str(ip)))
        camera.enter()
        try:
            self.connection.settimeout(10)
            self.send_response(200)
            self.send_header('Content-Type', 'multipart/x-mixed-replace; boundary=frame')
            self.send_header('Cache-Control', 'no-store')
            self.end_headers()
            self.wfile.write(b'--frame\r\n')
            seen = 0 if camera.jpeg else camera.number
            while True:
                with camera.changed:
                    if not camera.changed.wait_for(lambda: camera.jpeg and camera.number != seen, 60):
                        return
                    data, seen = camera.jpeg, camera.number
                self.wfile.write(b'Content-Type: image/jpeg\r\nContent-Length: %d\r\n\r\n' % len(data) + data + b'\r\n--frame\r\n')
        except OSError:
            pass
        finally:
            camera.leave()
            self.close_connection = True

    def log_message(self, *a):
        log(a[0] % a[1:])


def alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True

def main():
    global VERBOSE
    p = argparse.ArgumentParser()
    p.add_argument('--port', type=int, default=47653)
    p.add_argument('--parent', type=int, help='exit when this process ends')
    p.add_argument('--verbose', action='store_true')
    a = p.parse_args()
    VERBOSE = a.verbose
    Gst.init(None)
    http.server.ThreadingHTTPServer.daemon_threads = True
    server = None
    while not a.parent or alive(a.parent):
        if not server:
            try:
                server = http.server.ThreadingHTTPServer(('127.0.0.1', a.port), Handler)
                threading.Thread(target=server.serve_forever, daemon=True).start()
            except OSError as e:  # another OrcaSlicer's helper has the port; take over when it ends
                log(e)
        time.sleep(1)
    os._exit(0)

if __name__ == '__main__':
    main()
