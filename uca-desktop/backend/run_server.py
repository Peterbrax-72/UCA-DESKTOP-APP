"""Entry point for the packaged app: runs the Flask backend on the port the desktop shell picks."""
import os
import sys
import threading
import time

if getattr(sys, "frozen", False):
    os.chdir(os.path.dirname(sys.executable))

from server import app  # noqa: E402


def _pid_alive(pid):
    if os.name == "nt":
        import ctypes
        handle = ctypes.windll.kernel32.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
        if not handle:
            return False
        code = ctypes.c_ulong()
        ctypes.windll.kernel32.GetExitCodeProcess(handle, ctypes.byref(code))
        ctypes.windll.kernel32.CloseHandle(handle)
        return code.value == 259  # STILL_ACTIVE
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def _exit_with_parent(pid):
    """If the desktop window disappears (crash, task manager), do not linger in the background."""
    while True:
        time.sleep(2)
        if not _pid_alive(pid):
            os._exit(0)


if __name__ == "__main__":
    parent = os.environ.get("UCA_PARENT_PID")
    if parent and parent.isdigit():
        threading.Thread(target=_exit_with_parent, args=(int(parent),), daemon=True).start()
    app.run(
        host="127.0.0.1",
        port=int(os.environ.get("UCA_PORT", "5000")),
        threaded=True,
        debug=False,
        use_reloader=False,
    )
