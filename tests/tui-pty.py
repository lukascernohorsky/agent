#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Optional actual Linux PTY qualification; no provider/network requests."""
import os, sys
if not sys.platform.startswith("linux") or len(sys.argv) not in (2,3):
    raise SystemExit("usage: python3 tests/tui-pty.py PATH_TO_AGENT [TCLSH] (Linux PTY only)")
import pty, fcntl, termios, struct, select, time, signal, tempfile, shutil
tclsh=sys.argv[2] if len(sys.argv)==3 else "tclsh"
root=os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
exe=os.path.realpath(sys.argv[1])
launcher=os.path.join(root,"ui/agent.tcl")
if not os.path.isfile(exe):
    raise SystemExit("Build native Agent first")
temporary=tempfile.TemporaryDirectory(prefix="agent-tui-pty-")
os.chdir(temporary.name)
def spawn(arguments, separate_output=False, columns=120):
    master,slave=pty.openpty()
    fcntl.ioctl(slave,termios.TIOCSWINSZ,struct.pack("HHHH",24,columns,0,0))
    original=termios.tcgetattr(slave)
    pipe=os.pipe() if separate_output else None
    pid=os.fork()
    if pid==0:
        os.setsid()
        fcntl.ioctl(slave,termios.TIOCSCTTY,0)
        os.dup2(slave,0);os.dup2(pipe[1] if pipe else slave,1);os.dup2(slave,2)
        os.close(master);os.close(slave)
        if pipe: os.close(pipe[0]);os.close(pipe[1])
        os.environ["TERM"]="xterm-256color"
        os.environ["LC_ALL"]="C.UTF-8"
        os.execvp(arguments[0],arguments)
    if pipe: os.close(pipe[1])
    return pid,master,slave,original,(pipe[0] if pipe else master)
def read_until(fd,needle,timeout=8):
    data=b""
    until=time.monotonic()+timeout
    while needle not in data:
        remaining=until-time.monotonic()
        if remaining<=0: raise AssertionError((needle,data[-3000:]))
        readable,_,_=select.select([fd],[],[],remaining)
        if not readable: continue
        chunk=os.read(fd,65536)
        if not chunk: raise AssertionError(("EOF",needle,data[-3000:]))
        data+=chunk
    return data
def wait(pid,timeout=8):
    until=time.monotonic()+timeout
    while time.monotonic()<until:
        p,status=os.waitpid(pid,os.WNOHANG)
        if p: return os.waitstatus_to_exitcode(status)
        time.sleep(.02)
    raise AssertionError(("child did not exit",pid))
def restored(slave,original):
    until=time.monotonic()+4
    while time.monotonic()<until:
        if termios.tcgetattr(slave)==original: return
        time.sleep(.02)
    raise AssertionError(("terminal attributes not restored",termios.tcgetattr(slave),original))
def raw(slave):
    flags=termios.tcgetattr(slave)[3]
    assert not flags & termios.ICANON and not flags & termios.ECHO
def close(*fds):
    for fd in set(fds):
        try: os.close(fd)
        except OSError: pass
def cleanup(pid,*fds):
    # Only the process group created by spawn belongs to this fixture.
    try:
        reaped,_=os.waitpid(pid,os.WNOHANG)
        if not reaped:
            os.killpg(pid,signal.SIGHUP)
            wait(pid)
    except (ChildProcessError,ProcessLookupError):
        pass
    finally:
        close(*fds)
def start():
    return spawn([tclsh,launcher,"--tui","--keys",exe,"ollama","http://127.0.0.1:1/no-chat","demo"])
prompt=b"\x1b[24;1H> |"
def send(fd,data,needle):
    os.write(fd,data);return read_until(fd,needle)
