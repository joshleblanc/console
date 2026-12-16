# Console::PixelFont -- the console's own pixel face, drawn from data.
#
# A 5x7 bitmap face, authored as rows of characters in this file. There is no
# font file to ship and no licence to carry: the glyphs are part of the
# library, which is what makes a low-resolution cart possible with no assets
# at all.
#
# In pixel mode every piece of text -- draw.text, ui.button, ui.label, the
# HUD -- is drawn from this face, at a whole multiple of the glyph cell:
#
#   draw.text 'READY', x: 160, y: 90, role: :title, align: :center
#   draw.text 'score 1200', x: 4, y: 4                 # body: one cell tall
#
# A role maps to a whole number of font scales (8px of type is one 5x7 line,
# 16px is double size), so text always lands on the pixel grid. Bold is drawn
# the way pixel artists draw it: the glyph twice, one pixel apart.
#
# The face covers printable ASCII (32..126). Anything else is skipped, with
# one warning per character, because a glyph that is not in the face cannot
# be invented at runtime.
module Console
  module PixelFont
    extend self

    CELL_W = 5
    CELL_H = 7
    GAP = 1
    LINE_H = 8
    COLS = 16
    FIRST = 32
    LAST = 126
    PITCH_W = CELL_W + GAP
    PITCH_H = CELL_H + GAP
    ROWS = ((LAST - FIRST + 1) / COLS.to_f).ceil

    # One entry per printable ASCII character: seven rows of five cells,
    # '#' is ink and '.' is paper. The first row is the TOP row.
    GLYPHS = {
      ' ' => %w[..... ..... ..... ..... ..... ..... .....],
      '!' => %w[..#.. ..#.. ..#.. ..#.. ..#.. ..... ..#..],
      '"' => %w[.#.#. .#.#. .#.#. ..... ..... ..... .....],
      '#' => %w[.#.#. .#.#. ##### .#.#. ##### .#.#. .#.#.],
      '$' => %w[..#.. .#### #.#.. .###. ..#.# ####. ..#..],
      '%' => %w[##..# ##..# ...#. ..#.. .#... #..## #..##],
      '&' => %w[.##.. #..#. #.#.. .#... #.#.# #..#. .##.#],
      '\'' => %w[..#.. ..#.. .#... ..... ..... ..... .....],
      '(' => %w[...#. ..#.. .#... .#... .#... ..#.. ...#.],
      ')' => %w[.#... ..#.. ...#. ...#. ...#. ..#.. .#...],
      '*' => %w[..... #.#.# .###. ##### .###. #.#.# .....],
      '+' => %w[..... ..#.. ..#.. ##### ..#.. ..#.. .....],
      ',' => %w[..... ..... ..... ..... .##.. ..#.. .#...],
      '-' => %w[..... ..... ..... ##### ..... ..... .....],
      '.' => %w[..... ..... ..... ..... ..... .##.. .##..],
      '/' => %w[....# ...#. ...#. ..#.. .#... .#... #....],
      '0' => %w[.###. #...# #..## #.#.# ##..# #...# .###.],
      '1' => %w[..#.. .##.. ..#.. ..#.. ..#.. ..#.. .###.],
      '2' => %w[.###. #...# ....# ...#. ..#.. .#... #####],
      '3' => %w[##### ...#. ..#.. ...#. ....# #...# .###.],
      '4' => %w[...#. ..##. .#.#. #..#. ##### ...#. ...#.],
      '5' => %w[##### #.... ####. ....# ....# #...# .###.],
      '6' => %w[..##. .#... #.... ####. #...# #...# .###.],
      '7' => %w[##### ....# ...#. ..#.. .#... .#... .#...],
      '8' => %w[.###. #...# #...# .###. #...# #...# .###.],
      '9' => %w[.###. #...# #...# .#### ....# ...#. .##..],
      ':' => %w[..... .##.. .##.. ..... .##.. .##.. .....],
      ';' => %w[..... .##.. .##.. ..... .##.. ..#.. .#...],
      '<' => %w[...#. ..#.. .#... #.... .#... ..#.. ...#.],
      '=' => %w[..... ..... ##### ..... ##### ..... .....],
      '>' => %w[.#... ..#.. ...#. ....# ...#. ..#.. .#...],
      '?' => %w[.###. #...# ....# ...#. ..#.. ..... ..#..],
      '@' => %w[.###. #...# #.### #.#.# #.### #.... .###.],
      'A' => %w[.###. #...# #...# ##### #...# #...# #...#],
      'B' => %w[####. #...# #...# ####. #...# #...# ####.],
      'C' => %w[.###. #...# #.... #.... #.... #...# .###.],
      'D' => %w[####. #...# #...# #...# #...# #...# ####.],
      'E' => %w[##### #.... #.... ####. #.... #.... #####],
      'F' => %w[##### #.... #.... ####. #.... #.... #....],
      'G' => %w[.###. #...# #.... #.### #...# #...# .####],
      'H' => %w[#...# #...# #...# ##### #...# #...# #...#],
      'I' => %w[.###. ..#.. ..#.. ..#.. ..#.. ..#.. .###.],
      'J' => %w[..### ...#. ...#. ...#. ...#. #..#. .##..],
      'K' => %w[#...# #..#. #.#.. ##... #.#.. #..#. #...#],
      'L' => %w[#.... #.... #.... #.... #.... #.... #####],
      'M' => %w[#...# ##.## #.#.# #.#.# #...# #...# #...#],
      'N' => %w[#...# ##..# #.#.# #..## #...# #...# #...#],
      'O' => %w[.###. #...# #...# #...# #...# #...# .###.],
      'P' => %w[####. #...# #...# ####. #.... #.... #....],
      'Q' => %w[.###. #...# #...# #...# #.#.# #..#. .##.#],
      'R' => %w[####. #...# #...# ####. #.#.. #..#. #...#],
      'S' => %w[.#### #.... #.... .###. ....# ....# ####.],
      'T' => %w[##### ..#.. ..#.. ..#.. ..#.. ..#.. ..#..],
      'U' => %w[#...# #...# #...# #...# #...# #...# .###.],
      'V' => %w[#...# #...# #...# #...# #...# .#.#. ..#..],
      'W' => %w[#...# #...# #...# #.#.# #.#.# ##.## #...#],
      'X' => %w[#...# #...# .#.#. ..#.. .#.#. #...# #...#],
      'Y' => %w[#...# #...# .#.#. ..#.. ..#.. ..#.. ..#..],
      'Z' => %w[##### ....# ...#. ..#.. .#... #.... #####],
      '[' => %w[.###. .#... .#... .#... .#... .#... .###.],
      '\\' => %w[#.... .#... .#... ..#.. ...#. ...#. ....#],
      ']' => %w[.###. ...#. ...#. ...#. ...#. ...#. .###.],
      '^' => %w[..#.. .#.#. #...# ..... ..... ..... .....],
      '_' => %w[..... ..... ..... ..... ..... ..... #####],
      '`' => %w[.#... ..#.. ...#. ..... ..... ..... .....],
      'a' => %w[..... ..... .###. ....# .#### #...# .####],
      'b' => %w[#.... #.... ####. #...# #...# #...# ####.],
      'c' => %w[..... ..... .#### #.... #.... #.... .####],
      'd' => %w[....# ....# .#### #...# #...# #...# .####],
      'e' => %w[..... ..... .###. #...# ##### #.... .###.],
      'f' => %w[..##. .#..# .#... ###.. .#... .#... .#...],
      'g' => %w[..... ..... .#### #...# .#### ....# .###.],
      'h' => %w[#.... #.... ####. #...# #...# #...# #...#],
      'i' => %w[..#.. ..... .##.. ..#.. ..#.. ..#.. .###.],
      'j' => %w[...#. ..... ..##. ...#. ...#. #..#. .##..],
      'k' => %w[#.... #.... #..#. #.#.. ##... #.#.. #..#.],
      'l' => %w[.##.. ..#.. ..#.. ..#.. ..#.. ..#.. .###.],
      'm' => %w[..... ..... ##.#. #.#.# #.#.# #...# #...#],
      'n' => %w[..... ..... ####. #...# #...# #...# #...#],
      'o' => %w[..... ..... .###. #...# #...# #...# .###.],
      'p' => %w[..... ..... ####. #...# ####. #.... #....],
      'q' => %w[..... ..... .#### #...# .#### ....# ....#],
      'r' => %w[..... ..... #.##. ##..# #.... #.... #....],
      's' => %w[..... ..... .#### #.... .###. ....# ####.],
      't' => %w[.#... .#... ###.. .#... .#... .#..# ..##.],
      'u' => %w[..... ..... #...# #...# #...# #...# .####],
      'v' => %w[..... ..... #...# #...# #...# .#.#. ..#..],
      'w' => %w[..... ..... #...# #...# #.#.# #.#.# .#.#.],
      'x' => %w[..... ..... #...# .#.#. ..#.. .#.#. #...#],
      'y' => %w[..... ..... #...# #...# .#### ....# .###.],
      'z' => %w[..... ..... ##### ...#. ..#.. .#... #####],
      '{' => %w[...#. ..#.. ..#.. .#... ..#.. ..#.. ...#.],
      '|' => %w[..#.. ..#.. ..#.. ..#.. ..#.. ..#.. ..#..],
      '}' => %w[.#... ..#.. ..#.. ...#. ..#.. ..#.. .#...],
      '~' => %w[..... ..... .#... #.#.# ...#. ..... .....],
    }

    @atlases = {}
    @warned = {}

    # Forget the generated atlases. Console.boot calls this, so a texture
    # built for one cart is not reused by the next.
    def reset!
      @atlases = {}
      @warned = {}
      self
    end

    # The glyph rows for a character, or nil when the face does not have it.
    def glyph(ch)
      GLYPHS[ch]
    end

    def covers?(ch)
      GLYPHS.key? ch
    end

    # The atlas cell [col, row] for a character, or nil.
    def cell(ch)
      return nil unless GLYPHS.key? ch
      i = ch.ord - FIRST
      return nil if i < 0 || i > (LAST - FIRST)
      [(i % COLS).to_i, (i / COLS).to_i]
    end

    # How many font scales a pixel size is: 8px is one line, 16px is two.
    def scale_for(px)
      s = (px.to_f / LINE_H).round
      s < 1 ? 1 : s
    end

    # The size [w, h] a string occupies, in the same unit as `scale`.
    # track adds whole pixels between glyphs; bold adds one pixel per glyph.
    def measure(str, scale = 1, track = 0, bold = false)
      s = scale.to_i
      s = 1 if s < 1
      t = track.to_i
      lines = str.to_s.split("\n")
      lines = [''] if lines.size == 0
      widest = 0
      lines.each do |line|
        n = line.size
        next if n == 0
        w = (n * (CELL_W + GAP + t + (bold ? 1 : 0))) - (GAP + t)
        widest = w if w > widest
      end
      h = (lines.size * LINE_H) - (LINE_H - CELL_H)
      [widest * s, h * s]
    end

    # The atlas texture: every glyph in opaque WHITE, built once and cached.
    # Each glyph sits in its own padded cell so a scaled draw can never bleed a
    # neighbour.
    #
    # The text colour is applied exactly ONCE, as the sprite tint at draw
    # time: a white texel multiplied by a tint IS that tint, so a glyph lands
    # on the exact palette colour. An atlas pre-coloured AND tinted would
    # multiply the colour by itself and put every glyph off the palette.
    def atlas(args)
      cached = @atlases['white']
      return cached if cached
      sym = :console_pxfont_white
      w = COLS * PITCH_W
      h = ROWS * PITCH_H
      pa = args.pixel_array sym
      pa.width = w
      pa.height = h
      pa.pixels.fill 0, 0, w * h
      ink = Sprites.rgba [255, 255, 255], 255
      GLYPHS.each do |ch, rows|
        c = cell ch
        next if c.nil?
        ox = c[0] * PITCH_W
        oy = c[1] * PITCH_H
        y = 0
        while y < CELL_H
          row = rows[y].to_s
          x = 0
          while x < CELL_W
            if row[x, 1] == '#'
              pa.pixels[((oy + y) * w) + ox + x] = ink
            end
            x += 1
          end
          y += 1
        end
      end
      @atlases['white'] = sym
      sym
    end

    # Warn once per character the face cannot draw.
    def note_missing(ch)
      return if @warned[ch]
      @warned[ch] = true
      Console.warn "pixel font: no glyph for '#{ch}'"
    end
  end
end
