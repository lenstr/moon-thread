import { loadSounds } from "./audio.js";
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

async function openDevice(mobile) {
    if (!isSecureContext) {
        throw new Error("Откройте игру через localhost или HTTPS.");
    }
    const gpu = navigator.gpu;
    if (!gpu) {
        const android = /Android/.test(navigator.userAgent);
        const suggestion = android
            ? "Попробуйте открыть игру в Chrome или Brave на этом телефоне."
            : "Откройте игру в браузере с поддержкой WebGPU и аппаратным ускорением.";
        throw new Error("Браузер не предоставляет WebGPU. " + suggestion);
    }

    // The browser may still be restarting its GPU process after a background
    // tab is brought back. Retry without an adapter hint or optional timers.
    let found = false;
    for (const delay of [0, 400, 1200]) {
        if (delay) {
            await new Promise(resolve => setTimeout(resolve, delay));
        }
        try {
            const options = mobile || delay ? {} : { powerPreference: "high-performance" };
            const adapter = await gpu.requestAdapter(options);
            if (!adapter) {
                continue;
            }
            found = true;
            const timestamps = !delay && adapter.features.has("timestamp-query");
            return await adapter.requestDevice({
                label: "Лунная нить",
                requiredFeatures: timestamps ? ["timestamp-query"] : [],
            });
        } catch (error) {
            console.warn("WebGPU", error);
        }
    }
    if (found) {
        throw new Error("WebGPU не смог открыть графическое устройство. Попробуйте ещё раз.");
    }
    throw new Error("WebGPU доступен, но браузер не нашёл графический адаптер. " +
        "Закройте другие тяжёлые вкладки и повторите попытку.");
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

function reconnect(signal, attempt) {
    return new Promise(resolve => {
        function resume() {
            clearTimeout(timer);
            window.removeEventListener("online", resume);
            signal.removeEventListener("abort", resume);
            resolve();
        }
        const delay = navigator.onLine ? 400 * attempt : 15000;
        const timer = setTimeout(resume, delay);
        window.addEventListener("online", resume, { once: true });
        signal.addEventListener("abort", resume, { once: true });
    });
}

// A mobile connection can drop mid-block. Resume the immutable compressed
// response at the byte already delivered to the verifier, keeping both the
// hash block and the gzip decoder alive. A server may ignore Range and send
// 200, in which case consume the duplicate prefix without publishing it.
function download(name, url, entry) {
    const abort = new AbortController();
    let reader;
    let offset = 0;
    let skip = 0;
    let retries = 0;

    async function open() {
        const headers = offset ? { Range: "bytes=" + offset + "-" } : {};
        const response = await fetch(url, { signal: abort.signal, headers });
        checkAsset(response.ok && response.body, name);
        if (response.status === 206) {
            const range = "bytes " + offset + "-" + (entry.download - 1) + "/" + entry.download;
            checkAsset(response.headers.get("Content-Range") === range, name);
            skip = 0;
        } else {
            checkAsset(response.status === 200, name);
            skip = offset;
        }
        return response.body.getReader();
    }

    return new ReadableStream({
        async pull(controller) {
            while (!abort.signal.aborted) {
                try {
                    reader ??= await open();
                    const { value, done } = await reader.read();
                    if (done) {
                        if (offset !== entry.download) {
                            throw new TypeError("Incomplete response");
                        }
                        controller.close();
                        return;
                    }
                    const omit = Math.min(skip, value.byteLength);
                    skip -= omit;
                    if (omit < value.byteLength) {
                        offset += value.byteLength - omit;
                        controller.enqueue(omit ? value.subarray(omit) : value);
                        return;
                    }
                } catch (error) {
                    if (abort.signal.aborted) {
                        return;
                    }
                    // Fetch reports network failures as TypeError. A failed
                    // status or hash check must not be retried as a disconnect.
                    if (!(error instanceof TypeError) || retries >= 2 || offset >= entry.download) {
                        checkAsset(false, name);
                    }
                    reader = undefined;
                    retries++;
                    await reconnect(abort.signal, retries);
                }
            }
        },
        cancel() {
            abort.abort();
        },
    });
}

// Fetch integrity buffers the entire response, including the largest mesh.
// Split only the verification work. Each file still uses one HTTP request
// and only checked bytes can reach the gzip decoder or the graphics device.
function checkedBlocks(name, entry, advance) {
    const { blocks, block_bytes: size, download } = entry;
    checkAsset(size > 0 && size <= 1024 * 1024 && blocks.length === Math.ceil(download / size), name);
    let remaining = download;
    let index = 0;
    let block = new Uint8Array(Math.min(size, remaining));
    let offset = 0;
    return new TransformStream({
        async transform(bytes, controller) {
            checkAsset(bytes.byteLength <= remaining, name);
            advance(bytes.byteLength);
            let start = 0;
            while (start < bytes.length) {
                const count = Math.min(block.length - offset, bytes.length - start);
                block.set(bytes.subarray(start, start + count), offset);
                start += count;
                offset += count;
                remaining -= count;
                if (offset === block.length) {
                    const digest = await crypto.subtle.digest("SHA-256", block);
                    const encoded = btoa(String.fromCharCode(...new Uint8Array(digest)));
                    checkAsset(encoded === blocks[index], name);
                    controller.enqueue(block);
                    index++;
                    block = new Uint8Array(Math.min(size, remaining));
                    offset = 0;
                }
            }
        },
        flush() {
            checkAsset(remaining === 0 && index === blocks.length, name);
        },
    });
}

class Resources {
    constructor(manifest, progress) {
        this.manifest = manifest;
        this.progress = progress;
        this.total = Object.values(manifest).reduce((sum, entry) => sum + entry.download, 0);
        this.loaded = 0;
        this.progressFrame = 0;
        this.models = Object.keys(manifest).filter(name => manifest[name].mesh);
        this.vertexBytes = 0;
        for (const name of this.models) {
            const { mesh } = manifest[name];
            checkAsset(mesh.offset === this.vertexBytes && mesh.bytes > 0, name);
            this.vertexBytes += mesh.bytes;
        }
    }

    async stream(name) {
        const entry = this.manifest[name];
        checkAsset(entry, name);
        const version = encodeURIComponent(entry.integrity.slice(7, 23));
        try {
            const url = entry.url ?? `assets/${name}.bin?v=${version}`;
            let stream;
            if (entry.blocks) {
                const verify = checkedBlocks(name, entry, bytes => this.advance(bytes));
                stream = download(name, url, entry).pipeThrough(verify);
            } else {
                const response = await fetch(url, { integrity: entry.integrity });
                checkAsset(response.ok && response.body, name);
                stream = response.body;
                this.advance(entry.download);
            }
            if (entry.encoding === "gzip") {
                return stream.pipeThrough(new DecompressionStream("gzip"));
            }
            return stream;
        } catch (error) {
            console.error(name, error);
            checkAsset(false, name);
        }
    }

    async read(name) {
        const stream = await this.stream(name);
        const bytes = await new Response(stream).arrayBuffer();
        checkAsset(bytes.byteLength === this.manifest[name].size, name);
        return new Uint8Array(bytes);
    }

    // The collision pages belong to the simulation, survive a device
    // reset, and have their own final destination in the Wasm heap.
    async terrain(game, signal) {
        const entry = this.manifest.terrain;
        if (!entry) {
            return;
        }
        const target = game.moon_terrain(entry.size);
        checkAsset(target, "terrain");
        const reader = (await this.stream("terrain")).getReader();
        let written = 0;
        try {
            for (;;) {
                const { done, value } = await reader.read();
                signal.throwIfAborted();
                if (done) {
                    break;
                }
                checkAsset(written + value.length <= entry.size, "terrain");
                new Uint8Array(game.memory.buffer, target + written, value.length).set(value);
                written += value.length;
            }
            checkAsset(written === entry.size, "terrain");
        } finally {
            reader.cancel().catch(() => {});
        }
    }

    advance(bytes) {
        this.loaded += bytes;
        if (!this.progressFrame) {
            this.progressFrame = requestAnimationFrame(() => {
                this.progressFrame = 0;
                this.progress(this.loaded, this.total);
            });
        }
    }

    // Three streams overlap network latency while bounding partial blocks.
    // No task yields between a write to shared Wasm memory and its upload.
    async meshes(game, signal) {
        const names = [...this.models, "indices"];
        const next = names.values();
        const worker = async () => {
            const block = new Uint8Array(game.moon_block_bytes());
            for (const name of next) {
                await this.mesh(game, name, block, signal);
            }
        };
        await Promise.all([worker(), worker(), worker()]);
    }

    async mesh(game, name, staging, signal) {
        signal.throwIfAborted();
        const stream = await this.stream(name);
        signal.throwIfAborted();
        const entry = this.manifest[name];
        const index = name === "indices" ? 1 : 0;
        const { offset, copies, step } = entry.mesh ?? { offset: 0, copies: 1, step: 0 };
        // Advance within one model. Wasm applies the instance stride
        // separately, including for the final partial block of each copy.
        let modelBytes = 0;
        for await (const packet of meshPackets(stream, staging, entry, name, signal)) {
            signal.throwIfAborted();
            copyBytes(game, packet);
            if (entry.mesh?.procedural) {
                const bytes = game.moon_reef(
                    packet.length, offset + modelBytes, entry.mesh.bytes - modelBytes,
                );
                checkAsset(bytes > 0, name);
                modelBytes += bytes;
            } else {
                const ok = game.moon_mesh(
                    index, packet.length, offset + modelBytes, entry.size, copies, step,
                );
                checkAsset(ok, name);
                modelBytes += packet.length;
            }
        }
        checkAsset(modelBytes * copies === (entry.mesh?.bytes ?? entry.size), name);
    }
}

// A reef packet has a four-byte length followed by complete shapes.
// Ordinary mesh blocks have a fixed size except for the last one.
// Network reads can split either type, even inside a length prefix.
async function* meshPackets(stream, staging, entry, name, signal) {
    const reader = stream.getReader();
    const cancel = () => reader.cancel().catch(() => {});
    signal.addEventListener("abort", cancel, { once: true });
    const header = new DataView(staging.buffer, 0, 4);
    let buffered = 0;
    let consumed = 0;
    let prefix = entry.mesh?.procedural;
    let target = prefix ? 4 : Math.min(staging.length, entry.size);
    try {
        for (;;) {
            const { value, done } = await reader.read();
            signal.throwIfAborted();
            if (done) {
                break;
            }
            let start = 0;
            while (start < value.length) {
                checkAsset(consumed < entry.size, name);
                const count = Math.min(value.length - start, target - buffered);
                staging.set(value.subarray(start, start + count), buffered);
                buffered += count;
                consumed += count;
                start += count;
                if (buffered < target) {
                    continue;
                }
                if (prefix) {
                    target = header.getUint32(0, true);
                    checkAsset(target > 0 && target <= staging.length && consumed + target <= entry.size, name);
                    prefix = false;
                } else {
                    yield staging.subarray(0, buffered);
                    prefix = entry.mesh?.procedural;
                    target = prefix ? 4 : Math.min(staging.length, entry.size - consumed);
                }
                buffered = 0;
            }
        }
        checkAsset(consumed === entry.size && buffered === 0, name);
    } finally {
        signal.removeEventListener("abort", cancel);
        cancel();
    }
}

function copyBytes(game, data, target = game.moon_stage) {
    const pointer = target(data.byteLength);
    checkAsset(pointer, "память сцены");
    new Uint8Array(game.memory.buffer, pointer, data.byteLength).set(data);
}

// Decode one sheet per material. Copy the original sRGB-filtered levels
// straight to WebGPU without reading pixels back through a canvas or Wasm.
async function loadTexture(device, assets, name, signal) {
    const data = await assets.read(name);
    signal.throwIfAborted();
    const { header, regions } = assets.manifest[name];
    const blob = new Blob([data.subarray(header)], { type: "image/webp" });
    const bitmap = await createImageBitmap(blob, {
        colorSpaceConversion: "none",
        premultiplyAlpha: "none",
    });
    try {
        signal.throwIfAborted();
        const [, , width, height] = regions[0];
        const texture = device.createTexture({
            label: name,
            size: [width, height],
            format: header ? "rgba8unorm" : "rgba8unorm-srgb",
            mipLevelCount: regions.length,
            usage: GPUTextureUsage.COPY_DST | GPUTextureUsage.TEXTURE_BINDING |
                GPUTextureUsage.RENDER_ATTACHMENT,
        });
        for (const [level, [x, y, w, h]] of regions.entries()) {
            checkAsset(w === Math.max(1, width >> level) && h === Math.max(1, height >> level) &&
                x + w <= bitmap.width && y + h <= bitmap.height, name);
            device.queue.copyExternalImageToTexture(
                { source: bitmap, origin: [x, y] },
                { texture, mipLevel: level },
                [w, h],
            );
        }
        return { view: texture.createView(), metrics: data.slice(0, header) };
    } finally {
        bitmap.close();
    }
}

async function loadScene(game, gpu, device, assets, width, height, mobile) {
    // Keep Wasm memory stable while vertices are uploaded. Only the mesh
    // stream writes to the staging buffer until the network phase finishes.
    const capacity = Math.max(game.moon_block_bytes(), assets.manifest.plants.size);
    checkAsset(game.moon_stage(capacity), "память сцены");
    const upload = new AbortController();
    const texture = name => loadTexture(device, assets, name, upload.signal);
    const materials = [0, 1, 2].map(index => texture("material-" + index));
    const [geometry, plants, atlas, textures] = await Promise.all([
        assets.read("geometry"),
        assets.read("plants"),
        texture("interface.atlas"),
        Promise.all(materials),
        assets.terrain(game, upload.signal),
        assets.meshes(game, upload.signal),
    ]).catch(error => {
        // A failed texture can race a retry while the old mesh stream is
        // still writing into the same reusable Wasm staging buffer.
        upload.abort();
        throw error;
    });
    copyBytes(game, geometry, game.moon_geometry);
    for (const [index, { view }] of textures.entries()) {
        checkAsset(game.moon_material(index, gpu.textureViews.create(view)), "материалы");
    }
    copyBytes(game, plants);
    checkAsset(game.moon_scene(width, height, plants.byteLength, mobile), "океан");
    copyBytes(game, atlas.metrics);
    const atlasView = gpu.textureViews.create(atlas.view);
    checkAsset(game.moon_font(atlas.metrics.byteLength, atlasView), "интерфейс");
}

export function readString(game, pointer) {
    if (!pointer) {
        throw new Error("Не удалось прочитать состояние игры.");
    }
    const bytes = new Uint8Array(game.memory.buffer, pointer);
    const end = bytes.indexOf(0);
    return new TextDecoder().decode(bytes.subarray(0, end));
}

export async function loadEngine(width, height, progress, fail, lost, checking, mobile) {
    const [device, { game, gpu }, manifest] = await Promise.all([
        openDevice(mobile),
        instantiate(checking),
        fetch("assets.json", { cache: "no-cache" }).then(response => response.json()),
    ]);
    checkAsset(manifest.terrain, "terrain");
    // Voice downloads are optional and must not affect loading progress,
    // device recovery or the time it takes to enter the water.
    const stories = [];
    for (const [name, entry] of Object.entries(manifest)) {
        if (entry.narrator !== undefined) {
            const version = encodeURIComponent(entry.integrity.slice(7, 23));
            const url = entry.url ?? `assets/${name}.bin?v=${version}`;
            stories[entry.narrator] = { url, integrity: entry.integrity };
            delete manifest[name];
        }
    }
    const engine = {
        game,
        device: null,
        sound: null,
        state: () => JSON.parse(readString(game, game.moon_state())),
        async restore(width, height, light) {
            if (engine.device) {
                const previous = engine.device;
                engine.device = null;
                game.moon_release_device();
                previous.destroy();
            }
            // The audio bank and the live game belong to this page, not the
            // device. Only upload scene resources from the same release.
            const scene = Object.fromEntries(
                Object.entries(manifest).filter(([name]) => name !== "terrain" && !name.endsWith(".wav")),
            );
            const assets = new Resources(scene, progress);
            await attach(await openDevice(light), assets, width, height, light);
        },
    };

    async function attach(device, assets, width, height, light) {
        engine.device = device;
        let initializing = true;
        let interrupted;
        device.addEventListener("uncapturederror", event => {
            if (initializing) {
                interrupted = event.error;
            } else if (engine.device === device) {
                fail(event.error);
            }
        });
        device.lost.then(() => {
            if (initializing) {
                // Finish any upload already touching the shared staging buffer
                // before making a manual retry available.
                interrupted = new Error("Связь с WebGPU прервалась при загрузке. Попробуйте ещё раз.");
            } else if (engine.device === device) {
                lost();
            }
        });
        device.pushErrorScope("validation");
        const handle = gpu.devices.create(device);
        const bgra = navigator.gpu.getPreferredCanvasFormat() === "bgra8unorm";
        const timestamps = device.features.has("timestamp-query");
        const opened = game.moon_device(
            handle, bgra, timestamps, assets.vertexBytes, manifest.indices.size,
        );
        checkAsset(opened, "WebGPU");
        await loadScene(game, gpu, device, assets, width, height, light);
        const error = await device.popErrorScope();
        if (interrupted || error) {
            throw interrupted ?? error;
        }
        initializing = false;
    }

    const assets = new Resources(manifest, progress);
    const bank = JSON.parse(readString(game, game.moon_sounds()));
    bank.stories = stories;
    bank.voiceResult = game.moon_voice_result;
    const scene = attach(device, assets, width, height, mobile);
    const audio = loadSounds(bank, assets, checking).catch(error => {
        console.warn(error);
        return null;
    });
    const [, sound] = await Promise.all([scene, audio]);
    engine.sound = sound;
    return engine;
}
