// Real-time audio-thread PCM collector for Songbook Chromatic Tuner.
// Emits exact 1024-sample mono float32 hops (matching Android AudioRecord and
// Linux parec) via zero-copy transferable ArrayBuffers, eliminating main-thread
// setInterval jitter and duplicate overlapping frames.
class SongbookTunerWorkletProcessor extends AudioWorkletProcessor {
  constructor() {
    super();
    this._hopSize = 1024;
    this._buf = new Float32Array(this._hopSize);
    this._offset = 0;
  }

  process(inputs) {
    const input = inputs && inputs[0];
    const channel = input && input[0];
    if (!channel || channel.length === 0) {
      return true;
    }

    let readPos = 0;
    while (readPos < channel.length) {
      const remaining = this._hopSize - this._offset;
      const toCopy = Math.min(remaining, channel.length - readPos);
      this._buf.set(channel.subarray(readPos, readPos + toCopy), this._offset);
      this._offset += toCopy;
      readPos += toCopy;

      if (this._offset >= this._hopSize) {
        const out = this._buf;
        this.port.postMessage(out, [out.buffer]);
        this._buf = new Float32Array(this._hopSize);
        this._offset = 0;
      }
    }
    return true;
  }
}

registerProcessor('songbook-tuner-processor', SongbookTunerWorkletProcessor);
