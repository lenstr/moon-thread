import { readString } from "./engine.js";

// Decode each Opus recording once, without an output device. The live AudioContext is
// created synchronously inside the player's first click or key press.
export async function loadSounds(game, assets, checking) {
    const bank = JSON.parse(readString(game, game.moon_sounds()));
    const files = new Set(bank.clips.map((clip) => clip.file));
    const decoder = new OfflineAudioContext(1, 1, 44100);
    const buffers = new Map();
    await Promise.all([...files].map(async (name) => {
        const bytes = await assets.read(name);
        const clip = await decoder.decodeAudioData(bytes.buffer);
        if (clip.numberOfChannels !== 1 || clip.duration < 1) {
            throw new Error(`Не удалось прочитать запись «${name}».`);
        }
        buffers.set(name, clip);
    }));
    return new Soundtrack(bank, buffers, checking);
}

class Soundtrack {
    constructor(bank, buffers, checking) {
        this.limit = bank.voices;
        this.clips = bank.clips;
        this.buffers = buffers;
        this.active = new Set();
        this.muted = false;
        this.context = null;
        if (checking) {
            this.starts = new Uint32Array(this.clips.length);
        }
    }

    async start() {
        if (!this.context) {
            const context = new AudioContext({ latencyHint: "interactive" });
            this.context = context;
            this.master = context.createGain();
            this.master.gain.value = this.muted ? 0 : 1;
            this.master.connect(context.destination);
            if (this.starts) {
                this.probe = context.createAnalyser();
                this.master.connect(this.probe);
            }
            this.gains = this.clips.map((clip) => {
                const gain = context.createGain();
                gain.gain.value = clip.gain;
                gain.connect(this.master);
                return gain;
            });
            this.reset();
        }
        await this.context.resume();
    }

    pause() {
        if (this.context) {
            this.context.suspend().catch(console.warn);
        }
    }

    mute(muted) {
        this.muted = muted;
        if (this.context) {
            this.master.gain.setTargetAtTime(muted ? 0 : 1, this.context.currentTime, .006);
        }
    }

    play(index) {
        if (!this.context || this.active.size >= this.limit) {
            return;
        }
        const clip = this.clips[index];
        const node = this.context.createBufferSource();
        node.buffer = this.buffers.get(clip.file);
        node.loop = clip.loop;
        node.playbackRate.value = clip.rate;
        node.connect(this.gains[index]);
        node.onended = () => {
            this.active.delete(node);
            node.disconnect();
        };
        this.active.add(node);
        node.start();
        if (this.starts) {
            this.starts[index]++;
        }
    }

    events(mask) {
        for (let index = 0; index < this.clips.length; index++) {
            if (mask & (1 << index)) {
                this.play(index);
            }
        }
    }

    reset() {
        for (const voice of this.active) {
            voice.stop();
            voice.disconnect();
        }
        this.active.clear();
        for (let i = 0; i < this.clips.length; i++) {
            if (this.clips[i].loop) {
                this.play(i);
            }
        }
    }

    // Called once by the browser checks, outside the render loop.
    recordings() {
        const result = {};
        for (const [name, buffer] of this.buffers) {
            const samples = buffer.getChannelData(0);
            let energy = 0;
            for (const value of samples) {
                energy += value * value;
            }
            result[name] = {
                length: samples.length,
                rms: Math.sqrt(energy / samples.length),
                seam: Math.abs(samples.at(-1) - samples[0]),
            };
        }
        return result;
    }

    // Only the isolated browser test connects an analyser to the final mix.
    sample() {
        const samples = new Float32Array(this.probe?.fftSize ?? 0);
        this.probe?.getFloatTimeDomainData(samples);
        let energy = 0;
        for (const sample of samples) {
            energy += sample * sample;
        }
        return {
            state: this.context?.state ?? "idle",
            files: this.buffers.size,
            voices: this.active.size,
            starts: Array.from(this.starts),
            rms: Math.sqrt(energy / Math.max(1, samples.length)),
            muted: this.muted,
        };
    }
}