pid,master,slave,original,out=start()
try:
    frame=read_until(out,prompt)
    assert b"F5 preview" in frame and b"F6 compact" in frame
    raw(slave)
    send(master,b"/draft-be",b"> /draft-be|")
    os.write(master,b"\x1b[15")
    frame=send(master,b"~",b"> /draft-be|")
    assert b"\x1b[2J" in frame and b"Transcript (read-only)" not in frame
    frame=send(master,b"\x1b[17~",b"> /draft-be|")
    assert b"Agent TUI compact" in frame
    send(master,b"gin\n",b"draft> |")
    send(master,"č😀x".encode(), "draft> č😀x|".encode())
    send(master,b"\x1b[D","draft> č😀|x".encode())
    send(master,b"\x7f","draft> č|x".encode())
    send(master,"é".encode(),"draft> čé|x".encode())
    send(master,b"\n",b"draft> |")
    send(master,b"/draft-end\n",prompt)
    frame=send(master,b"\x1b[15~",prompt)
    assert "čéx".encode() in frame and b"Draft (follow)" in frame and b"Agent TUI compact" in frame
    frame=send(master,b"\x1b[17~",prompt)
    assert b"Agent TUI compact" not in frame and b"Draft (follow)" in frame
    frame=send(master,b"/status\n",prompt)
    assert b"Completed 0" in frame and b"Failed 0" in frame
    os.write(master,b"/quit\n")
    assert wait(pid)==0
    restored(slave,original)
    print("PASS actual F5/F6 without Enter, partial /draft command, UTF-8 edit, independent compact and preview, no requests, exact restoration")
finally:
    cleanup(pid,master,slave,out)
# Ctrl-D on empty line: normal EOF.
for label,action in (("Ctrl-D",lambda pid,master:os.write(master,b"\x04")),
                     ("parent SIGTERM",lambda pid,master:os.kill(pid,signal.SIGTERM)),
                     ("terminal Ctrl-C",lambda pid,master:os.write(master,b"\x03"))):
    pid,master,slave,original,out=start()
    try:
        read_until(out,prompt);raw(slave)
        action(pid,master)
        code=wait(pid)
        if label=="Ctrl-D": assert code==0,code
        restored(slave,original)
        print("PASS",label,"exact terminal restoration",code)
    finally:cleanup(pid,master,slave,out)
# Native helper independently: parent pipe loss while no key is pressed.
for label,action in (("parent pipe close",lambda pid,fd:os.close(fd)),
                     ("helper SIGTERM",lambda pid,fd:os.kill(pid,signal.SIGTERM))):
    pid,master,slave,original,out=spawn([exe,"--tui-input"],True)
    try:
        read_until(out,b"AGENT_TUI_INPUT 1\n");raw(slave)
        action(pid,out)
        code=wait(pid)
        restored(slave,original)
        print("PASS",label,"exact terminal restoration",code)
    finally:cleanup(pid,master,slave,out)
# Invalid raw input is rejected without provider dispatch and still restores.
pid,master,slave,original,out=start()
try:
    read_until(out,prompt);raw(slave)
    send(master,b"\x00",b"NUL input is not allowed")
    frame=send(master,b"\n",prompt)
    assert b"Rejected 1" in frame and b"Completed 0" in frame
    os.write(master,b"/quit\n")
    assert wait(pid)==2
    restored(slave,original)
    print("PASS invalid raw line rejects locally, exit 2, exact terminal restoration")
finally:cleanup(pid,master,slave,out)
# Older executable refuses private key subcommand; line fallback unchanged.
legacy=os.path.join(temporary.name,"legacy-key-fixture")
with open(legacy,"w") as f:f.write("#!/bin/sh\nexit 2\n")
os.chmod(legacy,0o700)
pid,master,slave,original,out=spawn([tclsh,launcher,"--tui","--keys",legacy,"ollama","unused","demo"])
try:
    frame=read_until(out,b"\x1b[24;1H> ")
    assert b"Immediate key input unavailable" in frame and b"F5 preview" not in frame
    assert termios.tcgetattr(slave)==original
    frame=send(master,b"/compact on\n",b"\x1b[24;1H> ")
    assert b"Agent TUI compact" in frame
    os.write(master,b"/quit\n")
    assert wait(pid)==0
    restored(slave,original)
    print("PASS legacy key-helper refusal, canonical /compact fallback, unchanged terminal settings")
finally:cleanup(pid,master,slave,out)
# Inert test-only fault injected after native setup proves Tcl finally closes
# the real helper and restores terminal settings even on exceptions.
errorui=os.path.join(temporary.name,"error-ui")
if os.path.exists(errorui): shutil.rmtree(errorui)
shutil.copytree(os.path.join(root,"ui"),errorui)
with open(os.path.join(errorui,"tui-keys.tcl"),"a") as f:
    f.write("\nrename ::agent::tui::keys::readEvent ::agent::tui::keys::readEventOriginal\n")
    f.write('proc ::agent::tui::keys::readEvent args {error "inert input fixture error"}\n')
