// A Steam Deck button as Steam's controller state reports it: one bit of
// ulButtons ("lower") or ulUpperButtons ("upper"). Default R4 = upper bit 10 (guess, learnable).
export type Binding = { word: "lower" | "upper"; bit: number; label: string };

export const DEFAULT_BINDING: Binding = { word: "upper", bit: 10, label: "R4" };

export type ButtonState = { ulButtons: number; ulUpperButtons: number };

const bitSet = (value: number, bit: number) => Math.floor(value / 2 ** bit) % 2 === 1;

export const isPressed = (s: ButtonState, b: Binding) =>
  bitSet(b.word === "upper" ? s.ulUpperButtons : s.ulButtons, b.bit);

/** The first bit pressed in `now` that was not pressed in `before`, for "assign a button". */
export function newlyPressed(before: ButtonState, now: ButtonState): Binding | null {
  for (const word of ["lower", "upper"] as const) {
    const key = word === "upper" ? "ulUpperButtons" : "ulButtons";
    for (let bit = 0; bit < 53; bit++) {
      if (bitSet(now[key], bit) && !bitSet(before[key], bit)) {
        return { word, bit, label: KNOWN[`${word}:${bit}`] ?? `${word} ${bit}` };
      }
    }
  }
  return null;
}

// Names for the bits we are fairly sure of; anything else shows as "word bit".
const KNOWN: Record<string, string> = {
  "lower:0": "R2", "lower:1": "L2", "lower:2": "R1", "lower:3": "L1",
  "lower:4": "Y", "lower:5": "B", "lower:6": "X", "lower:7": "A",
  "lower:12": "View", "lower:14": "Menú", "lower:15": "L5", "lower:16": "R5",
  "upper:9": "L4", "upper:10": "R4",
};
