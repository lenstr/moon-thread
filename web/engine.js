import { journal } from "./journal.js";

// Adapt the pinned Odin WebGPU bindings at the browser boundary. The C API
// uses UINT32_MAX for a missing timestamp. WebGPU expects the member omitted.
class BrowserGPU extends odin.WebGPUInterface {
    PassTimestampWritesPtr(pointer) {
        const writes = super.PassTimestampWritesPtr(pointer);
        if (writes?.beginningOfPassWriteIndex === 0xffffffff) {
            delete writes.beginningOfPassWriteIndex;
        }
        if (writes?.endOfPassWriteIndex === 0xffffffff) {
            delete writes.endOfPassWriteIndex;
        }
        return writes;
    }
}

async function openDevice() {
    if (!isSecureContext) {
        throw new Error("Откройте игру через localhost или HTTPS.");
    }
    const adapter = await navigator.gpu?.requestAdapter({ powerPreference: "high-performance" });
    if (!adapter) {
        throw new Error(
            "Нужен WebGPU. Откройте игру в обычном браузере с включённым аппаратным ускорением.",
        );
    }
    const features = adapter.features.has("timestamp-query") ? ["timestamp-query"] : [];
    return adapter.requestDevice({ label: "Лунная нить", requiredFeatures: features });
}

async function instantiate(checking) {
    const memory = new odin.WasmMemoryInterface();
    const gpu = new BrowserGPU(memory);
    const imports = {
        ...odin.setupDefaultImports(memory),
        wgpu: gpu.getInterface(),
        storage: journal(memory, checking),
        browser: { now_ms: () => performance.now() },
    };
    const { instance } = await WebAssembly.instantiateStreaming(fetch("game.wasm"), imports);
    const game = instance.exports;
    memory.setExports(game);
    memory.setMemory(game.memory);
    game._start();
    return { game, gpu };
}

function checkAsset(ok, name) {
    if (!ok) {
        throw new Error(`Не удалось загрузить игровой ресурс «${name}». Обновите страницу.`);
    }
}

class Resources {
    constructor(manifest, progress) {
        this.manifest = manifest;
        this.progress = progress;
        this.total = Object.values(manifest).reduce((sum, entry) => sum + entry.download, 0);
        this.loaded = 0;
    }

    async stream(name) {
        const entry = this.manifest[name];
        checkAsset(entry, name);
        const version = encodeURIComponent(entry.integrity.slice(7, 23));
        try {
            const url = entry.url ?? `assets/${name}.gz?v=${version}`;
            const response = await fetch(url, { integrity: entry.integrity });
            checkAsset(response.ok && response.body, name);
            return response.body.pipeThrough(new DecompressionStream("gzip"));
        } catch (error) {
            console.error(name, error);
            checkAsset(false, name);
        }
    }

    async read(name) {
        const stream = await this.stream(name);
        const bytes = await new Response(stream).arrayBuffer();
        const entry = this.manifest[name];
        checkAsset(bytes.byteLength === entry.size, name);
        this.advance(entry.download);
        return new Uint8Array(bytes);
    }

    advance(bytes) {
        this.loaded += bytes;
        this.progress(this.loaded / this.total);
    }

    // Decode at most one 1 MiB block into the reusable staging area. Bytes
    // from a ReadableStream may straddle any block or vertex boundary.
    async mesh(game, name, index) {
        const stream = await this.stream(name);
        const entry = this.manifest[name];
        const block = game.moon_block_bytes();
        const pointer = game.moon_stage(block);
        checkAsset(pointer, name);
        const staging = new Uint8Array(game.memory.buffer, pointer, block);
        const reader = stream.getReader();
        let buffered = 0;
        let sent = 0;
        for (;;) {
            const { value, done } = await reader.read();
            if (done) {
                break;
            }
            let start = 0;
            while (start < value.length) {
                const count = Math.min(value.length - start, block - buffered);
                staging.set(value.subarray(start, start + count), buffered);
                buffered += count;
                start += count;
                if (buffered === block || sent + buffered === entry.size) {
                    checkAsset(game.moon_mesh(index, buffered), name);
                    sent += buffered;
                    this.advance(entry.download * buffered / entry.size);
                    buffered = 0;
                }
            }
        }
        checkAsset(sent === entry.size && buffered === 0, name);
    }
}

function copyBytes(game, data, target = game.moon_stage) {
    const pointer = target(data.byteLength);
    checkAsset(pointer, "память сцены");
    new Uint8Array(game.memory.buffer, pointer, data.byteLength).set(data);
}

async function loadScene(game, assets, width, height) {
    const [geometry, terrain, plants, font, ...materials] = await Promise.all([
        assets.read("geometry"),
        assets.read("terrain"),
        assets.read("plants"),
        assets.read("interface.atlas"),
        assets.read("material-0"),
        assets.read("material-1"),
        assets.read("material-2"),
    ]);
    // Reserve the largest staging allocation once, then reuse it for textures,
    // blocks of geometry, plant positions and the interface.
    checkAsset(game.moon_stage(font.byteLength), "интерфейс");
    copyBytes(game, geometry, game.moon_geometry);
    copyBytes(game, terrain, game.moon_terrain);
    for (const [index, data] of materials.entries()) {
        copyBytes(game, data);
        checkAsset(game.moon_material(index, data.byteLength), "материалы");
    }
    await assets.mesh(game, "vertices", 0);
    await assets.mesh(game, "indices", 1);
    copyBytes(game, plants);
    checkAsset(game.moon_scene(width, height, plants.byteLength), "океан");
    copyBytes(game, font);
    checkAsset(game.moon_font(font.byteLength), "шрифт");
}

export function readString(game, pointer) {
    if (!pointer) {
        throw new Error("Не удалось прочитать состояние игры.");
    }
    const bytes = new Uint8Array(game.memory.buffer, pointer);
    const end = bytes.indexOf(0);
    return new TextDecoder().decode(bytes.subarray(0, end));
}

export async function loadEngine(width, height, progress, fail, checking) {
    const [device, { game, gpu }, manifest] = await Promise.all([
        openDevice(),
        instantiate(checking),
        fetch("assets.json", { cache: "no-cache" }).then((response) => response.json()),
    ]);
    device.addEventListener("uncapturederror", (event) => fail(event.error));
    device.lost.then((info) => {
        if (info.reason !== "destroyed") {
            fail(new Error("Связь с видеокартой прервана. Обновите страницу, чтобы продолжить."));
        }
    });
    device.pushErrorScope("validation");
    const handle = gpu.devices.create(device);
    const bgra = navigator.gpu.getPreferredCanvasFormat() === "bgra8unorm";
    const timestamps = device.features.has("timestamp-query");
    const opened = game.moon_device(
        handle, bgra, timestamps, manifest.vertices.size, manifest.indices.size,
    );
    checkAsset(opened, "WebGPU");
    const assets = new Resources(manifest, progress);
    await loadScene(game, assets, width, height);
    const error = await device.popErrorScope();
    if (error) {
        throw error;
    }
    return {
        game,
        device,
        assets,
        state: () => JSON.parse(readString(game, game.moon_state())),
    };
}