pid,master,slave,original,out=spawn([tclsh,os.path.join(errorui,"agent.tcl"),"--tui","--keys",exe,"ollama","unused","demo"])
try:
    frame=read_until(out,b"inert input fixture error")
    assert b"F5 preview" in frame
    assert wait(pid)!=0
    restored(slave,original)
    print("PASS injected ordinary Tcl input error after helper setup, exact terminal restoration")
finally:cleanup(pid,master,slave,out)
for sig in (signal.SIGHUP,signal.SIGQUIT,signal.SIGTSTP):
    pid,master,slave,original,out=spawn([exe,"--tui-input"],True)
    try:
        read_until(out,b"AGENT_TUI_INPUT 1\n");raw(slave)
        os.kill(pid,sig)
        assert wait(pid)==128+sig
        restored(slave,original)
        print("PASS helper",sig.name,"exact terminal restoration")
    finally:cleanup(pid,master,slave,out)
# Parent-side safety net: a test-only wrapper records the one native
# helper's PID without modifying its actual input protocol.
killui=os.path.join(temporary.name,"kill-ui")
if os.path.exists(killui): shutil.rmtree(killui)
shutil.copytree(os.path.join(root,"ui"),killui)
with open(os.path.join(killui,"tui-keys.tcl"),"a") as f:
    f.write("\nrename ::agent::tui::keys::openChannel ::agent::tui::keys::openChannelOriginal\n")
    f.write('proc ::agent::tui::keys::openChannel {exe} {set result [::agent::tui::keys::openChannelOriginal $exe]; set fd [open helper-pid w]; puts $fd [pid [lindex $result 0]]; close $fd; return $result}\n')
pid,master,slave,original,out=spawn([tclsh,os.path.join(killui,"agent.tcl"),"--tui","--keys",exe,"ollama","unused","demo"])
try:
    read_until(out,prompt);raw(slave)
    helper=int(open("helper-pid").read().strip())
    os.kill(helper,signal.SIGKILL)
    assert wait(pid)!=0
    restored(slave,original)
    print("PASS helper-only SIGKILL, parent safety-net exact terminal restoration")
finally:cleanup(pid,master,slave,out)

# Actual narrow terminal and a pinned response; the one response is an
# inert local fixture, and only its private key subcommand delegates to
# the real native Agent. F5/F6 and preview commands must not call it.
mock=os.path.join(temporary.name,"mock-agent")
marker=os.path.join(temporary.name,"mock-count")
with open(mock,"w") as f:
    f.write("#!/bin/sh\n")
    f.write('if [ "$1" = "--workspace-wire" ]; then printf x >> "$AGENT_TUI_WORKSPACE_MARKER"; exec "$AGENT_TUI_NATIVE" "$@"; fi\n')
    f.write('if [ "$1" = "--tui-input" ]; then exec "$AGENT_TUI_NATIVE" "$@"; fi\n')
    f.write('printf x >> "$AGENT_TUI_MARKER"\nprintf "reply:"\ncat\n')
os.chmod(mock,0o700)
os.environ["AGENT_TUI_NATIVE"]=exe
os.environ["AGENT_TUI_MARKER"]=marker
workspace_marker=os.path.join(temporary.name,"workspace-count")
os.environ["AGENT_TUI_WORKSPACE_MARKER"]=workspace_marker
pid,master,slave,original,out=spawn([tclsh,launcher,"--tui","--keys",mock,"ollama","unused","demo"],columns=60)
try:
    read_until(out,prompt);raw(slave)
    frame=send(master,b"hello\n",prompt)
    assert b"Agent: reply:hello" in frame
    frame=send(master,b"/preview line 2\n",prompt)
    assert b"2: Agent: reply:hello" in frame
    frame=send(master,b"\x1b[15~",prompt)
    assert b"2: Agent: reply:hello" not in frame
    frame=send(master,b"\x1b[17~",prompt)
    assert b"Agent TUI compact" in frame
    frame=send(master,b"\x1b[15~",prompt)
    assert b"2: Agent: reply:hello" in frame and b"Agent TUI compact" in frame
    os.write(master,b"/quit\n")
    assert wait(pid)==0
    restored(slave,original)
    assert open(marker,"rb").read()==b"x"
    print("PASS 60-column actual stacked key UI, pinned preview persists across F5 and F6, one isolated mock response")
finally:cleanup(pid,master,slave,out)

