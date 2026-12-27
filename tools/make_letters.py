# Code Created by: Zaki Amin Ahmad
# December 27, 2026
# make_letters.py
# Makes the small file with the shapes of the letters in the name, from the free font Anybody

# lets us read what was typed after the command
import sys
# lets us build file paths
from pathlib import Path

# lets us follow the outline of a letter
from fontTools.pens.basePen import BasePen
# lets us open the font
from fontTools.ttLib import TTFont
# lets us pick one weight and one width of the font
from fontTools.varLib.instancer import instantiateVariableFont

# the file we make
TARGET = Path(__file__).parent.parent / "server/assets/js/letters.ts"
# how heavy the letters are
WEIGHT = 800
# the normal width and the widest one, in percent
NORMAL = 100
WIDEST = 150


# writes an outline down as text, like M 0 0 L 10 10 Z
class TextPen(BasePen):
    # starts with nothing
    def __init__(self, glyphs):
        super().__init__(glyphs)
        self.steps = []

    # adds one step, whole numbers are exact enough
    def add(self, name, *points):
        numbers = [str(round(number)) for point in points for number in point]
        self.steps.append(" ".join([name, *numbers]))

    # goes to the start of a line
    def _moveTo(self, point):
        self.add("M", point)

    # draws a straight line
    def _lineTo(self, point):
        self.add("L", point)

    # draws a curve with one helper point
    def _qCurveToOne(self, helper, point):
        self.add("Q", helper, point)

    # draws a curve with two helper points
    def _curveToOne(self, first, second, point):
        self.add("C", first, second, point)

    # goes back to where the line started
    def _closePath(self):
        self.add("Z")


# gives how much room a letter takes, and its shape
def read_letter(font, letter):
    # the name of the letter inside the font
    name = font.getBestCmap()[ord(letter)]
    glyphs = font.getGlyphSet()
    pen = TextPen(glyphs)
    glyphs[name].draw(pen)
    return font["hmtx"][name][0], " ".join(pen.steps)


# makes the file
def main():
    # the font has every width in it, so open it once for each width we need
    normal, widest = (
        instantiateVariableFont(TTFont(sys.argv[1]), {"wght": WEIGHT, "wdth": width})
        for width in (NORMAL, WIDEST)
    )
    lines = []
    # every letter of the name once
    for letter in "Slowrnt":
        room, shape = read_letter(normal, letter)
        lines.append(f'  {letter}: {{ room: {room}, shape: "{shape}" }},')
    # the widest o, it has the same steps as the normal one, so we can make every width between them
    room, shape = read_letter(widest, "o")
    # the same words at the top as in every file
    text = f"""/* Code Created by: Zaki Amin Ahmad
 * December 27, 2026
 * letters.ts
 * The shapes of the letters in the name, made by tools/make_letters.py from the font Anybody
 * The font and these shapes are under the SIL Open Font License, see priv/static/fonts/anybody-OFL.txt
 */

// one letter: how much room it takes, and its outline with y going up from the line it stands on
export interface Shape {{
  room: number
  shape: string
}}

// how many steps high a letter is that is 1 pixel big
export const STEPS = {normal["head"].unitsPerEm}

export const LETTERS: Record<string, Shape> = {{
{chr(10).join(lines)}
}}

// the o when it is as wide as it gets
export const WIDE_O: Shape = {{ room: {room}, shape: "{shape}" }}
"""
    TARGET.write_text(text)
    print(f"wrote {len(text)} characters to {TARGET.name}")


# only run when started by hand
if __name__ == "__main__":
    main()
