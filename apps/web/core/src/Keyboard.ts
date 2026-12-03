/** An arrow key (camera.md §7). Adapters map `KeyboardEvent.key` to these. */
export type ArrowKey = "left" | "right" | "up" | "down";

/** The turn direction from the arrow keys held (camera.md §7): each axis is −1, 0 or +1.
 * x is to the right and y is up. */
export class KeyDirection {
  readonly x: -1 | 0 | 1;
  readonly y: -1 | 0 | 1;

  static readonly none = new KeyDirection(0, 0);

  private constructor(x: number, y: number) {
    this.x = KeyDirection.unit(x);
    this.y = KeyDirection.unit(y);
    Object.freeze(this);
  }

  /** Values outside −1…+1 are clamped, so a direction never turns faster than `KEY_TURN_RATE`. */
  static create(x: number, y: number): KeyDirection {
    return new KeyDirection(x, y);
  }

  /** Held keys count as 1 and released keys as 0, so opposite keys cancel. */
  static fromHeld(held: ReadonlySet<ArrowKey>): KeyDirection {
    const count = (key: ArrowKey): number => (held.has(key) ? 1 : 0);
    return new KeyDirection(count("right") - count("left"), count("up") - count("down"));
  }

  get isNone(): boolean {
    return this.x === 0 && this.y === 0;
  }

  equals(other: KeyDirection): boolean {
    return this.x === other.x && this.y === other.y;
  }

  private static unit(value: number): -1 | 0 | 1 {
    if (!Number.isFinite(value) || value === 0) return 0;
    return value > 0 ? 1 : -1;
  }
}

/** A "+" or "−" key step (camera.md §7). */
export type KeyZoom = "zoomIn" | "zoomOut";

export const KeyZoom = Object.freeze({
  /** Maps the character a key produced (`KeyboardEvent.key`): "+" and "=" zoom in; "-" and "−"
   * zoom out. Anything else is null, so the adapter doesn't swallow it. */
  fromCharacter(character: string): KeyZoom | null {
    switch (character) {
      case "+":
      case "=":
        return "zoomIn";
      case "-":
      case "−":
        return "zoomOut";
      default:
        return null;
    }
  },
});