# Actual local file preview and output follow/pin. The native key helper
# is the only allowed child invocation here; any unexpected prompt would
# create the existing mock marker and fail the test.
os.unlink(marker)
preview_path=os.path.join(temporary.name,"preview with spaces [literal].txt")
original_bytes=("a"*42+"tail-visible\r\nrow-two\r\nrow-three\r\nrow-four\r\nrow-five\r\nrow-six\r\n").encode()
with open(preview_path,"wb") as file: file.write(original_bytes)
fifo=os.path.join(temporary.name,"not-a-file")
os.mkfifo(fifo)
pid,master,slave,original,out=spawn([tclsh,launcher,"--tui","--keys",mock,"ollama","unused","demo"])
try:
    read_until(out,prompt);raw(slave)
    command=("/preview file {"+preview_path+"}\n").encode()
    frame=send(master,command,prompt)
    assert b"File (pinned, read-only)" in frame and b"1: aaaa" in frame
    assert b"tail-visible" not in frame and open(preview_path,"rb").read()==original_bytes
    # Immediate viewport movement must not submit or edit the partial
    # local command. Test split records, hidden pin, and both axes.
    editing=b"> /preview in|"
    send(master,b"/preview in",editing)
    os.write(master,b"\x1b[6")
    frame=send(master,b"~",editing)
    assert b"6: row-six" in frame and b"1: aaaa" not in frame
    frame=send(master,b"\x1b[5~",editing)
    assert b"1: aaaa" in frame and b"tail-visible" not in frame
    frame=send(master,b"\x1b[1;2C",editing)
    assert b"21+ | File" in frame and b"tail-visible" in frame
    frame=send(master,b"\x1b[15~",editing)
    assert b"tail-visible" not in frame
    frame=send(master,b"\x1b[1;2D",editing)
    assert b"tail-visible" not in frame
    frame=send(master,b"\x1b[6~",editing)
    assert b"6: row-six" not in frame
    frame=send(master,b"\x1b[15~",editing)
    assert b"21+ | File" in frame and b"tail-visible" in frame
    frame=send(master,b"\x1b[1;2D",editing)
    assert b"1: aaaa" in frame and b"tail-visible" not in frame
    frame=send(master,b"fo\n",prompt)
    assert b"File snapshot:" in frame and not os.path.exists(marker)
    frame=send(master,b"/preview next\n",prompt)
    assert b"6: row-six" in frame and b"1: aaaa" not in frame
    send(master,b"/preview prev\n",prompt)
    frame=send(master,b"/preview right\n",prompt)
    assert b"21+ | File" in frame and b"tail-visible" in frame
    send(master,b"/preview left\n",prompt)
    frame=send(master,b"/preview goto 3\n",prompt)
    assert b"3: row-three" in frame and b"1: aaaa" not in frame
    frame=send(master,b"/preview goto 20001\n",prompt)
    assert b"3: row-three" in frame and b"Use a file line number" in frame
    frame=send(master,b"/preview find tail-visible\n",prompt)
    assert b"tail-visible" in frame and b"File match at line 1" in frame
    frame=send(master,b"/preview find-next\n",prompt)
    assert b"tail-visible" in frame and b"No further match" in frame
    frame=send(master,b"/preview find row-\n",prompt)
    assert b"row-two" in frame and b"File match at line 2" in frame
    frame=send(master,b"\x1b[15~",prompt)
    assert b"row-two" not in frame
    frame=send(master,b"\x1b[15~",prompt)
    assert b"row-two" in frame
    frame=send(master,b"/preview find-next\n",prompt)
    assert b"row-three" in frame and b"File match at line 3" in frame
    send(master,b"/preview goto 1\n",prompt)
    send(master,b"\x1b[15~",prompt)
    new_bytes=b"new-snapshot\n"
    with open(preview_path,"wb") as file: file.write(new_bytes)
    frame=send(master,b"\x1b[15~",prompt)
    assert b"1: aaaa" in frame and b"new-snapshot" not in frame
    frame=send(master,b"/preview refresh\n",prompt)
    assert b"1: new-snapshot" in frame and open(preview_path,"rb").read()==new_bytes
    frame=send(master,b"/preview find-next\n",prompt)
    assert b"Search a visible file preview first" in frame and b"1: new-snapshot" in frame
    with open(preview_path,"wb") as file: file.write(b"bad\x00file")
    frame=send(master,b"/preview refresh\n",prompt)
    assert b"refresh refused" in frame and b"1: new-snapshot" in frame
    frame=send(master,("/preview file {"+fifo+"}\n").encode(),prompt)
    assert b"File preview refused" in frame and b"1: new-snapshot" in frame
    frame=send(master,b"/status\n",prompt)
    assert b"Tokens n/a" in frame and b"Token usage unavailable" in frame
    frame=send(master,b"/preview follow-output\n",prompt)
    assert b"Live output (follow)" in frame and b"Session:" in frame
    frame=send(master,b"/preview output\n",prompt)
    assert b"Last output (bounded display)" in frame and b"Session:" in frame
    frame=send(master,b"/help\n",prompt)
    assert b"Last output (bounded display)" in frame and b"Session:" in frame
    frame=send(master,b"/preview follow-output\n",prompt)
    assert b"Live output (follow)" in frame and b"TUI preview:" in frame
    frame=send(master,command,prompt)
    assert b"File preview refused" in frame and b"Live output (follow)" in frame
    send(master,b"\x1b[17~",prompt)
    os.write(master,b"/quit\n")
    assert wait(pid)==0
    restored(slave,original)
    assert not os.path.exists(marker)
    assert open(preview_path,"rb").read()==b"bad\x00file"
    print("PASS actual local file snapshot/pin/refresh, vertical/horizontal command and immediate key navigation, unchanged partial input, FIFO refusal, output follow/pin, tokens unavailable, zero mock requests")
