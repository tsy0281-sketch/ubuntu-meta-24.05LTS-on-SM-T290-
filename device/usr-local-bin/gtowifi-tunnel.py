#!/usr/bin/env python3
"""Serial network tunnel: SOCKS5 + HTTP proxy on the device <-> real sockets on the PC."""
import os, sys, socket, struct, threading, queue, time, select, errno

T_OPEN, T_OK, T_ERR, T_DATA, T_CLOSE, T_TIME = 1, 2, 3, 4, 5, 6
HDR = 3

class Serial:
    def __init__(self, dev=None, port=None):
        self.lock = threading.Lock()
        if dev:
            import termios
            self.fd = os.open(dev, os.O_RDWR | os.O_NOCTTY)
            a = termios.tcgetattr(self.fd)
            a[0] &= ~(termios.IGNBRK | termios.BRKINT | termios.PARMRK | termios.ISTRIP |
                      termios.INLCR | termios.IGNCR | termios.ICRNL | termios.IXON)
            a[1] &= ~termios.OPOST
            a[2] &= ~(termios.CSIZE | termios.PARENB)
            a[2] |= termios.CS8
            a[3] &= ~(termios.ECHO | termios.ECHONL | termios.ICANON | termios.ISIG | termios.IEXTEN)
            a[6][termios.VMIN] = 1
            a[6][termios.VTIME] = 0
            termios.tcsetattr(self.fd, termios.TCSANOW, a)
        else:
            import serial
            self.s = serial.Serial(port, 115200, timeout=0.05)

    def read(self, n):
        if hasattr(self, 'fd'):
            while True:
                try:
                    return os.read(self.fd, n)
                except OSError as e:
                    if e.errno == errno.EINTR:
                        continue
                    raise
        data = b''
        end = time.time() + 0.2
        while len(data) < n and time.time() < end:
            chunk = self.s.read(n - len(data))
            if chunk:
                data += chunk
        return data

    def write(self, data):
        with self.lock:
            if hasattr(self, 'fd'):
                view = memoryview(data)
                while view:
                    try:
                        n = os.write(self.fd, view)
                        view = view[n:]
                    except OSError as e:
                        if e.errno == errno.EINTR:
                            continue
                        raise
            else:
                self.s.write(data)
                self.s.flush()

def frame(t, payload=b''):
    return struct.pack('>BH', t, len(payload)) + payload

