#!/usr/bin/env python3
"""Hungry Streets local Web build launcher; no publishing, no automatic browser launch."""
import argparse
from pathlib import Path
from functools import partial
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
class GameHandler(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map, ".wasm": "application/wasm", ".pck": "application/octet-stream", ".js": "text/javascript"}
def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, default=Path(__file__).resolve().parent/"output")
    parser.add_argument("--port", type=int, default=8765)
    args=parser.parse_args()
    directory=args.directory.resolve()
    required=["index.html","index.js","index.wasm","index.pck"]
    missing=[f for f in required if not (directory/f).is_file()]
    if missing: parser.error(f"Missing Web export files in {directory}: {', '.join(missing)}")
    with ThreadingHTTPServer(("127.0.0.1",args.port),partial(GameHandler,directory=str(directory))) as server:
        print(f"Open http://127.0.0.1:{server.server_port}/index.html locally. Ctrl+C stops.",flush=True)
        try: server.serve_forever()
        except KeyboardInterrupt: pass
if __name__=="__main__": main()