finally:cleanup(pid,master,slave,out)
# Workspace actions use the actual native descriptor-relative helper.
# No other mock child request may occur, even on invalid paths.
workspace_root=os.path.join(temporary.name,"read-only workspace")
os.mkdir(workspace_root)
os.mkdir(os.path.join(workspace_root,"nested"))
with open(os.path.join(workspace_root,"nested",">literal"),"wb") as file:
    file.write(("local workspace text \u010d\n"+"x"*120+"needle needle\nlast needle").encode())
os.symlink(temporary.name,os.path.join(workspace_root,"link"))
pid,master,slave,original,out=spawn([tclsh,launcher,"--tui","--keys",mock,"ollama","unused","demo"])
try:
    read_until(out,prompt);raw(slave)
    frame=send(master,("/workspace root {"+workspace_root+"}\n").encode(),prompt)
    assert b"Workspace listing" in frame and b"nested" in frame
    frame=send(master,b"/workspace list nested\n",prompt)
    assert b">literal" in frame
    frame=send(master,b"/workspace preview {nested/>literal}\n",prompt)
    assert b"local workspace text" in frame
    # Search and goto use the retained snapshot, not the now changed file.
    with open(os.path.join(workspace_root,"nested",">literal"),"wb") as file:
        file.write(b"changed on disk")
    frame=send(master,b"/workspace find needle\n",prompt)
    assert b"Workspace match at row 2" in frame and b"needle" in frame
    frame=send(master,b"/workspace find-next\n",prompt)
    assert b"Workspace match at row 2" in frame
    frame=send(master,b"/workspace find-next\n",prompt)
    assert b"Workspace match at row 3" in frame and b"needle" in frame
    frame=send(master,b"/workspace find-next\n",prompt)
    assert b"No further match" in frame
    frame=send(master,b"/workspace goto 1\n",prompt)
    assert b"local workspace text" in frame and b"changed on disk" not in frame
    frame=send(master,b"/workspace goto 99999\n",prompt)
    assert b"Use a workspace row" in frame and b"local workspace text" in frame
    assert open(workspace_marker,"rb").read()==b"xxx"  # root, list, preview only
    frame=send(master,b"/workspace preview link/not-a-file\n",prompt)
    assert b"operation refused" in frame and b"local workspace text" in frame
    frame=send(master,b"\x1b[15~",prompt)
    assert b"local workspace text" not in frame
    frame=send(master,b"\x1b[15~",prompt)
    assert b"local workspace text" in frame
    assert open(workspace_marker,"rb").read()==b"xxxx"  # one explicit refusal
    send(master,b"/workspace clear\n",prompt)
    assert open(workspace_marker,"rb").read()==b"xxxx"
    os.write(master,b"/quit\n")
    assert wait(pid)==0
    restored(slave,original)
    assert not os.path.exists(marker)
    print("PASS actual native workspace listing/preview, literal filename, snapshot-only search/goto, no additional native reads or mock requests")
finally:cleanup(pid,master,slave,out)
temporary.cleanup()
