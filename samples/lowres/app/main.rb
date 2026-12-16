# ART: a lantern-lit cave -- ink-black rock, one gold lantern, teal water and
#      a small hooded walker in a rose cloak; calm, clear, low-resolution.
#
# The pixel-mode sample. It uses no image file and no audio file:
#
#   * every sprite is a character grid plus a palette (pixel_sprite)
#   * the whole cart runs at 320x180 logical pixels, drawn 4x (pixel_mode)
#   * text is the console's own pixel face
#   * the music is a tune written as data (tune), played through music
#
# Capture it with:
#
#   ./bin/look lowres
TITLE = 'lantern cave'

class Lowres
  # --- sprite grids ------------------------------------------------------
  #
  # The first row is the TOP row. '.' is transparent; every other character
  # is looked up in the sprite's palette.

  WALK_A = [
    '..kkkk..',
    '.krrrrk.',
    '.krssrk.',
    '.krsbrk.',
    '.krrrrk.',
    'krrrrrrk',
    'krrkkrrk',
    'krrrrrrk',
    '.krrrrk.',
    '.kk..kk.',
    '.kk..kk.',
    'kkk..kkk'
  ]

  WALK_B = [
    '..kkkk..',
    '.krrrrk.',
    '.krssrk.',
    '.krsbrk.',
    '.krrrrk.',
    'krrrrrrk',
    'krrkkrrk',
    'krrrrrrk',
    '.krrrrk.',
    '..kkkk..',
    '.kk..kk.',
    '.kk..kk.'
  ]

  LANTERN_OFF = [
    '..kk..',
    '.kkkk.',
    '.kssk.',
    '.kssk.',
    '.kssk.',
    '.kssk.',
    '.kkkk.',
    '..kk..'
  ]

  LANTERN_ON = [
    '..kk..',
    '.kkkk.',
    '.kggk.',
    'kgylgk',
    'kgylgk',
    '.kggk.',
    '.kkkk.',
    '..kk..'
  ]

  CRYSTAL = [
    '..tt..',
    '.tsst.',
    '.tsst.',
    'tsstst',
    'tststt',
    '.tstt.',
    '.tttt.',
    '..tt..'
  ]

  SLIME_A = [
    '..kkkkkk..',
    '.kggggggk.',
    'kggbggbggk',
    'kggggggggk',
    'kggggggggk',
    '.kkkkkkkk.'
  ]

  SLIME_B = [
    '..........',
    '.kkkkkkkk.',
    'kggbggbggk',
    'kggggggggk',
    'kggggggggk',
    'kkkkkkkkkk'
  ]

  def self.assets
    {}
  end

  # Called once, when the console boots.
  def setup
    # One call turns the whole cart into a 320x180 pixel-art game. Every
    # coordinate below is a logical pixel from here on.
    pixel_mode 320, 180
    # The console's accent token is the lantern's gold in this cart.
    pixel_palette swap: { accent: :gold }

    pixel_sprite :walker, frames: [WALK_A, WALK_B],
                 palette: { 'k' => :ink, 'r' => :rose, 's' => :sand, 'b' => :bone }
    pixel_sprite :lantern, frames: [LANTERN_OFF, LANTERN_ON],
                 palette: { 'k' => :ink, 's' => :slate, 'g' => :gold,
                             'y' => :sand, 'l' => :bone }
    pixel_sprite :crystal, CRYSTAL,
                 palette: { 't' => :teal, 's' => :sky }
    pixel_sprite :slime, frames: [SLIME_A, SLIME_B],
                 palette: { 'k' => :ink, 'g' => :lime, 'b' => :bone }
    # A palette swap: the same slime in wine, with no second grid.
    pixel_sprite :slime_wine, from: :slime, swap: { 'g' => :wine }

    # Music written as data: tempo, one pattern per voice, and a loop point
    # in sixteenth-note steps. The first bar plays once, the second repeats.
    tune :overworld,
         bpm: 132,
         lead:  'e5:2 g5:2 e5:2 c5:2 d5:2 e5:2 g5:4 ' \
                'e5:2 g5:2 e5:2 c5:2 d5:2 f5:2 e5:4',
         arp:   'c4:2 e4:2 g4:2 e4:2 c4:2 e4:2 g4:2 e4:2 ' \
                'a3:2 c4:2 e4:2 c4:2 f3:2 a3:2 c4:2 a3:2',
         bass:  'c3:4 g2:4 c3:4 g2:4 a2:4 e2:4 f2:4 g2:4',
         drums: 'k:4 h:4 s:4 h:4 k:4 k:4 s:4 h:4',
         loop: 16
    tune :depths,
         bpm: 96,
         lead:  'a4:4 c5:4 e5:4 d5:4',
         bass:  'a2:8 f2:8',
         drums: 'k:4 .:4 s:4 .:4'

    @lit = false
    @tune = :overworld

    scene :cave, CaveScene, transition: :fade, duration: 12
    music :overworld
  end

  class CaveScene
    TUNES = { overworld: 'OVERWORLD 132 BPM', depths: 'DEPTHS 96 BPM' }
    # The lantern hangs on the left, where its cord runs down between two
    # stalactites and never crosses the text block.
    LANTERN_X = 28
    LANTERN_Y = 92

    def enter
      @lit = false
      @tune = :overworld
    end

    def render
      t = Kernel.tick_count

      # The cave: a night wall, an ink ceiling, teal water and a slate floor.
      draw.rect x: 0, y: 0, w: 320, h: 180, color: :night
      draw.rect x: 0, y: 0, w: 320, h: 22, color: :teal
      draw.rect x: 0, y: 22, w: 320, h: 14, color: :slate
      draw.rect x: 0, y: 35, w: 320, h: 1, color: :steel
      # Water glints drift one pixel at a time, in the open water above and
      # below the button row rather than under it.
      i = 0
      while i < 6
        gx = ((i * 61) + (t / 6)) % 320
        gy = (i % 2 == 0 ? 19 : 0) + (i % 3)
        draw.rect x: gx, y: gy, w: 6, h: 1, color: :sky
        i += 1
      end
      # Stalactites hang from the ceiling as hard-edged triangles.
      draw.triangle [0, 180], [26, 180], [13, 150], :ink
      draw.triangle [270, 180], [320, 180], [295, 142], :ink
      draw.triangle [40, 180], [64, 180], [52, 164], :ink

      # The lantern's stepped glow: three hard discs in palette colours, which
      # is what a pixel artist draws instead of a soft gradient.
      if @lit
        draw.circle x: LANTERN_X, y: LANTERN_Y, r: 20, color: :plum
        draw.circle x: LANTERN_X, y: LANTERN_Y, r: 14, color: :wine
        draw.circle x: LANTERN_X, y: LANTERN_Y, r: 8, color: :rust
      end
      draw.rect x: LANTERN_X, y: 100, w: 1, h: 80, color: :ink
      draw_sprite :lantern, x: LANTERN_X - 6, y: 84, scale: 2,
                  frame: (@lit ? 1 : 0)

      draw_sprite :crystal, x: 14, y: 36, scale: 2
      draw_sprite :crystal, x: 292, y: 36, scale: 2
      draw_sprite :walker, x: 70, y: 36, scale: 2, frame: ((t / 14) % 2)
      draw_sprite :slime, x: 226, y: 36, scale: 2, frame: ((t / 20) % 2)
      draw_sprite :slime_wine, x: 254, y: 36, scale: 2, frame: ((t / 20) % 2)

      # Type: one title, one line of body, one caption.
      draw.text 'LANTERN CAVE', x: 160, y: 146, align: :center, role: :title
      draw.text 'Light the lantern to open the gate.', x: 160, y: 134,
                align: :center, role: :body
      draw.text "NOW PLAYING  #{TUNES[@tune]}", x: 160, y: 123,
                align: :center, role: :caption, color: :gold

      # The sixteen-colour palette this whole screen is drawn from.
      names = Console::Pixel.names
      i = 0
      while i < names.size
        draw.rect x: (96 + (i * 8)), y: 172, w: 6, h: 6, color: names[i]
        i += 1
      end

      # Runtime buttons: the same ui.button a desktop cart uses, drawn in
      # logical pixels with the pixel face.
      ui.button x: 52, y: 4, w: 104, h: 14, text: 'LIGHT LANTERN', id: 'light',
               primary: true, on_click: ->(_id) { toggle_lantern }
      ui.button x: 164, y: 4, w: 104, h: 14, text: 'SWAP TUNE', id: 'tune',
               on_click: ->(_id) { swap_tune }
    end

    def toggle_lantern
      @lit = !@lit
      sfx :coin if @lit
      duck 0.4, duration: 0.6
      burst x: LANTERN_X, y: LANTERN_Y, count: 10, color: %i[gold sand rust], speed: 1.6,
            life: 22, gravity: 0.04, size: 2
    end

    def swap_tune
      @tune = (@tune == :overworld ? :depths : :overworld)
      music @tune, crossfade: 0.8
    end
  end
end
