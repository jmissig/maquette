import * as T from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';

async function compare() {
    const { poses, stages } = await (await fetch('input')).json();
    const renderer = new T.WebGLRenderer({ antialias: true });
    renderer.setSize(2560, 1440);
    const gl = renderer.getContext();
    const ext = gl.getExtension('WEBGL_debug_renderer_info');
    const scene = new T.Scene();
    scene.matrixAutoUpdate = false;
    scene.background = new T.Color(0xeeeae1);
    const sun = new T.DirectionalLight(0xffedcc, 2.4);
    sun.position.set(-8, 14, 7);
    scene.add(sun, new T.HemisphereLight(0xfff7eb, 0xa49b88, 2));
    const loader = new GLTFLoader();
    for (const id of stages) {
        document.body.textContent = id;
        scene.add((await loader.loadAsync(id)).scene);
    }
    scene.updateMatrixWorld(true);
    const camera = new T.OrthographicCamera(-1, 1, 1, -1, 0.01, 5000);
    camera.matrixAutoUpdate = false;
    const results = {
        renderer: gl.getParameter(ext ? ext.UNMASKED_RENDERER_WEBGL : gl.RENDERER),
        samples: gl.getParameter(gl.SAMPLES), runs: []
    };
    const pixel = new Uint8Array(4);
    for (const phase of ['wide', 'close', 'wide', 'close']) {
        const times = [];
        for (const [halfHeight, ...matrix] of poses[phase]) {
            camera.matrix.fromArray(matrix);
            camera.matrixWorldNeedsUpdate = true;
            camera.right = halfHeight * 2560 / 1440;
            camera.left = -camera.right;
            camera.top = halfHeight;
            camera.bottom = -halfHeight;
            camera.updateProjectionMatrix();
            const start = performance.now();
            renderer.render(scene, camera);
            // Force completion, like Maquette's synchronous offscreen benchmark.
            gl.readPixels(1280, 720, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);
            times.push(performance.now() - start);
        }
        if (gl.isContextLost() || gl.getError() !== gl.NO_ERROR) throw Error('Invalid WebGL run');
        results.runs.push({ phase, medianMs: times.slice(4).sort((a, b) => a - b)[10] });
    }
    return JSON.stringify(results);
}
compare().then(result => document.body.textContent = result)
    .catch(error => document.body.textContent = String(error));
