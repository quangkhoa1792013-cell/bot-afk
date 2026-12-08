"""Run with the path to a built MCC executable on a Unix host."""

import errno
import fcntl
import os
from pathlib import Path
import pty
import select
import signal
import struct
import sys
import tempfile
import termios
import time
import unittest


CONFIG = """[Main.Advanced]
EnableSentry = false
MinecraftVersion = "1.21.11"
Language = "en_us"

[Console.General]
ConsoleMode = "tui"
Display_Icon_Banner = false
"""
BINARY = None


class TuiTerminalTests(unittest.TestCase):
    def run_mcc(self, reply_to_cursor_query, resize_count=0):
        if BINARY is None:
            self.skipTest("Run this script with the path to a built MCC executable")

        with tempfile.TemporaryDirectory() as directory:
            config = Path(directory) / "tui.ini"
            config.write_text(CONFIG)
            executable = str(BINARY)
            pid, terminal = pty.fork()
            if pid == 0:
                os.chdir(directory)
                os.environ["TERM"] = "xterm-256color"
                fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 120, 0, 0))
                os.execv(executable, [executable, str(config), "TuiTest", "-", "127.0.0.1:1"])

            result = None
            output = b""
            cursor_search = 0
            sent_quit = False
            next_resize = 0
            deadline = time.monotonic() + (20 if resize_count else 10)
            try:
                initial_mode = termios.tcgetattr(terminal)
                while time.monotonic() < deadline:
                    if select.select([terminal], [], [], 0.01 if resize_count else 0.1)[0]:
                        try:
                            output += os.read(terminal, 65536)
                        except OSError as error:
                            if error.errno != errno.EIO:
                                raise

                        while (query := output.find(b"\x1b[6n", cursor_search)) >= 0:
                            cursor_search = query + 4
                            if reply_to_cursor_query:
                                os.write(terminal, b"\x1b[1;1R")

                    if not sent_quit and b"connected to any server" in output.lower():
                        if not resize_count:
                            os.write(terminal, b"/quit\r")
                            sent_quit = True
                        elif time.monotonic() >= next_resize:
                            rows, columns = (14, 62) if resize_count % 2 else (45, 184)
                            size = struct.pack("HHHH", rows, columns, 0, 0)
                            fcntl.ioctl(terminal, termios.TIOCSWINSZ, size)
                            os.write(terminal, f"\x1b[<35;{columns - 1};{rows - 1}M".encode())
                            next_resize = time.monotonic() + 0.025
                            resize_count -= 1

                    child, status = os.waitpid(pid, os.WNOHANG)
                    if child:
                        result = os.waitstatus_to_exitcode(status)
                        break

                self.assertTrue(sent_quit, output[-400:])
                self.assertEqual(0, result, output[-400:])
                self.assertEqual(initial_mode, termios.tcgetattr(terminal))
                self.assertIn('ConsoleMode = "tui"', config.read_text())
                return output
            finally:
                if result is None:
                    os.kill(pid, signal.SIGKILL)
                    os.waitpid(pid, 0)
                os.close(terminal)

    def test_falls_back_when_terminal_does_not_answer(self):
        output = self.run_mcc(reply_to_cursor_query=False)
        self.assertIn(b"using plain console mode for this session", output)
        self.assertNotIn(b"\x1b[?1049h", output)

    def test_tui_exits_and_releases_terminal_modes(self):
        output = self.run_mcc(reply_to_cursor_query=True)
        self.assertIn(b"\x1b[?1049h", output)
        self.assertGreater(output.rfind(b"\x1b[?1049l"), output.rfind(b"\x1b[?1049h"))
        self.assertIn(b";1016;2004l", output)

    def test_tui_accepts_commands_after_resizing_with_mouse_movement(self):
        output = self.run_mcc(reply_to_cursor_query=True, resize_count=100)
        self.assertIn(b"\x1b[?1049h", output)
        self.assertGreater(output.rfind(b"\x1b[?1049l"), output.rfind(b"\x1b[?1049h"))


if __name__ == "__main__":
    BINARY = Path(sys.argv.pop(1)).resolve()
    unittest.main()
