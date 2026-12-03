// Development server for the web app (ARCHITECTURE.md §1 "Web app": no dev-server dependency).
// Serves apps/web/ at / and the repository's shared/ folder, read-only, at /shared/, so tests
// can load the shared fixtures. Listens on 127.0.0.1 only. Usage: node tools/serve.mjs [port]
import { createServer } from "node:http";
import { createReadStream } from "node:fs";
import { stat } from "node:fs/promises";
import { extname, join, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";

const webRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));
const sharedRoot = resolve(webRoot, "../../shared");
const port = Number(process.argv[2] ?? process.env.PORT ?? 4360);

const types = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".map": "application/json; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".webmanifest": "application/manifest+json; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
  ".heic": "image/heic",
  ".glsl": "text/plain; charset=utf-8",
  ".ts": "text/plain; charset=utf-8",
};

/** Maps a URL path to a file under one of the two roots, or null if it falls outside them. */
function fileFor(pathname) {
  const [root, rest] = pathname.startsWith("/shared/")
    ? [sharedRoot, pathname.slice("/shared/".length)]
    : [webRoot, pathname.slice(1)];
  const file = resolve(join(root, rest));
  return file === root || file.startsWith(root + sep) ? file : null;
}

const server = createServer(async (req, res) => {
  if (req.method !== "GET" && req.method !== "HEAD") {
    res.writeHead(405, { Allow: "GET, HEAD" }).end();
    return;
  }
  let pathname;
  try {
    pathname = decodeURIComponent(new URL(req.url ?? "/", "http://localhost").pathname);
  } catch {
    res.writeHead(400).end();
    return;
  }
  if (pathname === "/") {
    res.writeHead(302, { Location: "/app/" }).end();
    return;
  }
  let file = fileFor(pathname);
  try {
    if (file && (await stat(file)).isDirectory()) file = join(file, "index.html");
    const info = file ? await stat(file) : null;
    if (!file || !info?.isFile()) throw new Error("not found");
    res.writeHead(200, {
      "Content-Type": types[extname(file).toLowerCase()] ?? "application/octet-stream",
      "Content-Length": info.size,
      "Cache-Control": "no-store",
    });
    if (req.method === "HEAD") res.end();
    else createReadStream(file).pipe(res);
  } catch {
    res.writeHead(404, { "Content-Type": "text/plain; charset=utf-8" }).end("Not found\n");
  }
});

server.listen(port, "127.0.0.1", () => {
  console.log(`Sphaera web: http://127.0.0.1:${port}/`);
});
