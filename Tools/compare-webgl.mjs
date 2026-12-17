// Mac profiling only. Compare the same GLBs and poses, not the site's lighter exports.
import { createServer } from 'node:http';
import { createRequire } from 'node:module';
import { randomUUID } from 'node:crypto';
import { readFileSync, createReadStream, lstatSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const [model, log, webRoot] = process.argv.slice(2);
if (!model || !log || !webRoot) throw Error('Expected package, motion profile log and site-cabin checkout');
const poses = {wide: [], close: []};
for (const line of readFileSync(log, 'utf8').split('\n')) {
    const match = /^pose (wide|close) (.+)$/.exec(line);
    if (match) poses[match[1]].push(JSON.parse(match[2]));
}
for (const path of Object.values(poses)) {
    if (path.length !== 24 || path.some(p => p.length !== 17 || !p.every(Number.isFinite))) {
        throw Error('Expected one motion run with MAQUETTE_PRINT_POSES=1');
    }
}
const { stages } = JSON.parse(readFileSync(join(model, 'manifest.json')));
const files = new Map();
for (const { id, file } of stages) {
    if (id === 'interior' || (id === 'rim' && stages.some(s => s.id === 'surround'))) continue;
    if (!/^[a-z]+$/.test(id) || !/^[\w.-]+\.glb$/.test(file) || !lstatSync(join(model, file)).isFile()) {
        throw Error('Expected regular, self-contained GLB stages');
    }
    files.set(id, join(model, file));
}
if (!files.has('surround')) throw Error('This comparison requires the full site camera range');
const require = createRequire(resolve(webRoot, 'package.json'));
const script = require('esbuild').buildSync({
    entryPoints: [fileURLToPath(new URL('webgl-orbit.js', import.meta.url))],
    nodePaths: [resolve(webRoot, 'node_modules')], bundle: true, write: false
}).outputFiles[0].contents;

const prefix = '/' + randomUUID() + '/';
const server = createServer((req, res) => {
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('Content-Security-Policy', "default-src 'self'; img-src 'self' blob: data:; connect-src 'self' blob: data:");
    if (req.method !== 'GET' || req.headers.host !== server.address().address + ':' + server.address().port ||
        !req.url.startsWith(prefix)) return res.writeHead(404).end();
    const key = req.url.slice(prefix.length);
    if (!key) return res.writeHead(200, {'Content-Type':'text/html'}).end('<body><script src="bench.js"></script>');
    if (key === 'bench.js') return res.writeHead(200, {'Content-Type':'text/javascript'}).end(script);
    if (key === 'input') return res.end(JSON.stringify({ poses, stages: [...files.keys()] }));
    if (!files.has(key)) return res.writeHead(404).end();
    const path = files.get(key);
    res.writeHead(200, {'Content-Type':'model/gltf-binary','Content-Length': lstatSync(path).size});
    createReadStream(path).on('error', () => res.destroy()).pipe(res);
});
server.listen(0, '127.0.0.1', () => console.log('http://127.0.0.1:' + server.address().port + prefix));
setTimeout(() => server.close(), 120_000).unref();
