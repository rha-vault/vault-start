"""A stand-in for the few GitHub addresses the starter uses. Test only.  python fake_github.py PORT CASE_FILE"""
import base64, http.server, io, json, sys, urllib.parse, zipfile

PORT, CASE = int(sys.argv[1]), sys.argv[2]


def case():
    return json.load(open(CASE, encoding="utf-8"))


def kit(records):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        top = "acme-client-vault-abc1234/"
        z.writestr(top + "Install-Vault.cmd", "@echo off\r\necho INSTALLER RAN\r\n")
        z.writestr(top + "kit/client.json", "{}")
        for name, rec in records.items():
            z.writestr(top + "install/%s/vault.json" % name, json.dumps(rec))
    return buf.getvalue()


class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def out(self, body, code=200):
        raw = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/zip" if isinstance(body, bytes) else "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_POST(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.path == "/login/device/code":
            return self.out({"device_code": "d", "user_code": "TEST-CODE", "interval": 1, "expires_in": 60})
        return self.out({"error": "access_denied"} if case().get("refused") else {"access_token": "test-token"})

    def do_GET(self):
        c, p = case(), urllib.parse.unquote(self.path.split("?")[0])
        if p == "/user": return self.out({"login": c["login"]})
        if p == "/user/installations": return self.out({"installations": [{"id": 1}]})
        if p == "/user/installations/1/repositories":
            return self.out({"repositories": [{"full_name": "acme/client-vault", "default_branch": "main"}] if c.get("sees", True) else []})
        base = "/repos/acme/client-vault/"
        if p == base + "contents/install": return self.out([{"name": n, "type": "dir"} for n in c["records"]])
        if p.startswith(base + "contents/install/"):
            rec = c["records"][p.split("/")[-2]]
            return self.out({"content": base64.encodebytes(json.dumps(rec).encode()).decode()})
        if p.startswith(base + "zipball/"):
            open(CASE + ".downloaded", "w").close()
            return self.out(kit(c["records"]))
        return self.out({"message": "Not Found"}, 404)


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
