# Console::Draw -- the rendering helper layer.
#
# Thin, predictable sugar over args.outputs. Every method returns the rect it
# drew (or the measured text rect), so calls can be chained or fed into
# hit-testing without recomputing geometry.
#
# Every method accepts either absolute pixel coordinates (`x:`, `y:`) or a
# fractional `place:` spec relative to the current bounds rect. Bounds are set
# with `within`, which restores itself afterwards.
#
#   draw.within(panel_rect) do
#     draw.text 'READY', place: { x: 0.0, y: 1.0, anchor_y: 1.0 }
#     draw.panel place: { x: 0.5, y: 0.5, w: 200, h: 40,
#                         anchor_x: 0.5, anchor_y: 0.5 }
#   end
module Console
  class Draw
    attr_reader :args
    attr_accessor :camera

    def initialize(args)
      @args = args
      @bounds_stack = []
      @camera = nil
    end

    def outputs
      @args.outputs
    end

    # --- bounds management -----------------------------------------------

    def bounds
      @bounds_stack.size > 0 ? @bounds_stack.last : default_bounds
    end

    def default_bounds
      grid = @args.grid
      { x: 0, y: 0, w: grid.w, h: grid.h }
    end

    # Evaluate the block with `r` as the current bounds. Restores the previous
    # bounds even if the block raises, so a cart bug cannot corrupt later draws.
    def within(r)
      @bounds_stack.push r
      begin
        yield self
      ensure
        @bounds_stack.pop
      end
    end

    # Resolve a position spec into a concrete rect.
    #
    # Two coordinate systems, chosen by the presence of `place:`:
    #
    #   draw.rect x: 10, y: 20, w: 30, h: 40
    #     -> absolute screen pixels (the common case)
    #
    #   draw.rect place: { x: 0.5, y: 0.5, w: 30, h: 40,
    #                      anchor_x: 0.5, anchor_y: 0.5 }
    #     -> fractions of the current bounds rect
    #
    # Keeping these distinct is deliberate: an absolute x of 10 must never be
    # reinterpreted as "10 times the bounds width".
    def resolve(spec)
      # World space in, screen space out. This is the single choke point where
      # the camera offset and zoom are applied, so every primitive gets them for
      # free -- and because `transform` is a no-op with no active camera, a
      # world drawn without camera.apply renders exactly as before.
      transform resolve_raw(spec)
    end

    # Geometry only: turns a spec into absolute pixels WITHOUT the camera.
    # Primitives that consume another primitive's already-resolved rect must
    # emit directly rather than feed it back through resolve, or the camera
    # offset gets applied twice. Those callers use emit_rect/emit_border.
    def resolve_raw(spec)
      spec ||= {}
      if spec[:place]
        inner = spec[:place]
        base = bounds
        # Inside `place:`, x/y/w/h are all FRACTIONS of the bounds rect:
        #
        #   draw.rect place: { x: 0.5, y: 0.5, w: 0.25, h: 0.1,
        #                      anchor_x: 0.5, anchor_y: 0.5 }
        #
        # A top-level w:/h: overrides with ABSOLUTE pixels, which is what
        # sprites and text need:
        #
        #   draw.sprite place: { x: 0.5, y: 0.5, anchor_x: 0.5,
        #                       anchor_y: 0.5 }, w: 32, h: 32
        w = inner[:w].nil? ? spec[:w] : base[:w] * inner[:w]
        h = inner[:h].nil? ? spec[:h] : base[:h] * inner[:h]
        if spec[:fill]
          w = base[:w] if w.nil?
          h = base[:h] if h.nil?
        end
        Geom.place(base,
                   x: inner[:x] || 0.0,
                   y: inner[:y] || 0.0,
                   w: w || 0, h: h || 0,
                   anchor_x: inner[:anchor_x] || 0.0,
                   anchor_y: inner[:anchor_y] || 0.0)
      else
        # `top:` anchors to the top of the screen, which is how UI is normally
        # specified; `y:` stays bottom-left, which is how worlds are.
        if spec[:top]
          Geom.anchored_top spec[:x] || 0.0, spec[:top],
                            spec[:w] || 0, spec[:h] || 0, @args.grid
        else
          { x: spec[:x] || 0.0,
            y: spec[:y] || 0.0,
            w: spec[:w] || 0,
            h: spec[:h] || 0 }
        end
      end
    end

    # Map world coordinates to screen when a camera is active. Without a
    # camera this is a no-op, so screen-space and world-space drawing share
    # one code path.
    #
    # NOTE: camera zoom scales rect geometry but not font size. Labels keep
    # their pixel size so HUD text stays legible at any zoom.
    def transform(r)
      return r unless @camera && @camera.active?
      off = @camera.current_offset
      zoom = @camera.zoom
      return r if zoom == 1.0 && off[:x] == 0 && off[:y] == 0
      cx = @args.grid.w / 2.0
      cy = @args.grid.h / 2.0
      { x: ((r[:x] - off[:x]) * zoom) + (cx * (1.0 - zoom)),
        y: ((r[:y] - off[:y]) * zoom) + (cy * (1.0 - zoom)),
        w: r[:w] * zoom,
        h: r[:h] * zoom }
    end

    # --- primitives ------------------------------------------------------

    # A filled rectangle.
    #
    # DragonRuby 7.21 deprecates `outputs.solids` in favour of a sprite whose
    # path is :solid, so that is what we emit -- same pixels, one collection,
    # and solids share the sprite pipeline's texture caching.
    def rect(spec = {})
      color = spec[:color] || :white
      alpha = spec[:alpha]
      emit_rect resolve(strip_color(spec)), color, alpha
    end

    # An unfilled rectangle, drawn `thickness` times inset.
    def border(spec = {}, thickness = 1)
      color = spec[:color] || Style.get(:border)
      alpha = spec[:alpha]
      emit_border resolve(strip_color(spec)), color, alpha, thickness
    end

    # A panel: filled background plus a 1px border.
    def panel(spec = {})
      color = spec[:color] || Style.get(:panel)
      alpha = spec[:alpha]
      border_color = spec[:border_color]
      r = resolve spec
      emit_rect r, color, alpha
      if r[:w] > 2 && r[:h] > 2
        edge_alpha = alpha ? [alpha, 100].min : 100
        emit_rect({ x: r[:x] + 1, y: r[:y] + r[:h] - 2,
                    w: r[:w] - 2, h: 1 },
                  Style.get(:edge), edge_alpha)
      end
      emit_border r, border_color || Style.get(:border), alpha
      r
    end

    # Draw a sprite. If w/h are omitted the texture's natural size is used,
    # which is what you want for pixel-art.
    def sprite(spec = {})
      path = spec[:path]
      crop = nil
      # A Symbol that is not a generated texture is a sprite *name*; resolve it
      # so carts can write draw.sprite path: :hero without ceremony.
      if path.is_a?(Symbol)
        unless Sprites.generated?(path)
          # A name that is a tile in a sheet carries its crop with it, so
          # drawing the name draws that tile and not the whole sheet.
          crop = Sprites.crop path
          path = Sprites.path path
        end
      elsif path.is_a?(String)
        # A path written by hand is cart-relative, exactly as it is everywhere
        # else in the API.
        path = Assets.resolve path
      end
      spec = apply_crop spec, crop
      color = spec[:color]
      alpha = spec[:alpha]
      natural = natural_size(path, spec[:w], spec[:h])
      r = resolve strip_color(spec.merge(w: natural[0], h: natural[1]))
      prim = r.merge(path: path)
      if color
        prim = prim.merge(Palette.to_hash(color, alpha))
      elsif alpha
        prim = prim.merge(Palette.to_hash(:white, alpha))
      end
      outputs.sprites << apply_sprite_extras(prim, spec)
      r
    end

    # Draw a crop of a sprite sheet by absolute source coordinates.
    #
    #   draw.sprite_frame path: 'sheet.png', x: 0, y: 0,
    #                           source: { x: 32, y: 0, w: 32, h: 32 }
    #
    # `source:` uses DragonRuby's bottom-left origin, like every other
    # coordinate in the console. The crop is drawn at its own size unless w:/h:
    # say otherwise -- otherwise the tile would be stretched across the whole
    # sheet, because the destination size would default to the sheet's.
    def sprite_frame(spec = {})
      src = spec[:source] || {}
      s = spec.merge(source_x: src[:x], source_y: src[:y],
                     source_w: src[:w], source_h: src[:h])
      s[:w] = src[:w] if s[:w].nil? && src[:w]
      s[:h] = src[:h] if s[:h].nil? && src[:h]
      sprite s
    end

    # Draw frame `index` of a horizontally laid out sheet.
    #
    #   draw.sprite_sheet_frame path: 'sheet.png', frame_w: 32, frame_h: 32,
    #                                frame_index: 1
    def sprite_sheet_frame(spec = {})
      fw = spec[:frame_w]
      fh = spec[:frame_h]
      i = spec[:frame_index] || 0
      s = spec.merge(source_x: i * fw,
                     source_y: 0,
                     source_w: fw,
                     source_h: fh)
      s[:w] = fw if s[:w].nil?
      s[:h] = fh if s[:h].nil?
      sprite s
    end

    # Draw one tile out of a grid-packed sheet, addressed by index.
    #
    #   draw.sprite_tile path: 'tiles.png', index: 7,
    #                         tile_w: 16, tile_h: 16, cols: 8
    #
    # Tiles are numbered left to right, top to bottom, and the grid is read
    # from the TOP LEFT -- the way a tileset is drawn, so index 0 is the
    # top-left tile. That is DragonRuby's tile_* crop, whose origin is
    # top-left, rather than the source_* crop used by the frame helpers.
    def sprite_tile(spec = {})
      tw = spec[:tile_w] || 16
      th = spec[:tile_h] || tw
      cols = spec[:cols] || 1
      cols = 1 if cols < 1
      i = spec[:index] || 0
      col = (i % cols).to_i
      row = (i / cols).to_i
      s = spec.merge(tile_x: col * tw, tile_y: row * th,
                     tile_w: tw, tile_h: th)
      s[:w] = tw if s[:w].nil?
      s[:h] = th if s[:h].nil?
      sprite s
    end

    # Text. Returns the visual rect the text occupies, positioned in screen
    # space, so callers can lay out or hit-test without re-measuring.
    def text(str, spec = {})
      color = spec[:color] || Style.get(:text)
      alpha = spec[:alpha]
      size_enum = spec[:size_enum]
      size_px = spec[:size_px]
      font = spec[:font]
      align = spec[:align]
      ax = spec[:anchor_x] || (align == :center ? 0.5 : nil)
      ay = spec[:anchor_y] || (align == :center ? 0.5 : nil)
      str = str.to_s
      tw, th = measure(str, size_enum, size_px, font)

      box = strip_color(spec).merge(w: tw, h: th)
      # Resolve the anchor point itself. DragonRuby positions a label relative
      # to its own text box when anchor_x/anchor_y are supplied, so the anchor
      # keys must not be folded into the box here as well -- that would apply
      # the anchor twice and push every centred string right by half its width.
      box.delete :anchor_x
      box.delete :anchor_y
      pt = resolve box
      lab_ax = ax || 0.0
      lab_ay = ay || 0.0

      label = { x: pt[:x], y: pt[:y], text: str,
                anchor_x: lab_ax, anchor_y: lab_ay }
      label.merge!(Palette.to_hash(color, alpha))
      label[:size_enum] = size_enum if size_enum
      label[:size_px] = size_px if size_px
      label[:font] = font if font
      outputs.labels << label

      { x: pt[:x] - (tw * lab_ax), y: pt[:y] - (th * lab_ay),
        w: tw, h: th }
    end

    # A line of arbitrary thickness (offset copies along the normal).
    def line(x1, y1, x2, y2, color = :white, thickness = 1)
      c = Palette.to_hash color
      thickness = 1 if thickness < 1
      # A line carries its coordinates directly instead of going through
      # resolve, so project the endpoints explicitly. A zero-size rect
      # transforms exactly like a point and reuses the same maths as every
      # other primitive, so a line inside camera.apply stays glued to the world.
      a = transform({ x: x1, y: y1, w: 0, h: 0 })
      b = transform({ x: x2, y: y2, w: 0, h: 0 })
      x1 = a[:x]
      y1 = a[:y]
      x2 = b[:x]
      y2 = b[:y]
      dx = x2 - x1
      dy = y2 - y1
      len = Math.sqrt((dx * dx) + (dy * dy))
      if len == 0.0
        outputs.lines << { x: x1, y: y1, x2: x2, y2: y2 }.merge(c)
        return
      end
      nx = -dy / len
      ny = dx / len
      thickness.times do |i|
        off = i - ((thickness - 1) / 2.0)
        outputs.lines << { x: x1 + (nx * off), y: y1 + (ny * off),
                           x2: x2 + (nx * off), y2: y2 + (ny * off) }.merge(c)
      end
    end

    # A filled triangle, for any diagonal shape.
    #
    #   draw.triangle [0, 0], [40, 0], [0, 40], :accent
    #
    # The three points are [x, y] pairs. There is no polygon primitive and
    # no rounded one, so a diagonal edge is a triangle.
    def triangle(a, b, c, color = :white, alpha = nil)
      col = Palette.to_hash color, alpha
      outputs.sprites << { x: a[0], y: a[1], x2: b[0], y2: b[1],
                           x3: c[0], y3: c[1], path: :solid }.merge(col)
      { x: a[0], y: a[1], w: b[0] - a[0], h: b[1] - a[1] }
    end

    # A vertical gradient, drawn as a stack of bands.
    #
    #   draw.vgradient({ x: 0, y: 0, w: 200, h: 100 }, :panel, :panel_d
    #
    # There is no gradient primitive, so this fakes one. `from` is the colour
    # at the BOTTOM of the rect and `to` the colour at the top. The alpha
    # comes from the spec.
    def vgradient(spec = {}, from = :panel, to = :panel_d, steps = 16)
      r = resolve spec
      steps = 1 if steps < 1
      h = r[:h].to_f / steps
      steps.times do |i|
        t = steps == 1 ? 1.0 : i.to_f / (steps - 1)
        y = r[:y] + (i * h)
        emit_rect({ x: r[:x], y: y, w: r[:w], h: h + 1 },
                   mix(from, to, t), spec[:alpha])
      end
      r
    end

    # A horizontal gradient, drawn as a stack of bands.
    #
    #   draw.hgradient({ x: 0, y: 0, w: 200, h: 100 }, :black, :panel
    #
    # `from` is the colour at the LEFT of the rect and `to` the colour at
    # the right. The alpha comes from the spec.
    def hgradient(spec = {}, from = :black, to = :panel, steps = 16)
      r = resolve spec
      steps = 1 if steps < 1
      w = r[:w].to_f / steps
      steps.times do |i|
        t = steps == 1 ? 1.0 : i.to_f / (steps - 1)
        x = r[:x] + (i * w)
        emit_rect({ x: x, y: r[:y], w: w + 1, h: r[:h] },
                   mix(from, to, t), spec[:alpha])
      end
      r
    end

    # Letter-spaced text, drawn one glyph at a time.
    #
    #   draw.tracked 'STATUS', x: 24, y: 700, size_px: 14, spacing: 3
    #
    # Tracked caps read as furniture rather than as a list of strings, which
    # is most of what separates a designed interface from a debug harness.
    # Returns the rect the text occupies.
    # The width a tracked string will occupy.
    def tracked_width(str, size_enum = nil, size_px = nil, font = nil, spacing = 2)
      width = 0
      str.to_s.each_char do |ch|
        width += measure(ch, size_enum, size_px, font)[0] + spacing
      end
      width -= spacing unless str.to_s.empty?
      width
    end

    def tracked(str, spec = {})
      opts = spec.dup
      str = str.to_s
      spacing = opts.delete(:spacing) || 2
      size_enum = opts[:size_enum]
      size_px = opts[:size_px]
      font = opts[:font]
      color = opts[:color] || Style.get(:text)
      alpha = opts[:alpha]
      ax = opts[:anchor_x] || 0.0
      ay = opts[:anchor_y] || 0.0

      width = 0
      str.each_char do |ch|
        width += measure(ch, size_enum, size_px, font)[0] + spacing
      end
      width -= spacing unless str.empty?
      height = measure(str, size_enum, size_px, font)[1]

      box = strip_color(opts).merge(w: width, h: height)
      box.delete :anchor_x
      box.delete :anchor_y
      pt = resolve box
      start = pt[:x] - (width * ax)
      base = pt[:y] - (height * ay)

      cursor = start
      str.each_char do |ch|
        label = { x: cursor, y: base, text: ch, anchor_x: 0.0, anchor_y: 0.0 }
        label.merge!(Palette.to_hash(color, alpha))
        label[:size_enum] = size_enum if size_enum
        label[:size_px] = size_px if size_px
        label[:font] = font if font
        outputs.labels << label
        cursor += measure(ch, size_enum, size_px, font)[0] + spacing
      end
      { x: start, y: base, w: width, h: height }
    end

    # --- composites ------------------------------------------------------

    # A horizontal progress bar occupying `r`. Returns the fill width.
    def bar(r, value, max, spec = {})
      bg = spec[:bg] || Style.get(:panel_d)
      fg = spec[:color] || Style.get(:accent)
      perc = Geom.perc value, max
      # `r` arrives already resolved, so emit directly rather than re-resolving.
      emit_rect r, bg, nil
      fill_w = r[:w] * perc
      if fill_w > 0
        emit_rect({ x: r[:x], y: r[:y], w: fill_w, h: r[:h] }, fg, nil)
        hi_h = r[:h] < 1 ? r[:h] : 1
        emit_rect({ x: r[:x], y: r[:y] + r[:h] - hi_h,
                    w: fill_w, h: hi_h },
                  Style.get(:edge), 100)
      end
      emit_border r, Style.get(:border), nil if spec[:border]
      fill_w
    end

    # Draw a lattice of cells, one per grid slot. Returns the cell rects so
    # callers can reuse them for selection or hit-testing.
    #
    #   draw.grid x: 0, y: 0, w: 200, h: 100, cols: 8, rows: 4
    #   draw.grid place: { x: 0.5, y: 0.5, w: 200, h: 100 }, cols: 8, rows: 4
    def grid(spec = {})
      r = resolve spec
      cols = spec[:cols] || 1
      rows_count = spec[:rows] || 1
      color = spec[:color] || Style.get(:border)
      gap = spec[:gap] || 1

      col_rects = Geom.columns(r, cols, gap)
      cell_h = (r[:h] - ((rows_count - 1) * gap)) / rows_count.to_f
      out = []
      rows_count.times do |iy|
        col_rects.each do |c|
          cell = { x: c[:x], y: r[:y] + (iy * (cell_h + gap)),
                   w: c[:w], h: cell_h }
          # Cells are derived from an already-resolved rect.
          emit_border cell, color, nil
          out << cell
        end
      end
      out
    end

    # --- measurement -----------------------------------------------------

    def measure(str, size_enum = nil, size_px = nil, font = nil)
      opts = {}
      opts[:size_enum] = size_enum if size_enum
      opts[:size_px] = size_px if size_px
      opts[:font] = font if font
      if opts.size > 0
        DR.calcstringbox str.to_s, **opts
      else
        DR.calcstringbox str.to_s
      end
    end

    def text_rect(str, spec = {})
      tw, th = measure(str, spec[:size_enum], spec[:size_px], spec[:font])
      { w: tw, h: th }
    end

    # Natural pixel size of a texture.
    def sprite_size(path)
      natural_size path, nil, nil
    end

    private

    # Emit a rect that has ALREADY been resolved (and therefore already has the
    # camera applied). Primitives that consume another primitive's resolved
    # output must use these instead of rect/border, which resolve -- and so
    # transform -- a second time.
    def emit_rect(r, color, alpha)
      outputs.sprites << r.merge(Palette.to_hash(color, alpha)).merge(path: :solid)
      r
    end

    def emit_border(r, color, alpha = nil, thickness = 1)
      thickness.times do |i|
        outputs.borders << { x: r[:x] + i,
                             y: r[:y] + i,
                             w: r[:w] - (i * 2),
                             h: r[:h] - (i * 2) }.merge(Palette.to_hash(color, alpha))
      end
      r
    end

    # Blend two colours. `t` is 0 for the first and 1 for the second.
    def mix(a, b, t)
      ca = Palette.to_hash a
      cb = Palette.to_hash b
      { r: ((ca[:r] * (1 - t)) + (cb[:r] * t)).to_i,
        g: ((ca[:g] * (1 - t)) + (cb[:g] * t)).to_i,
        b: ((ca[:b] * (1 - t)) + (cb[:b] * t)).to_i }
    end

    def strip_color(spec)
      out = {}
      spec.each { |k, v| out[k] = v unless k == :color || k == :alpha }
      out
    end

    # Fold a registered tile crop into a spec.
    #
    # The crop travels with the sprite NAME, so every draw of the name draws
    # that tile. The caller's own keys win, so a draw can still override the
    # tile, and a size the caller gave is never replaced by the tile's.
    def apply_crop(spec, crop)
      return spec if crop.nil?
      s = crop.merge(spec)
      s[:w] = crop[:tile_w] if s[:w].nil? && crop[:tile_w]
      s[:h] = crop[:tile_h] if s[:h].nil? && crop[:tile_h]
      s
    end

    def natural_size(path, w, h)
      return [w, h] if w && h
      # Generated textures are not files, so get_sprite_rect cannot measure
      # them; without this a procedural sprite drawn without w/h was 0x0.
      if path.is_a?(Symbol) && Sprites.generated?(path)
        nw, nh = Sprites.size(path, @args)
        return [w || nw, h || nh]
      end
      begin
        natural = DR.get_sprite_rect path
        return [w, natural.h] if w && natural.h
        return [natural.w, h] if h && natural.w
        [natural.w, natural.h]
      rescue
        # :solid and other non-texture paths have no measurable size.
        [w || 0, h || 0]
      end
    end

    SPRITE_EXTRA_KEYS = %i[angle angle_anchor_x angle_anchor_y
                           flip_horizontally flip_vertically
                           blendmode_enum blendmode scale_quality_enum
                           tile_x tile_y tile_w tile_h
                           source_x source_y source_w source_h
                           z a r g b].freeze

    def apply_sprite_extras(prim, spec)
      SPRITE_EXTRA_KEYS.each do |k|
        prim[k] = spec[k] if spec[k]
      end
      prim
    end
  end
end