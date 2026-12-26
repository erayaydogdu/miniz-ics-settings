"""Runs probe.py against a pretend car on a virtual serial port."""
import os, pty, subprocess, sys, threading, tty

def reply(cmd, model):
    if model == "ve":
        data = bytes([0x5A] + list(range(15)))
        return data + bytes([sum(data) & 0xFF])
    data = bytes(range({0xC5: 19, 0xC6: 15, 0xC7: 12}[cmd]))
    return data if cmd == 0xC7 else data + bytes([~sum(data) & 0xFF])

def run(model, expected_ok):
    m, s = pty.openpty()
    tty.setraw(s)
    def car():
        while True:
            try:
                c = os.read(m, 1)
            except OSError:
                return
            os.write(m, c + reply(c[0], model))
    threading.Thread(target=car, daemon=True).start()
    out = subprocess.run([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "probe.py"), model, os.ttyname(s)],
                         capture_output=True, text=True, timeout=20)
    print(out.stdout, out.stderr)
    assert out.stdout.count("OK (checksum") == expected_ok, model

run("ve", 3)
run("evo2", 2)
print("PASS")
