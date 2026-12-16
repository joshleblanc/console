# Console::Pixel -- a deliberately low-resolution mode for the whole cart.
#
# A cart opts in with ONE call, in `setup`:
#
#   pixel_mode 320, 180          # 320x180 logical pixels, drawn 4x on 1280x720
#   pixel_mode 256, 144          # 5x
#   pixel_mode 640, 360          # 2x
#
# From then on every coordinate a cart writes is a LOGICAL pixel:
#
#   * positions and sizes snap to whole logical pixels, so nothing lands
#     between two pixels and nothing is blurred by the renderer;
#   * the logical screen is multiplied by the largest integer scale that fits
#     the window and centred, so a logical pixel is always a square block of
#     identical screen pixels;
#   * text is drawn from the console's own pixel face (Console::PixelFont);
#   * every colour resolves through the fixed sixteen-colour palette below, so
#     panels, text, particles and sprites cannot drift apart;
#   * sprites are drawn nearest-neighbour, so a 16x16 grid stays crisp at 4x.
#
# Nothing here runs unless a cart asks for it: with pixel mode off, every
# helper in the console behaves exactly as it did before.
#
# The palette is the point. Sixteen named colours, one shared table:
#
#   ink night plum wine rust gold lime forest teal sky sea rose sand bone
#   steel slate
#
# The console's own colour tokens (:dark, :panel, :accent, :text ...) are
# aliased onto it, so `Style.get(:accent)` and `color: :accent` mean a
# pixel-palette colour in pixel mode. A cart can swap either layer:
#
#   pixel_palette swap: { accent: :gold }              # retarget a token
#   pixel_palette colors: { gold: [255, 208, 64] }     # retune a colour
module Console
  module Pixel
    extend self

    DEFAULT_W = 320
    DEFAULT_H = 180

    # The sixteen. Chosen as a ramp rather than as sixteen random hues: a dark
    # base (ink, night, slate), a mid set (plum, wine, rust, forest, teal, sea,
    # steel) and a bright set (gold, lime, sky, rose, sand, bone), so a cart
    # can build a readable value ladder out of them.
    COLORS = {
      ink:    [13, 12, 24],
      night:  [34, 32, 64],
      plum:   [86, 40, 88],
      wine:   [140, 44, 60],
      rust:   [196, 88, 44],
      gold:   [240, 176, 56],
      lime:   [160, 216, 72],
      forest: [44, 120, 72],
      teal:   [32, 148, 140],
      sky:    [72, 176, 232],
      sea:    [40, 88, 184],
      rose:   [236, 104, 152],
      sand:   [244, 216, 168],
      bone:   [248, 244, 232],
      steel:  [120, 128, 152],
      slate:  [64, 68, 92]
    }

    # Every Console::Palette colour, mapped onto the sixteen, so a cart that
    # never mentions the pixel palette still cannot escape it.
    ALIASES = {
      black: :ink, white: :bone, gray: :steel, dark: :ink,
      panel: :night, panel_d: :ink, panel_hi: :slate,
      border: :steel, edge: :sand, selection: :sea,
      accent: :sky, accent2: :gold,
      good: :lime, warn: :gold, bad: :rose,
      text: :bone, muted: :steel, shadow: :ink
    }

    # Style tokens in pixel mode. Sizes are LOGICAL pixels: a pointer target
    # of 12 is 12 logical pixels, which is 48 screen pixels at 4x.
    TOKENS = {
      text: :bone, muted: :steel,
      panel: :night, panel_d: :ink, panel_hi: :slate,
      border: :steel, edge: :sand, selection: :sea,
      accent: :sky, accent2: :gold,
      surface: :night, surface_raised: :slate, on_surface: :bone,
      shadow: false,
      pad: 2, row_h: 12, row_gap: 2, radius: 0,
      elevation: { low: 0, mid: 0, high: 0 },
      target: { pointer: 12, primary: 14 },
      ui_sounds: true
    }

    # The type ramp in pixel mode. px is a multiple of the 8px glyph cell, so
    # every role is a whole number of font scales: 8 is one pixel-font line,
    # 16 is a double-size heading, 32 is a wordmark.
    TYPE = {
      display: { px: 32, track: 0, weight: :bold },
      title:   { px: 24, track: 0, weight: :bold },
      heading: { px: 16, track: 0, weight: :bold },
      body:    { px: 8,  track: 0, weight: :regular },
      small:   { px: 8,  track: 0, weight: :regular },
      caption: { px: 8,  track: 1, weight: :regular }
    }

    # A logical screen that answers both grid.w and grid[:w], because the
    # layout helpers are written against DragonRuby's grid object.
    class Grid
      attr_accessor :w, :h

      def initialize(w, h)
        @w = w
        @h = h
      end

      def [](key)
        key == :w ? @w : (key == :h ? @h : nil)
      end

      def to_h
        { w: @w, h: @h }
      end
    end

    class << self
      attr_reader :width, :height, :scale, :origin_x, :origin_y
    end

    @on = false
    @width = DEFAULT_W
    @height = DEFAULT_H
    @scale = 1
    @origin_x = 0
    @origin_y = 0
    @colors = {}
    @aliases = {}

    # Back to the shipped palette. Console.boot calls this, so one cart cannot
    # leave its swaps behind for the next.
    def reset!
      @colors = {}
      COLORS.each { |k, v| @colors[k] = v.dup }
      @aliases = {}
      ALIASES.each { |k, v| @aliases[k] = v }
      self
    end

    def on?
      @on
    end

    # Turn pixel mode on for a logical resolution. The scale is the largest
    # integer that fits the window on both axes; what is left over is
    # letterboxed, centred, and left as the background colour.
    def enable(width = DEFAULT_W, height = DEFAULT_H, options = {})
      w = width.to_i
      h = height.to_i
      w = DEFAULT_W if w < 1
      h = DEFAULT_H if h < 1
      fit w, h
      @on = true
      Console.debug "pixel mode #{w}x#{h} at #{@scale}x (#{@origin_x},#{@origin_y})" if Console.respond_to?(:debug)
      self
    end

    # Re-fit the scale and origin to the window as it is now. Cheap, and it
    # keeps a resized window from leaving a stale letterbox.
    def refit
      return self unless @on
      fit @width, @height
      self
    end

    def disable
      @on = false
      self
    end

    # The logical screen: what a cart's coordinates are measured against.
    def grid
      Grid.new @width, @height
    end

    def logical_w
      @width
    end

    def logical_h
      @height
    end

    # --- coordinates ------------------------------------------------------

    # A logical rect -> a device rect, every edge snapped to a whole logical
    # pixel and then multiplied by the integer scale.
    def to_screen(r)
      s = @scale
      { x: @origin_x + (r[:x].round * s),
        y: @origin_y + (r[:y].round * s),
        w: r[:w].round * s,
        h: r[:h].round * s }
    end

    # One logical coordinate -> device.
    def sx(x)
      @origin_x + (x.round * @scale)
    end

    def sy(y)
      @origin_y + (y.round * @scale)
    end

    # Device -> logical, for pointer input: the logical pixel UNDER the point.
    def to_logical(x, y)
      [((x - @origin_x) / @scale).floor, ((y - @origin_y) / @scale).floor]
    end

    # --- colour -----------------------------------------------------------

    # The palette colour for a name, or nil when this is not a palette colour.
    # Arrays and hashes pass through, so an explicit [r, g, b] still works --
    # it is simply off-palette, which is the cart's choice to make.
    def rgb(color)
      return nil unless @on
      return color if color.is_a?(Array)
      if color.is_a?(Hash)
        c = [color[:r] || 255, color[:g] || 255, color[:b] || 255]
        c << color[:a] if color[:a]
        return c
      end
      return nil unless color.is_a?(Symbol) || color.is_a?(String)
      key = color.to_sym
      target = @aliases[key]
      target = key if target.nil?
      return target if target.is_a?(Array)
      value = @colors[target.to_sym]
      return value if value
      # A console colour with no alias keeps its own value rather than
      # silently turning white.
      legacy = Console::Palette::COLORS[key]
      legacy.nil? ? nil : legacy.dup
    end

    # Retune the palette:
    #
    #   pixel_palette swap: { accent: :gold }
    #   pixel_palette colors: { gold: [255, 208, 64] }
    def palette(options = {})
      return self unless options.is_a?(Hash)
      if options[:colors]
        options[:colors].each do |name, value|
          key = name.to_sym
          if value.is_a?(Array)
            @colors[key] = value.dup
          else
            resolved = @colors[value.to_sym]
            @colors[key] = resolved.dup if resolved
          end
        end
      end
      if options[:swap]
        options[:swap].each { |name, value| @aliases[name.to_sym] = value }
      end
      self
    end

    # A colour name after aliasing: what a token points at once a cart has
    # swapped it. Console::Style uses this, so a swap reaches every helper
    # that takes its default from a token and not only an explicit colour.
    def token(name)
      return name unless name.is_a?(Symbol) || name.is_a?(String)
      target = @aliases[name.to_sym]
      target.nil? ? name : target
    end

    # The value a Style token takes in pixel mode: the shipped token table
    # with a cart's swap applied to the KEY first (swap: { accent: :gold }
    # retargets the token itself), then to the colour that table names
    # (swap: { sky: :gold } retargets the colour). Console::Style.get reads
    # this, so a swap reaches every helper that takes its default from a
    # token and not only the ones given an explicit colour.
    def style(key)
      value = TOKENS[key]
      return value unless value.is_a?(Symbol)
      aliased = (key.is_a?(Symbol) || key.is_a?(String)) ? @aliases[key.to_sym] : nil
      token(aliased.nil? ? value : aliased)
    end

    # A state tint: the palette colour nearest to a blend of `base` towards
    # `toward`, never `base` itself. A small blend snaps straight back to the
    # colour it tints, and a hover that is the same swatch as the resting
    # state is not a state.
    def tint(base, toward, amount)
      b = rgb(base) || base
      t = rgb(toward) || toward
      return b unless b.is_a?(Array) && t.is_a?(Array)
      mixed = [((b[0] * (1 - amount)) + (t[0] * amount)).to_i,
               ((b[1] * (1 - amount)) + (t[1] * amount)).to_i,
               ((b[2] * (1 - amount)) + (t[2] * amount)).to_i]
      nearest mixed, except: b
    end

    def colors
      out = {}
      @colors.each { |k, v| out[k] = v.dup }
      out
    end

    def names
      @colors.keys
    end

    def aliases
      @aliases.dup
    end

    # The palette colour nearest to an [r, g, b]. This is what a colour the
    # console blends itself (a gradient band, a hover tint) snaps to in pixel
    # mode, so the result is always one of the sixteen.
    #
    #   Pixel.nearest rgb, except: Pixel.rgb(:gold)   # never that colour
    def nearest(rgb, options = {})
      skip = nil
      if options[:except]
        e = options[:except]
        single = e.is_a?(Array) && (e[0].is_a?(Integer) || e[0].is_a?(Float))
        skip = single ? [e] : e
      end
      best = nil
      best_d = nil
      @colors.each do |_, c|
        next if skip && skip.include?(c)
        dr = c[0] - rgb[0].to_i
        dg = c[1] - rgb[1].to_i
        db = c[2] - rgb[2].to_i
        d = (dr * dr) + (dg * dg) + (db * db)
        if best_d.nil? || d < best_d
          best_d = d
          best = c
        end
      end
      best.nil? ? rgb : best.dup
    end

    private

    # The largest integer scale that fits, and the centred origin left over.
    def fit(w, h)
      grid = device_grid
      sx = (grid.w / w).to_i
      sy = (grid.h / h).to_i
      s = sx < sy ? sx : sy
      s = 1 if s < 1
      @width = w
      @height = h
      @scale = s
      @origin_x = ((grid.w - (w * s)) / 2).to_i
      @origin_y = ((grid.h - (h * s)) / 2).to_i
      self
    end

    def device_grid
      args = Console.args if Console.respond_to?(:args)
      if args && args.respond_to?(:grid)
        g = args.grid
        Grid.new g.w, g.h
      else
        Grid.new 1280, 720
      end
    end

    reset!
  end
end
