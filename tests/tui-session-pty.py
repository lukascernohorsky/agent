#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Actual Linux canonical TUI session, deterministic native fixture, no network."""
import fcntl, os, pty, select, signal, struct, sys, termios, time
if not sys.platform.startswith("linux") or len(sys.argv) not in (2, 3):
    raise SystemExit("usage: tui-session-pty.py SESSION_FIXTURE [TCLSH]")
exe = os.path.realpath(sys.argv[1])
tclsh = sys.argv[2] if len(sys.argv) == 3 else "tclsh"
root = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
master, slave = pty.openpty()
fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 132, 0, 0))
original = termios.tcgetattr(slave)
pid = os.fork()
if pid == 0:
    os.setsid()
    fcntl.ioctl(slave, termios.TIOCSCTTY, 0)
    for fd in (0, 1, 2):
        os.dup2(slave, fd)
    os.close(master)
    os.close(slave)
    os.environ["TERM"] = "xterm-256color"
    os.execvp(tclsh, [tclsh, os.path.join(root, "ui", "agent.tcl"), "--tui", "--session",
                     exe, "ollama", "http://127.0.0.1:1/no-chat", "demo"])

def read_until(needle):
    data = b""
    until = time.monotonic() + 15
    while needle not in data:
        remaining = until - time.monotonic()
        if remaining <= 0:
            raise AssertionError((needle, data[-3000:]))
        readable, _, _ = select.select([master], [], [], remaining)
        if readable:
            data += os.read(master, 65536)
    return data

def send(text, needle):
    os.write(master, text)
    return read_until(needle)

reaped = False
try:
    read_until(b"Session: 0 turns")
    send(b"first\n", b"Session: 1 turns")
    send(b"fail\n", b"Failed 1")
    send(b"second\n", b"Session: 2 turns")
    send(b"/session-info\n", b"Tokens in 67 / out 8")
    os.write(master, b"/quit\n")
    until = time.monotonic() + 15
    while time.monotonic() < until:
        result, status = os.waitpid(pid, os.WNOHANG)
        if result:
            reaped = True
            assert os.waitstatus_to_exitcode(status) == 1
            break
        time.sleep(0.02)
    assert reaped and termios.tcgetattr(slave) == original
    print("PASS: actual TUI native session, turn context, failed rollback, measured tokens and exit; no network")
finally:
    if not reaped:
        try:
            os.killpg(pid, signal.SIGHUP)
            os.waitpid(pid, 0)
        except (ProcessLookupError, ChildProcessError):
            pass
    os.close(master)
    os.close(slave)
