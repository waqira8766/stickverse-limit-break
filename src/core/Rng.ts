/**
 * Deterministic xorshift128 PRNG. Every simulation subsystem that needs chance
 * receives a fork of the match seed; Math.random never enters the tick loop.
 */
export class Rng {
  private s0: number;
  private s1: number;
  private s2: number;
  private s3: number;

  constructor(seed: number | string = 0x51c7_5e12) {
    const n = typeof seed === 'string' ? Rng.hash(seed) : seed >>> 0 || 0x9e3779b9;
    this.s0 = n || 0x9e3779b9;
    this.s1 = (n ^ 0x243f6a88) >>> 0 || 0x85a308d3;
    this.s2 = (n ^ 0xb7e15162) >>> 0 || 0x13198a2e;
    this.s3 = (n ^ 0xdeadbeef) >>> 0 || 0x03707344;
    for (let i = 0; i < 8; i++) this.nextUint();
  }

  static hash(text: string): number {
    let h = 0x811c9dc5;
    for (let i = 0; i < text.length; i++) {
      h ^= text.charCodeAt(i);
      h = Math.imul(h, 0x01000193);
    }
    return h >>> 0;
  }

  nextUint(): number {
    let t = this.s3;
    const s = this.s0;
    this.s3 = this.s2;
    this.s2 = this.s1;
    this.s1 = s;
    t ^= t << 11;
    t ^= t >>> 8;
    this.s0 = (t ^ s ^ (s >>> 19)) >>> 0;
    return this.s0;
  }

  next(): number {
    return this.nextUint() / 0x1_0000_0000;
  }

  range(min: number, max: number): number {
    return min + (max - min) * this.next();
  }

  int(minInclusive: number, maxExclusive: number): number {
    const span = Math.max(1, maxExclusive - minInclusive);
    return minInclusive + (this.nextUint() % span);
  }

  chance(probability: number): boolean {
    return this.next() < probability;
  }

  pick<T>(items: readonly T[]): T {
    return items[this.int(0, items.length)];
  }

  fork(salt: number | string): Rng {
    return new Rng((this.nextUint() ^ Rng.hash(String(salt))) >>> 0);
  }

  get state(): readonly number[] {
    return [this.s0, this.s1, this.s2, this.s3];
  }
}
