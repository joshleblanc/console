# Console::PixelSprite -- sprites written as a character grid.
#
# No image file and no image model: a sprite is rows of characters plus a
# palette that says what each character is. The grid is rasterised once into a
# real 1x texture, and every draw is an integer multiple of that texture with
# nearest-neighbour filtering, so a pixel is always a square block of identical
# screen pixels.
#
#   pixel_sprite :hero, [
#     '..xxxx..',
#     '.xooooo.',
#     'xoooooox',
#     'xoooooox',
#     '.xooooo.',
#     '..xxxx..'
#   ], palette: { 'x' => :ink, 'o' => :sky }
#
#   draw_sprite :hero, x: 40, y: 60            # 8x6 logical pixels
#   draw_sprite :hero, x: 40, y: 60, scale: 2  # 16x12, still crisp
#
# The first row is the TOP row, the way a sprite is drawn on paper. A full
# stop and a space are always transparent and never need a palette entry.
#
# Multi-frame sprites are one name with several grids:
#
#   pixel_sprite :hero_run, frames: [grid_a, grid_b, grid_c],
#                palette: { 'x' => :ink, 'o' => :sky }
#   draw_sprite :hero_run, x: 40, y: 60, frame: 1
#
# A palette swap makes a variant without redrawing the grid -- the same
# pixels in another colour, which is how one cart gets a red enemy and a
# green one from one sprite:
#
#   pixel_sprite :hero_hurt, from: :hero, swap: { 'o' => :wine }
#   pixel_sprite :hero_gold, from: :hero, swap: { sky: :gold }   # by colour name
#
# Colours are pixel-palette names (:sky, :gold, ...), the console's own colour
# tokens (:accent, :text), or an explicit [r, g, b]. In pixel mode every one of
# them resolves through the sixteen-colour palette, so a cart's sprites cannot
# drift away from its panels and text.
#
# Rotation is deliberately not supported: a rotated pixel grid resamples into
# mush. Draw pre-drawn frames instead, or flip (flip_horizontally: true is
# exact and stays crisp).
module Console
  module PixelSprite
    extend self

    TRANSPARENT = 0x00000000

    class << self
      attr_reader :defs
    end

    @defs = {}
    @textures = {}
    @pixel_textures = {}

    # Forget every sprite. Console.boot calls this, so one cart's grids cannot
    # leak into the next.
    def reset!
      @defs = {}
      @textures = {}
      @pixel_textures = {}
      self
    end

    # Define a sprite. grid is an Array of row Strings, one String with
    # newlines, or nil when the options carry frames: / from:.
    def define(args, name, grid = nil, options = {})
      options = grid if grid.is_a?(Hash)
      options ||= {}
      key = name.to_s

      if options[:from]
        return variant(args, name, options[:from], options[:swap] || {})
      end

      frames = if options[:frames]
                 options[:frames]
               elsif grid.nil?
                 []
               else
                 [grid]
               end
      palette = normalize_palette options[:palette]
      build(args, key, frames, palette)
    end

    # A variant of an existing sprite: same grids, different colours.
    def variant(args, name, from, swap = {})
      src = @defs[from.to_s]
      if src.nil?
        Console.warn "pixel_sprite #{name}: no sprite named #{from} to swap"
        return nil
      end
      palette = {}
      src[:palette].each { |ch, color| palette[ch] = color }
      swap.each do |from_key, to_color|
        k = from_key.to_s
        if k.size == 1
          palette[k] = to_color
        else
          # A colour NAME: every character painted in that colour changes.
          # The palette may hold a console token (:accent) or an explicit
          # [r, g, b], so the name is compared with what each entry RESOLVES
          # to rather than with how it was written -- and a swap that matches
          # nothing warns instead of silently doing nothing.
          want = color_key(from_key)
          hits = []
          palette.each { |ch, color| hits << ch if color_key(color) == want }
          if hits.size == 0
            Console.warn "pixel_sprite #{name}: no character painted #{from_key} to swap"
          end
          hits.each { |ch| palette[ch] = to_color }
        end
      end
      build(args, name.to_s, src[:frames], palette)
    end

    # --- queries ----------------------------------------------------------

    def defined?(name)
      @textures.key? name.to_s
    end

    def names
      @textures.keys
    end

    # The texture symbol for a frame of a sprite, or nil when it is not a
    # pixel sprite.
    def texture(name, frame = nil)
      list = @textures[name.to_s]
      return nil unless list
      i = frame.nil? ? 0 : frame.to_i
      i = 0 if i < 0
      i = list.size - 1 if i >= list.size
      list[i]
    end

    def frame_count(name)
      list = @textures[name.to_s]
      list ? list.size : 0
    end

    def framed?(name)
      frame_count(name) > 1
    end

    # True for a texture (or a sprite name) this module generated, which is
    # what makes the draw layer pick nearest-neighbour filtering for it.
    def pixel?(path)
      return false if path.nil?
      return true if @pixel_textures.key? path
      defined?(path)
    end

    def size(name)
      d = @defs[name.to_s]
      d ? [d[:w], d[:h]] : nil
    end

    # The palette a sprite was defined with, as { char => colour }.
    def palette_of(name)
      d = @defs[name.to_s]
      d ? d[:palette].dup : nil
    end

    private

    # What a colour resolves to, as [r, g, b]: a palette name, a console
    # token and an explicit [r, g, b] that name the same colour compare equal.
    def color_key(color)
      h = Palette.to_hash color
      [h[:r], h[:g], h[:b]]
    end

    def build(args, key, frames, palette)
      grids = frames.map { |f| rows_of(f) }.reject { |rows| rows.size == 0 }
      if grids.size == 0
        Console.warn "pixel_sprite #{key}: no grid"
        return nil
      end
      w = 0
      h = 0
      grids.each do |rows|
        rows.each { |row| w = row.size if row.size > w }
        h = rows.size if rows.size > h
      end

      symbols = []
      grids.each_with_index do |rows, i|
        sym = :"console_px_#{key}_#{i}"
        rasterize args, sym, rows, w, h, palette, key
        Sprites.register_generated sym, w, h
        @pixel_textures[sym] = true
        symbols << sym
      end

      @defs[key] = { frames: grids, palette: palette, w: w, h: h }
      @textures[key] = symbols
      # The first frame answers to the sprite's own name, so draw.sprite
      # path: :hero and Sprites.size(:hero) work like any other texture.
      Sprites.register_alias key, symbols[0]
      key.to_sym
    end

    # Rows of characters. A String is split on newlines, an Array is used as
    # it stands; a CRLF file must not leave a stray return on the last row.
    def rows_of(grid)
      return [] if grid.nil?
      rows = if grid.is_a?(String)
               grid.split("\n")
             elsif grid.is_a?(Array)
               grid.map { |r| r.to_s }
             else
               []
             end
      rows.map { |r| r.gsub("\r", '') }
    end

    def normalize_palette(palette)
      out = {}
      return out if palette.nil?
      palette.each { |ch, color| out[ch.to_s] = color }
      out
    end

    def rasterize(args, sym, rows, w, h, palette, key)
      pa = args.pixel_array sym
      pa.width = w
      pa.height = h
      pa.pixels.fill TRANSPARENT, 0, w * h
      cache = {}
      warned = {}
      y = 0
      while y < h
        row = y < rows.size ? rows[y].to_s : ''
        x = 0
        while x < row.size
          ch = row[x, 1]
          unless cache.key? ch
            cache[ch] = resolve_char(ch, palette, key, warned)
          end
          value = cache[ch]
          pa.pixels[(y * w) + x] = value if value
          x += 1
        end
        y += 1
      end
      pa
    end

    # The packed RGBA for one character, or nil for transparent.
    def resolve_char(ch, palette, key, warned)
      return nil if ch == '.' || ch == ' '
      color = palette[ch]
      if color.nil?
        unless warned[ch]
          warned[ch] = true
          Console.warn "pixel_sprite #{key}: no palette colour for '#{ch}'"
        end
        return nil
      end
      rgb = color.is_a?(Array) ? color : Console::Palette.to_a(color)
      Sprites.rgba rgb, 255
    end
  end
end
