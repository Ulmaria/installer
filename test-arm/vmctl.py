#!/usr/bin/env python3
"""Control the running test VM (started by run-vm.sh).

  vmctl.py shot FILE.png        save a screenshot of the VM's screen
  vmctl.py click X Y            left-click at screen pixel X,Y (1280x800 screen)
  vmctl.py type "TEXT"          type text on the keyboard
  vmctl.py key KEY [KEY...]     press keys together, e.g.  key ret   key ctrl a   key meta_l ret
  vmctl.py sh "COMMAND" [SECS]  run a shell command as root on the serial console, print its output
  vmctl.py quit                 power the VM off immediately
"""
import json, os, re, socket, sys, time
from pathlib import Path

RUN = Path(__file__).resolve().parent / "run"
W, H = 1280, 800

# QEMU key names for characters that need them
KEYS = {" ": "spc", "-": "minus", "=": "equal", ".": "dot", ",": "comma", "/": "slash", ";": "semicolon",
        "'": "apostrophe", "[": "bracket_left", "]": "bracket_right", "\\": "backslash", "`": "grave_accent",
        "\n": "ret", "\t": "tab"}
SHIFTED = {"!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0",
           "_": "minus", "+": "equal", ":": "semicolon", '"': "apostrophe", "<": "comma", ">": "dot",
           "?": "slash", "{": "bracket_left", "}": "bracket_right", "|": "backslash", "~": "grave_accent"}


def qmp(*commands):
    s = socket.socket(socket.AF_UNIX)
    s.connect(str(RUN / "qmp.sock"))
    f = s.makefile("rwb")
    f.readline()
    replies = []
    for cmd in ({"execute": "qmp_capabilities"},) + commands:
        f.write(json.dumps(cmd).encode() + b"\n"); f.flush()
        while True:
            reply = json.loads(f.readline())
            if "event" not in reply:
                break
        if "error" in reply:
            sys.exit(f"QMP error: {reply['error']}")
        replies.append(reply)
    s.close()
    return replies[1:]


def key_event(names, down):
    return [{"type": "key", "data": {"down": down, "key": {"type": "qcode", "data": n}}} for n in names]


def press(*names):
    # Press and release in one request: sent separately, a busy VM could see the key held past
    # the compositor's repeat delay and type it twice.
    events = key_event(names, True) + key_event(reversed(names), False)
    qmp({"execute": "input-send-event", "arguments": {"events": events}})
    time.sleep(0.03)


def type_text(text):
    for ch in text:
        if ch in SHIFTED:
            press("shift", SHIFTED[ch])
        elif ch.isupper():
            press("shift", ch.lower())
        else:
            press(KEYS.get(ch, ch))


def click(x, y):
    ax, ay = int(x * 32767 / (W - 1)), int(y * 32767 / (H - 1))
    move = [{"type": "abs", "data": {"axis": "x", "value": ax}}, {"type": "abs", "data": {"axis": "y", "value": ay}}]
    qmp({"execute": "input-send-event", "arguments": {"events": move}})
    time.sleep(0.15)
    for down in (True, False):
        qmp({"execute": "input-send-event",
             "arguments": {"events": [{"type": "btn", "data": {"down": down, "button": "left"}}]}})
        time.sleep(0.08)
    # Nudge the pointer by one unit and back: the compositor may hold a button event until the
    # next pointer event arrives, which made scripted clicks land seconds late (or not at all).
    for dx in (1, 0):
        qmp({"execute": "input-send-event",
             "arguments": {"events": [{"type": "abs", "data": {"axis": "x", "value": ax + dx}}]}})
        time.sleep(0.03)


def shell(command, timeout=120):
    s = socket.socket(socket.AF_UNIX)
    s.connect(str(RUN / "serial.sock"))
    s.settimeout(1)
    marker = f"__DONE_{int(time.time() * 1000)}__"
    s.sendall(f"\r{command}; echo {marker}=$?\r".encode())
    buf, t0 = b"", time.monotonic()
    while time.monotonic() - t0 < timeout:
        try:
            chunk = s.recv(65536)
        except socket.timeout:
            continue
        if not chunk:
            break
        buf += chunk
        m = re.search(rf"{marker}=(\d+)".encode(), buf)
        if m and not buf[:m.start()].rstrip().endswith(b"echo"):
            text = buf.decode(errors="replace")
            text = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", text)
            text = re.sub(r"\x1b?\]\d+;[^\x07\\]*(\x07|\x1b?\\)", "", text)   # OSC (systemd shell integration)
            body = text.split(f"echo {marker}=$?", 1)[-1].rsplit(marker, 1)[0]
            print(body.strip("\r\n"))
            return int(m.group(1))
    print(buf.decode(errors="replace")[-3000:])
    sys.exit("timed out")


def main():
    cmd, args = sys.argv[1], sys.argv[2:]
    if cmd == "shot":
        out = os.path.abspath(args[0])
        qmp({"execute": "screendump", "arguments": {"filename": out, "format": "png"}})
        print(out)
    elif cmd == "click":
        click(float(args[0]), float(args[1]))
    elif cmd == "type":
        type_text(args[0])
    elif cmd == "key":
        press(*args)
    elif cmd == "sh":
        sys.exit(shell(args[0], int(args[1]) if len(args) > 1 else 120))
    elif cmd == "quit":
        qmp({"execute": "quit"})
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
