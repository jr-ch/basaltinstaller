"""Local static web server for Basalt Portable; no third-party dependencies."""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class NoCacheHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0')
        self.send_header('Pragma', 'no-cache')
        self.send_header('Expires', '0')
        super().end_headers()

    def send_head(self):
        # Always return fresh content, even if a browser has an old validator.
        for name in ('If-Modified-Since', 'If-None-Match'):
            if name in self.headers:
                del self.headers[name]
        return super().send_head()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('port', type=int)
    args = parser.parse_args()
    web = Path(__file__).resolve().parent / 'web'
    if not (web / 'index.html').is_file():
        parser.error('Missing web/index.html')
    handler = partial(NoCacheHandler, directory=str(web))
    with ThreadingHTTPServer(('127.0.0.1', args.port), handler) as server:
        print(f'Serving {web} on http://127.0.0.1:{args.port}/ (cache disabled)', flush=True)
        server.serve_forever()


if __name__ == '__main__':
    main()
