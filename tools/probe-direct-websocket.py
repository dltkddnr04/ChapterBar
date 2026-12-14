#!/usr/bin/env python3
"""Probe actual Safari Apple Events -> YouTube -> local WebSocket.
No packages, no changes to Safari settings, no extension or external server."""
import base64
import hashlib
import http.server
import json
import os
import secrets
import socket
import subprocess
import sys
import threading
import time

if sys.platform != "darwin":
    sys.exit("INCONCLUSIVE: actual macOS Safari required")
nonce = secrets.token_hex(16)
received = []
allowed = {"https://www.youtube.com"}
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_GET(self):
        if self.path != "/" + nonce or self.headers.get("Origin") not in allowed or self.headers.get("Upgrade", "").lower() != "websocket":
            self.send_error(403)
            return
        key = self.headers.get("Sec-WebSocket-Key")
        if not key:
            self.send_error(400)
            return
        accept = base64.b64encode(hashlib.sha1((key+"258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
        self.send_response(101)
        self.send_header("Upgrade", "websocket")
        self.send_header("Connection", "Upgrade")
        self.send_header("Sec-WebSocket-Accept", accept)
        self.end_headers()
        self.connection.settimeout(6)
        try:
            h = self.rfile.read(2)
            if len(h)!=2 or h[0]!=0x81 or not h[1]&0x80 or (h[1]&127)!=len(nonce):
                return
            mask = self.rfile.read(4)
            payload = self.rfile.read(h[1]&127)
            decoded = bytes(c ^ mask[i%4] for i,c in enumerate(payload))
            if decoded != nonce.encode():
                return
            received.append(self.headers["Origin"])
            self.wfile.write(bytes([0x81,len(decoded)])+decoded)
            self.wfile.flush()
            time.sleep(.2)
        except (OSError,TimeoutError):
            pass

server = http.server.ThreadingHTTPServer(("127.0.0.1",0),Handler)
threading.Thread(target=server.serve_forever,daemon=True).start()
apple = '''on run argv
tell application "Safari"
if (count of windows) is 0 then error "Open a YouTube watch tab first"
return do JavaScript (item 1 of argv) in current tab of front window
end tell
end run'''
def evaluate(js):
    p = subprocess.run(["osascript","-e",apple,js],capture_output=True,text=True,timeout=15)
    if p.returncode:
        raise RuntimeError(p.stderr.strip())
    return p.stdout.strip()

try:
    identity = json.loads(evaluate("JSON.stringify({origin:location.origin,path:location.pathname,ready:document.readyState})"))
    if identity["origin"] not in allowed or identity["path"] != "/watch":
        raise RuntimeError("Open a loaded https://www.youtube.com/watch page in Safari")
    print("PAGE:",json.dumps(identity),flush=True)
    key = "__cbWsProbe_" + nonce
    address = f"ws://127.0.0.1:{server.server_port}/{nonce}"
    js = """(()=>{const key=%s, url=%s, nonce=%s;
    const r=window[key]={status:'pending',csp:[],opened:false,echo:false};
    let ws;const violation=e=>{r.csp.push({directive:e.violatedDirective,blockedURI:e.blockedURI});};
    document.addEventListener('securitypolicyviolation',violation);
    setTimeout(()=>{if(r.status==='pending')r.status='timeout';document.removeEventListener('securitypolicyviolation',violation);try{ws?.close()}catch{}},5000);
    try{ws=new WebSocket(url);ws.onopen=()=>{r.opened=true;ws.send(nonce)};ws.onmessage=e=>{r.echo=e.data===nonce;r.status=r.echo?'pass':'unexpected-echo';ws.close()};ws.onerror=()=>{if(r.status==='pending')r.status='socket-error'};ws.onclose=e=>{r.closeCode=e.code;if(r.status==='pending')r.status='closed'};}
    catch(e){r.status='constructor-error';r.errorName=e.name;r.errorMessage=e.message;}
    return 'started';})()""" % (json.dumps(key),json.dumps(address),json.dumps(nonce))
    if evaluate(js)!="started": raise RuntimeError("Injection failed")
    time.sleep(5.5)
    result=json.loads(evaluate("JSON.stringify(window["+json.dumps(key)+"]||{status:'document-changed'})"))
    evaluate("delete window["+json.dumps(key)+"]")
    result["serverReceived"]=bool(received)
    print("RESULT:",json.dumps(result),flush=True)
    if result.get("echo") and received:
        print("PASS: direct bidirectional WebSocket from actual YouTube document")
        sys.exit(0)
    if result.get("csp"):
        print("BLOCKED: CSP violation observed")
        sys.exit(2)
    if result.get("status")=="constructor-error":
        print("BLOCKED/ERROR: WebSocket constructor rejected; inspect errorName/errorMessage")
        sys.exit(2)
    print("INCONCLUSIVE: socket did not complete; check Safari console/network policy")
    sys.exit(3)
except (RuntimeError,ValueError,subprocess.TimeoutExpired) as e:
    print("INCONCLUSIVE: Apple Events / page access:", str(e))
    sys.exit(3)
finally:
    server.shutdown()
    server.server_close()
