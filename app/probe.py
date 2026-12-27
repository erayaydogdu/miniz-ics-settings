#!/usr/bin/env python3
"""Read-only Mini-Z ICS probe for macOS/Linux. It never sends a write command.

usage: python3 probe.py ve|evo2 [/dev/cu.usbserial-XXXX]
'evo2' is for both MR-04 EVO2 and MA-030 EVO2.
"""
import glob, os, select, sys, termios, time

# name, command byte, total reply length including our own echoed byte
READS = {
    "ve":   [("chassis", 0xE5, 18), ("steering", 0xC5, 18), ("esc", 0xA5, 18)],
    "evo2": [("throttle", 0xC6, 17), ("version (C7)", 0xC7, 17),
             ("steering", 0xC5, 21)],
}

def open_port(path):
    """9600 baud, 8 data bits, no parity, 1 stop bit (as the Kyosho programs use)."""
    fd = os.open(path, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    a = termios.tcgetattr(fd)
    a[0], a[1], a[3] = 0, 0, 0
    a[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
    a[4] = a[5] = termios.B9600
    termios.tcsetattr(fd, termios.TCSANOW, a)
    return fd

def exchange(fd, cmd, length, timeout=1.0):
    termios.tcflush(fd, termios.TCIOFLUSH)
    os.write(fd, bytes([cmd]))
    got, end = b"", time.time() + timeout
    while time.time() < end:  # read the whole window, so extra bytes are visible too
        if select.select([fd], [], [], 0.05)[0]:
            got += os.read(fd, 256)
        elif len(got) >= length:
            break
    return got

def verdict(model, cmd, length, r):
    if not r:
        return "nothing came back, not even our own byte: check RX wire and diode"
    if r[0] != cmd:
        return "first byte is not our echo: check wiring"
    if len(r) == 1:
        return "cable echo works, but the car did not answer"
    if len(r) < length:
        return f"short reply ({len(r)} of {length} bytes)"
    if model == "ve":
        data, check = r[1:17], r[17]
        if sum(data) & 0xFF != check:
            return "checksum wrong"
        if cmd != 0xE5 and data[0] != 0x5A:
            return "checksum ok, but start marker is not 0x5A"
        return "OK (checksum matches)"
    if cmd in (0xC5, 0xC6, 0xC7):  # EVO2 check byte: inverted sum of the data bytes
        if (~sum(r[1:length - 1]) & 0xFF) != r[length - 1]:
            return "checksum wrong"
        return "OK (checksum matches)"
    return f"got {len(r)} bytes"

def main():
    if len(sys.argv) < 2 or sys.argv[1] not in READS:
        sys.exit(__doc__)
    model = sys.argv[1]
    ports = sys.argv[2:] or glob.glob("/dev/cu.usbserial*")
    if len(ports) != 1:
        sys.exit(f"Name the port. Found: {ports or 'none'}")
    fd = open_port(ports[0])
    try:
        for name, cmd, length in READS[model]:
            r = exchange(fd, cmd, length)
            print(f"{name:13} {r.hex(' ') or '-'}\n{'':13} {verdict(model, cmd, length, r)}")
            time.sleep(0.5)
    finally:
        os.close(fd)

if __name__ == "__main__":
    main()