class Tunnel:
    def __init__(self, ser, role):
        self.ser = ser
        self.role = role
        self.conns = {}
        self.cid = 1
        self.cl = threading.Lock()
        threading.Thread(target=self.reader, daemon=True).start()

    def next_cid(self):
        with self.cl:
            c = self.cid
            self.cid = (self.cid % 65534) + 1
            return c

    def send(self, t, payload=b''):
        self.ser.write(frame(t, payload))

    def reader(self):
        buf = b''
        print('[tunnel] serial reader up', flush=True)
        while True:
            data = self.ser.read(4096)
            if not data:
                continue
            buf += data
            while len(buf) >= HDR:
                t, n = struct.unpack('>BH', buf[:HDR])
                if len(buf) < HDR + n:
                    break
                payload = buf[HDR:HDR + n]
                buf = buf[HDR + n:]
                try:
                    self.on_frame(t, payload)
                except Exception as e:
                    print('[tunnel] frame err %s: %s' % (t, e), flush=True)

    def on_frame(self, t, p):
        if t == T_OPEN:
            cid = struct.unpack('>H', p[:2])[0]
            hlen = p[2]
            host = p[3:3 + hlen].decode()
            port = struct.unpack('>H', p[3 + hlen:5 + hlen])[0]
            threading.Thread(target=self.do_connect, args=(cid, host, port), daemon=True).start()
        elif t in (T_OK, T_ERR):
            cid = struct.unpack('>H', p[:2])[0]
            c = self.conns.get(cid)
            if c: c['q'].put(('ok' if t == T_OK else 'err', None))
        elif t == T_DATA:
            cid = struct.unpack('>H', p[:2])[0]
            c = self.conns.get(cid)
            if c: c['q'].put(('data', p[2:]))
        elif t == T_CLOSE:
            cid = struct.unpack('>H', p[:2])[0]
            c = self.conns.get(cid)
            if c: c['q'].put(('close', None))
        elif t == T_TIME:
            epoch = struct.unpack('>I', p[:4])[0]
            if abs(time.time() - epoch) > 120:
                os.system('date -u -s "@%d"' % epoch)
                print('[tunnel] clock set to %d' % epoch, flush=True)

    def do_connect(self, cid, host, port):
        try:
            s = socket.create_connection((host, port), timeout=10)
            s.settimeout(None)
        except Exception as e:
            print('[tunnel] connect %s:%s failed %s' % (host, port, e), flush=True)
            self.send(T_ERR, struct.pack('>H', cid))
            return
        q = queue.Queue()
        self.conns[cid] = {'sock': s, 'q': q}
        self.send(T_OK, struct.pack('>H', cid))
        print('[tunnel] opened %s:%s cid=%d' % (host, port, cid), flush=True)
        threading.Thread(target=self.pump_out, args=(cid, s), daemon=True).start()
        self.pump_in(cid, s, q)

    def pump_out(self, cid, s):
        while True:
            try:
                d = s.recv(8192)
            except Exception:
                d = b''
            if not d:
                self.send(T_CLOSE, struct.pack('>H', cid))
                self.conns.pop(cid, None)
                try: s.close()
                except Exception: pass
                return
            self.send(T_DATA, struct.pack('>H', cid) + d)

    def pump_in(self, cid, s, q):
        while True:
            try:
                kind, data = q.get(timeout=600)
            except Exception:
                kind, data = 'close', None
            if kind == 'data':
                try:
                    s.sendall(data)
                except Exception:
                    kind = 'close'
            if kind in ('close', 'err'):
                self.conns.pop(cid, None)
                try: s.close()
                except Exception: pass
                if kind == 'err':
                    self.send(T_CLOSE, struct.pack('>H', cid))
                return

    # ---- listener / client handshake (device side) ----
    def serve(self, addr=('127.0.0.1', 1080)):
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(addr); srv.listen(32)
        print('[tunnel] socks5+http proxy on %s:%d' % addr, flush=True)
        while True:
            c, _ = srv.accept()
            threading.Thread(target=self.handle, args=(c,), daemon=True).start()

    def handle(self, c):
        try:
            c.settimeout(30)
            first = c.recv(1)
            if not first:
                c.close(); return
            if first[0] == 5:
                self.socks_handshake(c)
            else:
                self.http_handshake(c, first)
        except Exception as e:
            print('[tunnel] handshake fail: %s' % e, flush=True)
            try: c.close()
            except Exception: pass

    def socks_handshake(self, c):
        nm = c.recv(1)[0]
        c.recv(nm)
        c.sendall(b'\x05\x00')
        h4 = c.recv(4)
        if len(h4) < 4: c.close(); return
        ver, cmd, rsv, atyp = h4
        if cmd != 1: c.close(); return
        if atyp == 1:
            host = socket.inet_ntoa(c.recv(4))
        elif atyp == 3:
            l = c.recv(1)[0]; host = c.recv(l).decode()
        else:
            host = socket.inet_ntop(socket.AF_INET6, c.recv(16))
        port = struct.unpack('>H', c.recv(2))[0]
        c.settimeout(None)
        self.propagate(c, host, port,
                       ok_reply=b'\x05\x00\x00\x01' + b'\x00' * 6,
                       bad_reply=b'\x05\x01\x00\x01' + b'\x00' * 6)

    def http_handshake(self, c, first):
        buf = first
        while b'\r\n' not in buf:
            d = c.recv(1)
            if not d: c.close(); return
            buf += d
            if len(buf) > 1024: c.close(); return
        head = buf.split(b'\r\n')[0].decode('latin-1')
        parts = head.split(' ')
        if len(parts) < 2: c.close(); return
        method, target = parts[0], parts[1]
        if method.upper() == 'CONNECT':
            hp = target.split(':')
            host = hp[0]; port = int(hp[1]) if len(hp) > 1 else 443
            # swallow rest of headers
            while b'\r\n\r\n' not in buf:
                d = c.recv(1)
                if not d: break
                buf += d
            c.settimeout(None)
            self.propagate(c, host, port,
                           ok_reply=b'HTTP/1.1 200 Connection established\r\n\r\n',
                           bad_reply=b'HTTP/1.1 502 Bad Gateway\r\n\r\n')
            return
        # absolute-URI request (plain http proxying)
        if '://' in target:
            scheme, rest = target.split('://', 1)
            hp, _, path = rest.partition('/')
            hp2 = hp.split(':')
            host = hp2[0]; port = int(hp2[1]) if len(hp2) > 1 else 80
            req = ('%s /%s %s\r\n' % (method, path, parts[2] if len(parts) > 2 else 'HTTP/1.1')).encode()
            # append remaining headers after the first line
            body = buf.split(b'\r\n', 1)[1] if b'\r\n' in buf else b''
            c.settimeout(None)
            self.propagate(c, host, port,
                           ok_reply=b'', prefix=req + body,
                           bad_reply=b'HTTP/1.1 502 Bad Gateway\r\n\r\n')
            return
        c.close()

    def propagate(self, c, host, port, ok_reply=b'', bad_reply=b'', prefix=b''):
        cid = self.next_cid()
        q = queue.Queue()
        self.conns[cid] = {'sock': c, 'q': q}
        self.send(T_OPEN, struct.pack('>H', cid) + bytes([len(host)]) + host.encode() +
                  struct.pack('>H', port))
        try:
            kind, _ = q.get(timeout=20)
        except Exception:
            kind = 'err'
        if kind != 'ok':
            self.conns.pop(cid, None)
            try:
                if bad_reply: c.sendall(bad_reply)
            except Exception: pass
            c.close(); return
        try:
            if ok_reply: c.sendall(ok_reply)
        except Exception: pass
        if prefix:
            self.send(T_DATA, struct.pack('>H', cid) + prefix)
        threading.Thread(target=self.pump_out, args=(cid, c), daemon=True).start()
        self.pump_in(cid, c, q)

def main():
    role = sys.argv[1]
    if role == 'dev':
        ser = Serial(dev='/dev/ttyGS1')
    else:
        ser = Serial(port=sys.argv[2])
    t = Tunnel(ser, role)
    if role == 'dev':
        t.serve()
    else:
        print('[tunnel] pc side on %s, waiting for frames' % sys.argv[2], flush=True)
        def clock():
            while True:
                t.send(T_TIME, struct.pack('>I', int(time.time())))
                time.sleep(300)
        threading.Thread(target=clock, daemon=True).start()
        while True:
            time.sleep(3600)

if __name__ == '__main__':
    main()
