import http.client
import importlib.util
from pathlib import Path
import tempfile
import threading
import unittest
from http.server import ThreadingHTTPServer


path = Path(__file__).resolve().parents[1] / "tools" / "download.py"
spec = importlib.util.spec_from_file_location("download_page", path)
download = importlib.util.module_from_spec(spec)
spec.loader.exec_module(download)


class DownloadPageTests(unittest.TestCase):
    def test_page_is_utf8_and_links_remain_available(self):
        with tempfile.TemporaryDirectory() as directory:
            previous = download.BASE_DIR
            download.BASE_DIR = directory
            server = ThreadingHTTPServer(("127.0.0.1", 0), download.Handler)
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                connection = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
                connection.request("GET", "/download/")
                response = connection.getresponse()
                self.assertEqual(response.status, 200)
                self.assertIn("Trang tải file đang tắt", response.read().decode("utf-8"))
                Path(directory, ".download_on").touch()
                connection.request("GET", "/download/")
                response = connection.getresponse()
                content = response.read().decode("utf-8")
                self.assertEqual(response.status, 200)
                self.assertIn("Chọn bộ cài phù hợp", content)
                self.assertIn('/download/install.bat', content)
                self.assertIn('/download/install.ps1', content)
                connection.close()
            finally:
                server.shutdown()
                server.server_close()
                thread.join(timeout=5)
                download.BASE_DIR = previous


if __name__ == "__main__":
    unittest.main()
