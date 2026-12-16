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
#
# LAYERING: every primitive a draw call produces is written into
# `args.outputs.primitives` in call order, with an explicit primitive_marker.
# DragonRuby renders that collection first-in, first-out between its own
# dedicated layers, so a panel drawn after a line covers it, and a scrim drawn
# after a board dims it. Nothing here writes outputs.labels/lines/borders --
# mixing the two would put every label above every panel again.
module Console
  class Draw
    attr_reader :args
    attr_accessor :camera

    SPRITE_EXTRA_KEYS = %i[angle angle_anchor_x angle_anchor_y
                           flip_horizontally flip_vertically
                           blendmode_enum blendmode scale_quality_enum
                           tile_x tile_y tile_w tile_h
                           source_x source_y source_w source_h
                           source_x2 source_y2 source_x3 source_y3
                           x2 y2 x3 y3
                           z a r g b].freeze

    class << self
      def next_texture_name(prefix)
        @texture_seq = (@texture_seq || 0) + 1
        :"console_#{prefix}_#{@texture_seq}"
      end
    end

    def initialize(args)
      @args = args
      @bounds_stack = []
      @camera = nil
      @textures = {}
    end

    def outputs
      @args.outputs
    end

    # --- bounds management -----------------------------------------------

    def bounds
      @bounds_stack.size > 0 ? @bounds_stack.last : default_bounds
    end

    def default_bounds
      grid = logical_grid
      { x: 0, y: 0, w: grid.w, h: grid.h }
    end

    # The grid a cart's coordinates are measured against: the logical pixel
    # screen in pixel mode, the device grid otherwise.
    def logical_grid
      Pixel.on? ? Pixel.grid : @args.grid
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
                            spec[:w] || 0, spec[:h] || 0, logical_grid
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
      # Pixel mode: the camera works in logical pixels and everything stays
      # in them. emit is the one place a logical rect becomes device pixels.
      return logical_transform(r) if Pixel.on?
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

    # The camera in logical pixel space. Outside pixel mode the camera works
    # in device pixels, exactly as it always has.
    def logical_transform(r)
      return r unless @camera && @camera.active?
      off = @camera.current_offset
      zoom = @camera.zoom
      return r if zoom == 1.0 && off[:x] == 0 && off[:y] == 0
      cx = Pixel.width / 2.0
      cy = Pixel.height / 2.0
      { x: ((r[:x] - off[:x]) * zoom) + (cx * (1.0 - zoom)),
        y: ((r[:y] - off[:y]) * zoom) + (cy * (1.0 - zoom)),
        w: r[:w] * zoom,
        h: r[:h] * zoom }
    end

    # A point through the camera: a zero-size rect transforms like a point.
    def transform_point(x, y)
      p = transform({ x: x, y: y, w: 0, h: 0 })
      [p[:x], p[:y]]
    end

    # --- primitives ------------------------------------------------------

    # A filled rectangle.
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

    # A panel: a filled surface with a 1px border and a lighter top edge.
    #
    # `radius:` rounds the corners and `elevation:` drops a shadow behind it.
    # A rounded surface is a cached 9-slice texture drawn as at most nine
    # sprites (corners, stretched edges, centre); colours for fill, border and
    # top highlight are baked into that texture, so a panel is one call and
    # nine sprites regardless of how big it is.
    #
    #   draw.panel x: 40, y: 40, w: 320, h: 200,
    #              radius: Style.get(:radius), elevation: :mid
    #
    # `outline: true` (or `fill: false`) draws the rounded stroke alone --
    # no fill, no top highlight, no shadow. With a radius the stroke follows
    # the same rounded 9-slice shape, never a square hairline around it:
    #
    #   draw.panel x: 40, y: 40, w: 320, h: 200,
    #              radius: Style.get(:radius), outline: true,
    #              color: Style.get(:accent)
    def panel(spec = {})
      color = spec[:color] || Style.get(:panel)
      alpha = spec[:alpha]
      border_color = spec[:border_color] || Style.get(:border)
      radius = (spec[:radius] || 0).to_i
      elevation = spec[:elevation]
      outline = spec[:outline] || (spec.key?(:fill) && spec[:fill] == false)
      r = resolve spec
      return r if alpha == 0

      if Pixel.on?
        # A pixel panel is a flat fill and a whole-pixel border: no rounded
        # 9-slice, no soft shadow, no translucent top edge. All three would
        # put colours on screen that are not in the palette.
        thickness = (spec[:thickness] || spec[:border_thickness] || 1).to_i
        thickness = 1 if thickness < 1
        if outline
          emit_border r, (spec[:border_color] || spec[:color] || Style.get(:border)),
                      alpha, thickness
        else
          emit_rect r, color, alpha
          emit_border r, border_color, alpha, thickness
        end
        return r
      end

      if outline
        thickness = (spec[:thickness] || spec[:border_thickness] || 1).to_i
        thickness = 1 if thickness < 1
        stroke_color = spec[:border_color] || spec[:color] || Style.get(:border)
        if radius > 0 && r[:w] > 2 && r[:h] > 2
          stroke_rgba = rgba_of(stroke_color, alpha)
          unless rounded_surface(r, radius, nil, nil, stroke_rgba, nil,
                                 thickness, true)
            emit_border r, stroke_color, alpha, thickness
          end
        else
          emit_border r, stroke_color, alpha, thickness
        end
        return r
      end

      # The shadow goes down first: everything the panel draws sits on top.
      drop_shadow r, radius, elevation

      if radius > 0 && r[:w] > 2 && r[:h] > 2
        fill_rgba = rgba_of(color, alpha)
        border_rgba = rgba_of(border_color, alpha)
        edge_rgba = rgba_of(Style.get(:edge), alpha ? [alpha, 100].min : 100)
        unless rounded_surface(r, radius, fill_rgba, border_rgba, nil,
                               edge_rgba, 1, false)
          emit_rect r, color, alpha
          emit_border r, border_color, alpha
          emit_panel_highlight r, radius, alpha
        end
      else
        emit_rect r, color, alpha
        emit_border r, border_color, alpha
        emit_panel_highlight r, radius, alpha
      end
      r
    end

    # Draw a sprite. If w/h are omitted the texture's natural size is used,
    # which is what you want for pixel-art.
    #
    # A sprite can also be a triangle: pass `x2:`, `y2:`, `x3:`, `y3:`
    # (destination vertices) and the triangle is cut from `path`. Source
    # vertices default to the texture's natural rectangle, or pass
    # `source_x2:/source_y2:/source_x3:/source_y3:` explicitly.
    def sprite(spec = {})
      path = spec[:path]
      crop = nil
      # A pixel-grid sprite's frame is resolved before anything else, so the
      # frame texture is what the rest of the call measures and draws.
      if spec.key?(:frame) && PixelSprite.defined?(path)
        path = PixelSprite.texture(path, spec[:frame])
      end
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
      if PixelSprite.pixel?(path)
        # A rotated pixel grid resamples into mush, so a pixel sprite ignores
        # angle: and is always drawn upright. Flips are exact and stay.
        spec = spec.dup
        spec.delete :angle
        spec.delete :angle_anchor_x
        spec.delete :angle_anchor_y
      end
      spec = apply_crop spec, crop
      return emit_triangle_sprite(spec, path) if triangle_spec?(spec)

      color = spec[:color]
      alpha = spec[:alpha]
      natural = natural_size(path, spec[:w], spec[:h])
      w = natural[0]
      h = natural[1]
      # scale: is a WHOLE multiple of the texture, which is what keeps a pixel
      # grid square and crisp; a fractional scale: is rounded to the nearest
      # whole multiple (1.6 is 2, 1.4 is 1). In pixel mode it multiplies
      # logical pixels.
      if spec[:scale]
        s = spec[:scale].to_f.round
        s = 1 if s < 1
        w = w * s
        h = h * s
      end
      r = resolve strip_color(spec.merge(w: w, h: h))
      prim = r.merge(path: path)
      # Nearest-neighbour: a pixel sprite, or anything at all in pixel mode,
      # must not be filtered on its way to the screen.
      prim[:scale_quality_enum] = 0 if Pixel.on? || PixelSprite.pixel?(path)
      if color
        prim = prim.merge(Palette.to_hash(color, alpha))
      elsif alpha
        prim = prim.merge(Palette.to_hash(:white, alpha))
      end
      emit(apply_sprite_extras(prim, spec), :sprite)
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

    # Emit an already-built primitive into the ordered layer.
    #
    # A raw sprite path is resolved exactly like draw.sprite's: a String is
    # cart-relative, a registered name is looked up, and a path that does not
    # exist warns through Console.warn and is skipped instead of rendering the
    # engine's red missing-texture box. `primitive_marker` is filled in when
    # absent (text: -> :label, path: -> :sprite, x2/y2: -> :line, else :solid).
    #
    #   draw.raw { x: 10, y: 10, w: 40, h: 40, path: 'sprites/star.png' }
    #   draw.raw x: 0, y: 0, w: 20, h: 20, path: :star, r: 255, g: 80, b: 80
    #   draw.raw x: 0, y: 0, w: 20, h: 20, primitive_marker: :border
    def raw(prim)
      unless prim.is_a?(Hash)
        outputs.primitives << prim
        return prim
      end
      p = {}
      prim.each { |k, v| p[k] = v }
      if p.key?(:path)
        resolved = resolve_raw_path(p[:path])
        return nil if resolved.nil?
        p[:path] = resolved
      end
      if Pixel.on?
        marker = (p[:primitive_marker] || infer_marker(p)).to_sym
        if marker == :border
          return pixel_border({ x: p[:x], y: p[:y], w: p[:w], h: p[:h] },
                              { r: p[:r], g: p[:g], b: p[:b] }, 1)
        elsif marker == :line
          return pixel_line(p[:x], p[:y], p[:x2], p[:y2],
                            { r: p[:r], g: p[:g], b: p[:b] }, 1)
        end
      end
      p = to_device(p) if Pixel.on?
      p[:primitive_marker] = infer_marker(p) unless p[:primitive_marker]
      outputs.primitives << p
      p
    end

    # Text. Returns the visual rect the text occupies, positioned in screen
    # space, so callers can lay out or hit-test without re-measuring.
    #
    # `role:` picks a step from the console's type scale (Console::Style.type)
    # and is how a cart asks for type instead of guessing pixels:
    #
    #   draw.text 'PAUSED', x: 640, y: 360, role: :display, align: :center
    #   draw.text 'hull',   x: 40,  y: 690, role: :body
    #
    # `align:` is horizontal only -- :left, :center or :right map to
    # anchor_x 0.0 / 0.5 / 1.0 and never move the baseline, for tracked text
    # as well as ordinary labels. An explicit `anchor_x:` wins over align;
    # `anchor_y:` is independent and defaults to 0.0.
    #
    # `scale:` multiplies the chosen size (role or size_px) and its tracking,
    # so a pulse keeps the role in charge of the base size:
    #
    #   draw.text 'LIT', x: 100, y: 80, role: :heading, scale: 1.35
    #
    # A role supplies size_px and letter spacing; an explicit size_px, size_enum
    # or track: still wins over it. The face comes from Style.get(:font) -- the
    # bundled proportional font.ttf -- unless the caller passes font:.
    def text(str, spec = {})
      return pixel_text(str, spec) if pixel_text?(spec)
      color = spec[:color] || Style.get(:text)
      alpha = spec[:alpha]
      m = text_metrics(str, spec)
      str = str.to_s
      ax, ay = resolve_anchor(spec)

      # Letter-spaced text is drawn glyph by glyph, which tracked already does.
      # Tracking is what makes a caption read as furniture rather than as a
      # stray sentence, so a role can ask for it.
      if m[:track].to_f > 0 || spec[:spacing]
        merged = spec.merge(size_enum: m[:size_enum],
                            size_px: m[:size_px],
                            font: m[:font],
                            color: color,
                            alpha: alpha,
                            spacing: m[:track].to_f > 0 ? m[:track] : spec[:spacing],
                            scale: 1.0,
                            track: 0)
        return tracked(str, merged)
      end

      tw, th = measure_raw(str, m[:size_enum], m[:size_px], m[:font])

      box = strip_color(spec).merge(w: tw, h: th)
      # Resolve the anchor point itself. DragonRuby positions a label relative
      # to its own text box when anchor_x/anchor_y are supplied, so the anchor
      # keys must not be folded into the box here as well -- that would apply
      # the anchor twice and push every centred string right by half its width.
      box.delete :anchor_x
      box.delete :anchor_y
      pt = resolve box

      label = { x: pt[:x], y: pt[:y], text: str,
                anchor_x: ax, anchor_y: ay }
      label.merge!(Palette.to_hash(color, alpha))
      label[:size_enum] = m[:size_enum] if m[:size_enum]
      label[:size_px] = m[:size_px] if m[:size_px]
      label[:font] = m[:font] if m[:font]
      emit(label, :label)

      { x: pt[:x] - (tw * ax), y: pt[:y] - (th * ay),
        w: tw, h: th }
    end

    # Measure text exactly as draw.text would draw it, honouring role:,
    # size_px:/size_enum:, font:, track:/spacing: and scale:. Returns [w, h].
    #
    #   draw.measure_text 'PAUSED', role: :display
    #   draw.measure_text 'hull', role: :caption
    def measure_text(str, spec = {})
      str = str.to_s
      if pixel_text?(spec)
        pm = pixel_metrics(spec)
        return PixelFont.measure(str, pm[:scale], pm[:track], pm[:bold])
      end
      m = text_metrics(str, spec)
      tw, th = measure_raw(str, m[:size_enum], m[:size_px], m[:font])
      spacing = if spec.key?(:spacing)
                  spec[:spacing].to_f * m[:scale]
                else
                  m[:track].to_f
                end
      if spacing > 0 && !str.empty?
        width = 0.0
        str.each_char do |ch|
          width += measure_raw(ch, m[:size_enum], m[:size_px], m[:font])[0]
        end
        width += spacing * (str.size - 1)
        tw = width
      end
      [tw, th]
    end

    # A line of arbitrary thickness (offset copies along the normal).
    # `alpha` is optional; it is what glow_line builds a halo out of.
    def line(x1, y1, x2, y2, color = :white, thickness = 1, alpha = nil)
      return pixel_line(x1, y1, x2, y2, color, thickness) if Pixel.on?
      c = Palette.to_hash color, alpha
      thickness = 1 if thickness < 1
      # A line carries its coordinates directly instead of going through
      # resolve, so project the endpoints explicitly. A zero-size rect
      # transforms exactly like a point and reuses the same maths as every
      # other primitive, so a line inside camera.apply stays glued to the world.
      a = transform({ x: x1, y: y1, w: 0, h: 0 })
      b = transform({ x: x2, y: y2, w: 0, h: 0 })
      dx = b[:x] - a[:x]
      dy = b[:y] - a[:y]
      len = Math.sqrt((dx * dx) + (dy * dy))
      if len == 0.0
        return emit({ x: a[:x], y: a[:y], x2: b[:x], y2: b[:y] }.merge(c), :line)
      end
      nx = -dy / len
      ny = dx / len
      thickness.times do |i|
        off = i - ((thickness - 1) / 2.0)
        emit_line_at a, b, nx, ny, off, c
      end
      nil
    end

    # A soft line: a translucent halo that falls off from the centre line,
    # with a bright core on top. A beam, a tracer or a laser is drawn with
    # this rather than with a stack of draw.line calls, because a plain line
    # has no alpha of its own and a hand-stacked halo drifts out of step.
    #
    #   draw.glow_line x1, y1, x2, y2
    #   draw.glow_line x1, y1, x2, y2, :accent2, width: 22, alpha: 150
    #
    # width: is the halo width in pixels, alpha: its peak opacity, core: the
    # thickness of the bright centre line (0 for none) and core_color: what
    # that centre line is drawn in.
    def glow_line(x1, y1, x2, y2, color = :accent, options = {})
      # Pixel mode has no soft halo: a glow line is a hard line in its own
      # colour, one logical pixel thick per unit of core.
      if Pixel.on?
        return line(x1, y1, x2, y2, options[:core_color] || color,
                    [(options[:core] || 2).round, 1].max, 255)
      end
      width = (options[:width] || 14).to_f
      width = 1.0 if width < 1.0
      peak = (options[:alpha] || 120).to_i
      core = (options[:core] || 2).to_f
      core_color = options[:core_color] || :white
      a = transform({ x: x1, y: y1, w: 0, h: 0 })
      b = transform({ x: x2, y: y2, w: 0, h: 0 })
      dx = b[:x] - a[:x]
      dy = b[:y] - a[:y]
      len = Math.sqrt((dx * dx) + (dy * dy))
      return nil if len == 0.0
      # One rotated sprite over a cached falloff texture, not a stack of
      # 1px lines: DragonRuby rasterises a thin rotated line in stair-steps,
      # and a halo stacked out of them reads as a ribbed cable instead of a
      # glow. The core is a rotated quad for the same reason.
      zoom = @camera && @camera.active? ? @camera.zoom : 1.0
      width *= zoom
      core *= zoom
      ang = Math.atan2(dy, dx) * 180.0 / Math::PI
      cx = (a[:x] + b[:x]) / 2.0
      cy = (a[:y] + b[:y]) / 2.0
      halo = { x: cx - (len / 2.0), y: cy - (width / 2.0), w: len, h: width,
               path: beam_texture(color), angle: ang,
               angle_anchor_x: 0.5, angle_anchor_y: 0.5,
               scale_quality_enum: 1 }
      halo[:a] = peak if peak < 255
      emit(halo, :sprite)
      if core > 0.0
        cc = Palette.to_hash core_color, options[:core_alpha]
        cc[:a] = 255 if cc[:a].nil?
        emit({ x: cx - (len / 2.0), y: cy - (core / 2.0), w: len, h: core,
               path: solid_texture, angle: ang,
               angle_anchor_x: 0.5, angle_anchor_y: 0.5,
               scale_quality_enum: 1 }.merge(cc), :sprite)
      end
      nil
    end

    # A soft round glow: a radial gradient that fades to transparent, sized
    # by `r:`. Cheap to animate -- the texture is cached by its shape, so a
    # pulsing alpha: allocates nothing.
    #
    #   draw.glow_circle x: 200, y: 120, r: 60, color: :accent, alpha: 160
    def glow_circle(spec = {})
      radius = (spec[:r] || spec[:radius] || 0).to_f
      return { x: 0, y: 0, w: 0, h: 0 } if radius <= 0
      # Pixel mode has no falloff: a glow circle is a hard disc in its colour.
      if Pixel.on?
        return circle(spec.merge(r: radius,
                                 color: (spec[:color] || :accent),
                                 alpha: nil))
      end
      cx = spec[:cx] || spec[:x] || 0.0
      cy = spec[:cy] || spec[:y] || 0.0
      box = transform({ x: cx - radius, y: cy - radius,
                        w: radius * 2.0, h: radius * 2.0 })
      emit_radial box, (spec[:color] || :accent), nil, spec[:alpha]
      box
    end

    # A filled triangle, for any diagonal shape.
    #
    #   draw.triangle [0, 0], [40, 0], [0, 40], :accent
    #
    # The three points are [x, y] pairs. DragonRuby draws triangles as a
    # sprite mapped across source coordinates, so this cuts the triangle out of
    # a runtime-generated flat white texture (no asset file) and tints it.
    def triangle(a, b, c, color = :white, alpha = nil)
      # Pixel mode rasterises the triangle on the logical grid rather than
      # letting the engine anti-alias its edges.
      return polygon([a, b, c], color, alpha) if Pixel.on?
      pa = transform_point(a[0], a[1])
      pb = transform_point(b[0], b[1])
      pc = transform_point(c[0], c[1])
      col = Palette.to_hash(color, alpha)
      col[:a] = 255 if col[:a].nil?
      prim = {
        x: pa[0], y: pa[1],
        x2: pb[0], y2: pb[1],
        x3: pc[0], y3: pc[1],
        path: solid_texture,
        source_x: 0, source_y: 0,
        source_x2: 16, source_y2: 0,
        source_x3: 0, source_y3: 16
      }.merge(col)
      emit(prim, :sprite)
      bounds_of_points([pa, pb, pc])
    end

    # A filled polygon with an anti-aliased edge.
    #
    #   draw.polygon [[0, 0], [40, 0], [20, 30]], :accent
    #   draw.polygon star_points, :accent2, 200
    #
    # The points are [x, y] pairs in screen coordinates (camera transforms
    # apply) and describe any closed region: convex, concave or self-crossing
    # (even-odd fill). The shape is rasterised once into a white coverage
    # texture using 8-subrow scanline sampling with exact horizontal pixel
    # coverage, cached by geometry, and tinted like any other sprite -- so a
    # star has a soft edge instead of a staircase, and repeat draws are a
    # single cached sprite. Shapes whose longest side exceeds 512px are
    # rasterised at a reduced resolution and drawn back with linear sampling.
    # Returns the bounding rect; fewer than three points emits nothing and
    # returns nil.
    def polygon(points, color = :white, alpha = nil)
      return nil if points.nil? || points.size < 3
      return pixel_polygon(points, color, alpha) if Pixel.on?
      pts = []
      min_x = nil
      max_x = nil
      min_y = nil
      max_y = nil
      points.each do |pt|
        t = transform_point(pt[0], pt[1])
        x = t[0]
        y = t[1]
        pts << [x, y]
        min_x = x if min_x.nil? || x < min_x
        max_x = x if max_x.nil? || x > max_x
        min_y = y if min_y.nil? || y < min_y
        max_y = y if max_y.nil? || y > max_y
      end
      x0 = min_x.floor
      ytop = max_y.ceil
      y0 = min_y.floor
      w = max_x.ceil - x0
      h = ytop - y0
      box = { x: x0, y: y0, w: w, h: h }
      return box if w <= 0 || h <= 0 || w > 4096 || h > 4096
      mx = w > h ? w : h
      scale = mx > 512 ? 512.0 / mx : 1.0
      tw = (w * scale).round
      th = (h * scale).round
      tw = 1 if tw < 1
      th = 1 if th < 1
      local = []
      pts.each do |pt|
        u = ((pt[0] - x0) * scale * 2).round / 2.0
        v = ((ytop - pt[1]) * scale * 2).round / 2.0
        local << [u, v]
      end
      name = polygon_texture(local, tw, th)
      prim = { x: x0, y: y0, w: w, h: h, path: name,
               scale_quality_enum: scale == 1.0 ? 0 : 1 }
      col = Palette.to_hash(color, alpha)
      col[:a] = 255 if col[:a].nil?
      prim.merge!(col)
      emit(prim, :sprite)
      box
    end

    # A filled circle or ellipse. `x:`/`y:` is the CENTRE (or use `place:`
    # with a bounding box). Radius comes from `r:`/`radius:`, or `rx:`/`ry:`
    # for an ellipse, or `w:`/`h:` as the full bounding size.
    #
    #   draw.circle x: 200, y: 120, r: 24, color: :accent
    #   draw.ellipse x: 200, y: 120, rx: 40, ry: 18, color: :warn, alpha: 180
    #
    # The disc is a cached runtime-generated anti-aliased white texture, tinted
    # through the sprite, so it needs no asset file.
    def circle(spec = {})
      return pixel_circle(spec) if Pixel.on?
      color = spec[:color] || :white
      alpha = spec[:alpha]
      radius = spec[:r] || spec[:radius]
      rx = spec[:rx] || radius
      ry = spec[:ry] || radius
      rx = (spec[:w] / 2.0) if rx.nil? && spec[:w]
      ry = (spec[:h] / 2.0) if ry.nil? && spec[:h]
      rx = ry if rx.nil?
      ry = rx if ry.nil?
      rx = rx.nil? ? 0.0 : rx.to_f
      ry = ry.nil? ? 0.0 : ry.to_f

      if spec[:place]
        inner = spec[:place]
        place_spec = spec
        # With no fractional w/h inside place:, the circle sizes itself: a
        # top-level w:/h: (absolute pixels) or the radius from r:/rx:/ry:.
        if inner[:w].nil? && inner[:h].nil?
          place_spec = spec.merge(w: spec[:w] || (rx * 2.0),
                                  h: spec[:h] || (ry * 2.0))
        end
        box = resolve(place_spec)
        cx = box[:x] + (box[:w] / 2.0)
        cy = box[:y] + (box[:h] / 2.0)
        rx = box[:w] / 2.0
        ry = box[:h] / 2.0
      elsif spec[:top]
        raw_r = resolve_raw({ x: (spec[:x] || 0) - rx, top: spec[:top],
                              w: rx * 2, h: ry * 2 })
        box = transform(raw_r)
        cx = box[:x] + (box[:w] / 2.0)
        cy = box[:y] + (box[:h] / 2.0)
        rx = box[:w] / 2.0
        ry = box[:h] / 2.0
      else
        cx = spec[:cx] || spec[:x] || 0.0
        cy = spec[:cy] || spec[:y] || 0.0
        raw_r = { x: cx - rx, y: cy - ry, w: rx * 2, h: ry * 2 }
        box = transform(raw_r)
        cx = box[:x] + (box[:w] / 2.0)
        cy = box[:y] + (box[:h] / 2.0)
        rx = box[:w] / 2.0
        ry = box[:h] / 2.0
      end
      return box if rx <= 0 || ry <= 0

      wi = (rx * 2).round
      hi = (ry * 2).round
      wi = 2 if wi < 2
      hi = 2 if hi < 2
      # The texture is stretched to the box, so a huge disc never needs a huge
      # texture; clamp it so an oversized place: cannot stall generation.
      wi = 256 if wi > 256
      hi = 256 if hi > 256
      name = circle_texture(wi, hi)
      prim = { x: box[:x], y: box[:y], w: box[:w], h: box[:h],
               path: name, scale_quality_enum: 1 }
      prim.merge!(Palette.to_hash(color, alpha))
      emit(prim, :sprite)
      box
    end

    # An ellipse is a circle with independent radii.
    def ellipse(spec = {})
      circle(spec)
    end

    # A hollow ring outline, anti-aliased from a cached runtime texture.
    # `r:` is the outer radius; `thickness:` is the band width.
    #
    #   draw.ring x: 200, y: 120, r: 48, thickness: 3, color: :accent
    #
    # Rings are what shockwaves, selection pulses and focus halos are made
    # of, so they are a first-class primitive rather than a stack of circles.
    def ring(spec = {})
      return pixel_ring(spec) if Pixel.on?
      color = spec[:color] || :white
      alpha = spec[:alpha]
      radius = (spec[:r] || spec[:radius] || 0).to_f
      thickness = spec.key?(:thickness) ? spec[:thickness] : spec[:t]
      thickness = 2.0 if thickness.nil?
      thickness = thickness.to_f
      return { x: 0, y: 0, w: 0, h: 0 } if radius <= 0
      thickness = radius if thickness > radius
      cx = spec[:cx] || spec[:x] || 0.0
      cy = spec[:cy] || spec[:y] || 0.0
      box = transform({ x: cx - radius, y: cy - radius,
                        w: radius * 2.0, h: radius * 2.0 })
      return box if box[:w] <= 0 || box[:h] <= 0
      q = ((thickness / radius) * 64.0).round
      q = 1 if q < 1
      q = 64 if q > 64
      name = ring_texture(q)
      prim = { x: box[:x], y: box[:y], w: box[:w], h: box[:h],
               path: name, scale_quality_enum: 1 }
      prim.merge!(Palette.to_hash(color, alpha))
      emit(prim, :sprite)
      box
    end

    # A radial gradient filling `spec` -- no asset file, the falloff is a
    # cached runtime-generated texture the size of the rect. `from` is the
    # colour at the centre, `to` at the edge; a nil `to` fades alpha to
    # transparent so a glow has no hard square corners.
    #
    #   draw.radial_gradient({ x: 40, y: 40, w: 160, h: 160 },
    #                        :accent, nil)
    #   draw.radial_gradient({ x: 40, y: 40, w: 160, h: 160 },
    #                        :white, :panel_d)
    #
    # The texture is keyed by its colours and falloff shape, never by alpha:
    # `alpha:` is a tint on the sprite. That is what makes a pulsing glow
    # free -- one texture, however many alphas it is drawn at.
    def radial_gradient(spec = {}, from = :white, to = nil)
      from = spec[:from] if spec.key?(:from)
      to = spec[:to] if spec.key?(:to)
      if spec.key?(:color) && !spec.key?(:from)
        from = spec[:color]
      end
      from = :white if from.nil?
      if Pixel.on?
        # No falloff in pixel mode: a radial gradient is a flat fill.
        r = resolve(spec)
        emit_rect r, from, nil if r[:w] > 0 && r[:h] > 0
        return r
      end
      r = resolve(spec)
      return r if r[:w] <= 0 || r[:h] <= 0
      emit_radial r, from, to, spec[:alpha]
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

    # The width a tracked string will occupy.
    def tracked_width(str, size_enum = nil, size_px = nil, font = nil, spacing = 2)
      width = 0.0
      str.to_s.each_char do |ch|
        width += measure_raw(ch, size_enum, size_px, font)[0] + spacing
      end
      width -= spacing unless str.to_s.empty?
      width
    end

    # Letter-spaced text, drawn one glyph at a time.
    #
    #   draw.tracked 'STATUS', x: 24, y: 700, size_px: 14, spacing: 3
    #
    # Honours align:, anchor_x/anchor_y, role:, scale: and font: the same way
    # draw.text does. Returns the rect the text occupies.
    def tracked(str, spec = {})
      return pixel_text(str, spec) if pixel_text?(spec)
      opts = spec.dup
      str = str.to_s
      m = text_metrics(str, opts)
      spacing = if opts.key?(:spacing)
                  opts[:spacing].to_f * m[:scale]
                elsif m[:track].to_f > 0
                  m[:track].to_f
                else
                  2.0
                end
      size_enum = m[:size_enum]
      size_px = m[:size_px]
      font = m[:font]
      color = opts[:color] || Style.get(:text)
      alpha = opts[:alpha]
      ax, ay = resolve_anchor(opts)

      width = 0.0
      str.each_char do |ch|
        width += measure_raw(ch, size_enum, size_px, font)[0] + spacing
      end
      width -= spacing unless str.empty?
      height = measure_raw(str, size_enum, size_px, font)[1]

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
        emit(label, :label)
        cursor += measure_raw(ch, size_enum, size_px, font)[0] + spacing
      end
      { x: start, y: base, w: width, h: height }
    end

    # --- backdrop --------------------------------------------------------

    # The console's default backdrop: a vertical gradient, one or two soft
    # radial glows and a scatter of twinkling specks. Console.tick draws it
    # before a cart's own draw calls, so a cart with no backdrop code of its
    # own still gets a background that is not a flat colour.
    #
    #   draw.backdrop                              # the default look
    #   draw.backdrop specks: 0, glows: []         # the gradient alone
    #   draw.backdrop from: :panel_d, to: :dark    # the other way up
    #
    # The glows breathe slowly. That is free: the radial texture is cached by
    # its shape, so a changing alpha allocates nothing.
    def backdrop(spec = {})
      if Pixel.on?
        # The console backdrop is a gradient and soft glows, neither of which
        # belongs in a pixel cart: in pixel mode it is a flat palette fill of
        # the logical screen.
        g = Pixel.grid
        flat = { x: 0, y: 0, w: g.w, h: g.h }
        emit_rect flat, (spec[:from] || :dark), nil
        return flat
      end
      grid = @args.grid
      w = grid.w
      h = grid.h
      vgradient({ x: 0, y: 0, w: w, h: h },
                 spec[:from] || :dark, spec[:to] || :panel_d, 24)
      glows = spec.key?(:glows) ? spec[:glows] : default_backdrop_glows
      pulse = 0.82 + (0.18 * Math.sin(Kernel.tick_count * 0.03))
      glows.each do |g|
        size = g[:r] * w * 2.0
        emit_radial({ x: (g[:x] * w) - (size / 2.0),
                      y: (g[:y] * h) - (size / 2.0),
                      w: size, h: size },
                    g[:color], nil, (g[:alpha] * pulse).to_i)
      end
      count = spec.key?(:specks) ? spec[:specks].to_i : 36
      draw_backdrop_specks count if count > 0
      { x: 0, y: 0, w: w, h: h }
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
        # The top highlight is translucent, which would put a colour on
        # screen that is not in the palette; pixel mode leaves it out.
        unless Pixel.on?
          hi_h = r[:h] < 1 ? r[:h] : 1
          emit_rect({ x: r[:x], y: r[:y] + r[:h] - hi_h,
                      w: fill_w, h: hi_h },
                    Style.get(:edge), 100)
        end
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
      return measure_text(str, size_enum) if size_enum.is_a?(Hash)
      if Pixel.on?
        pm = pixel_metrics({})
        return PixelFont.measure(str.to_s, pm[:scale], pm[:track], pm[:bold])
      end
      # No size and no face named: measure what draw.text would draw for the
      # same string, which is body text in the regular face. A plate measured
      # at the engine default size would not contain the label it is for.
      if size_enum.nil? && size_px.nil? && font.nil?
        return measure_text(str, {})
      end
      measure_raw(str, size_enum, size_px, font)
    end

    def text_rect(str, spec = {})
      tw, th = measure_text(str, spec)
      { w: tw, h: th }
    end

    # Natural pixel size of a texture.
    def sprite_size(path)
      natural_size path, nil, nil
    end

    private

    # Emit a primitive with its marker into the ordered list.
    #
    # Pixel mode converts here and only here: a cart's coordinates are logical
    # pixels, and every edge is snapped to a whole logical pixel before it is
    # multiplied by the integer scale.
    def emit(prim, marker)
      prim = to_device(prim) if Pixel.on?
      prim[:primitive_marker] = marker
      outputs.primitives << prim
      prim
    end

    # Logical pixels -> device pixels. Texture-space keys (source_*, tile_*)
    # are left alone: they address the texture, not the screen.
    def to_device(prim)
      return prim unless prim.is_a?(Hash)
      s = Pixel.scale
      out = prim.dup
      out[:x] = Pixel.sx(out[:x]) if out.key?(:x)
      out[:y] = Pixel.sy(out[:y]) if out.key?(:y)
      out[:w] = out[:w].round * s if out.key?(:w)
      out[:h] = out[:h].round * s if out.key?(:h)
      out[:x2] = Pixel.sx(out[:x2]) if out.key?(:x2)
      out[:y2] = Pixel.sy(out[:y2]) if out.key?(:y2)
      out[:x3] = Pixel.sx(out[:x3]) if out.key?(:x3)
      out[:y3] = Pixel.sy(out[:y3]) if out.key?(:y3)
      out
    end

    # --- pixel mode ------------------------------------------------------

    # Is this text drawn from the pixel face? Always in pixel mode; outside
    # it, a call can ask for it with pixel: true.
    def pixel_text?(spec)
      return true if Pixel.on?
      spec[:pixel] ? true : false
    end

    # The pixel face's own metrics: a whole number of font scales, whole
    # pixels of tracking, and whether the weight asks for the doubled glyph.
    def pixel_metrics(spec)
      role = spec[:role]
      ramp = if Pixel.on?
               role ? Style.type(role) : Style.type(:body)
             else
               # A call that asks for pixel: true outside pixel mode gets the
               # pixel ramp, so the face is drawn at its own sizes rather
               # than at the desktop type scale.
               table = Console::Pixel::TYPE
               table[role.nil? ? :body : role.to_sym] || table[:body]
             end
      px = spec[:size_px]
      px = ramp[:px] if px.nil? && spec[:size_enum].nil?
      px = PixelFont::LINE_H if px.nil?
      scale = PixelFont.scale_for px
      if spec[:scale]
        scale = (scale * spec[:scale].to_f).round
        scale = 1 if scale < 1
      end
      track = if spec.key?(:track)
                spec[:track].to_i
              elsif ramp
                ramp[:track].to_i
              else
                0
              end
      weight = spec[:weight] || (ramp && ramp[:weight])
      { scale: scale, track: track, bold: weight.to_s == 'bold' }
    end

    # Text drawn from the pixel face, one glyph sprite per character, every
    # glyph on a whole pixel. Returns the rect the text occupies in the
    # cart's own coordinate space (logical pixels in pixel mode).
    def pixel_text(str, spec = {})
      str = str.to_s
      color = spec[:color] || Style.get(:text)
      alpha = spec[:alpha]
      m = pixel_metrics spec
      tw, th = PixelFont.measure(str, m[:scale], m[:track], m[:bold])
      ax, ay = resolve_anchor(spec)

      box = strip_color(spec).merge(w: tw, h: th)
      box.delete :anchor_x
      box.delete :anchor_y
      pt = Pixel.on? ? logical_transform(resolve_raw(box)) : resolve(box)
      start_x = (pt[:x] - (tw * ax)).round
      base_y = (pt[:y] - (th * ay)).round

      # The atlas is white; the colour is applied once, as the tint below.
      tex = PixelFont.atlas(@args)
      unit = m[:scale]
      step = (PixelFont::CELL_W + PixelFont::GAP + m[:track] + (m[:bold] ? 1 : 0)) * m[:scale]
      tint = Palette.to_hash(color, alpha)
      y = base_y
      str.split("\n").each do |line|
        x = start_x
        line.each_char do |ch|
          cell = PixelFont.cell ch
          if cell.nil?
            PixelFont.note_missing ch unless ch == ' '
          else
            prim = { x: x, y: y,
                     w: PixelFont::CELL_W * unit,
                     h: PixelFont::CELL_H * unit,
                     path: tex,
                     tile_x: cell[0] * PixelFont::PITCH_W,
                     tile_y: cell[1] * PixelFont::PITCH_H,
                     tile_w: PixelFont::CELL_W,
                     tile_h: PixelFont::CELL_H,
                     scale_quality_enum: 0 }
            prim.merge!(tint)
            emit(prim, :sprite)
            if m[:bold]
              # Pixel-bold: the same glyph again, one pixel to the right.
              bold_prim = prim.dup
              bold_prim[:x] = x + unit
              emit(bold_prim, :sprite)
            end
          end
          x += step
        end
        y -= PixelFont::LINE_H * m[:scale]
      end

      { x: start_x, y: base_y, w: tw, h: th }
    end

    # A hard-edged disc rasterised on the logical pixel grid.
    def pixel_circle(spec = {})
      color = spec[:color] || :white
      alpha = spec[:alpha]
      radius = spec[:r] || spec[:radius]
      rx = spec[:rx] || radius
      ry = spec[:ry] || radius
      rx = (spec[:w] / 2.0) if rx.nil? && spec[:w]
      ry = (spec[:h] / 2.0) if ry.nil? && spec[:h]
      rx = ry if rx.nil?
      ry = rx if ry.nil?
      rx = rx.to_f
      ry = ry.to_f
      cx = spec[:cx] || spec[:x] || 0.0
      cy = spec[:cy] || spec[:y] || 0.0
      raw = if spec[:top]
              resolve_raw({ x: cx - rx, top: spec[:top], w: rx * 2, h: ry * 2 })
            elsif spec[:place]
              resolve_raw(spec.merge(w: spec[:w] || (rx * 2.0),
                                     h: spec[:h] || (ry * 2.0)))
            else
              { x: cx - rx, y: cy - ry, w: rx * 2, h: ry * 2 }
            end
      lbox = logical_transform(raw)
      wi = lbox[:w].round
      hi = lbox[:h].round
      wi = 512 if wi > 512
      hi = 512 if hi > 512
      box = { x: lbox[:x].round, y: lbox[:y].round, w: wi, h: hi }
      return box if wi < 1 || hi < 1
      name = pixel_shape_texture(:disc, wi, hi, 0)
      prim = { x: box[:x], y: box[:y], w: wi, h: hi,
               path: name, scale_quality_enum: 0 }
      prim.merge!(Palette.to_hash(color, alpha))
      emit(prim, :sprite)
      box
    end

    # A hard-edged ring rasterised on the logical pixel grid.
    def pixel_ring(spec = {})
      color = spec[:color] || :white
      alpha = spec[:alpha]
      radius = (spec[:r] || spec[:radius] || 0).to_f
      return { x: 0, y: 0, w: 0, h: 0 } if radius <= 0
      thickness = spec.key?(:thickness) ? spec[:thickness] : spec[:t]
      thickness = 2.0 if thickness.nil?
      thickness = thickness.to_f
      thickness = radius if thickness > radius
      cx = spec[:cx] || spec[:x] || 0.0
      cy = spec[:cy] || spec[:y] || 0.0
      lbox = logical_transform({ x: cx - radius, y: cy - radius,
                                  w: radius * 2.0, h: radius * 2.0 })
      wi = lbox[:w].round
      hi = lbox[:h].round
      wi = 512 if wi > 512
      hi = 512 if hi > 512
      box = { x: lbox[:x].round, y: lbox[:y].round, w: wi, h: hi }
      return box if wi < 1 || hi < 1
      inner_r = radius - thickness
      inner = inner_r > 0 ? (inner_r / radius) : 0.0
      name = pixel_shape_texture(:ring, wi, hi, (inner * inner * 1000).to_i)
      prim = { x: box[:x], y: box[:y], w: wi, h: hi,
               path: name, scale_quality_enum: 0 }
      prim.merge!(Palette.to_hash(color, alpha))
      emit(prim, :sprite)
      box
    end

    # A white, hard-edged disc or ring texture at LOGICAL resolution, tinted
    # through the sprite. Keyed by its size and inner ratio, so a pulsing
    # ring reuses one texture.
    def pixel_shape_texture(kind, wi, hi, inner_key)
      key = "pixel_#{kind}_#{wi}x#{hi}_#{inner_key}"
      cached = @textures[key]
      return cached if cached
      name = self.class.next_texture_name("px#{kind}")
      pa = @args.pixel_array(name)
      pa.width = wi
      pa.height = hi
      pa.pixels.fill 0, 0, wi * hi
      cx = (wi - 1) / 2.0
      cy = (hi - 1) / 2.0
      rx = wi / 2.0
      ry = hi / 2.0
      inner = inner_key / 1000.0
      y = 0
      while y < hi
        x = 0
        while x < wi
          dx = (x - cx) / rx
          dy = (y - cy) / ry
          d = (dx * dx) + (dy * dy)
          if d <= 1.0 && (inner <= 0.0 || d >= inner)
            pa.pixels[(y * wi) + x] = 0xFFFFFFFF
          end
          x += 1
        end
        y += 1
      end
      @textures[key] = name
      name
    end

    # A polygon rasterised on the logical pixel grid: hard edges, one texture
    # pixel per logical pixel, nearest-neighbour on the way out. Returns the
    # logical bounding rect.
    def pixel_polygon(points, color, alpha)
      pts = points.map do |pt|
        t = logical_transform({ x: pt[0], y: pt[1], w: 0, h: 0 })
        [t[:x], t[:y]]
      end
      min_x = pts[0][0]
      max_x = pts[0][0]
      min_y = pts[0][1]
      max_y = pts[0][1]
      pts.each do |pt|
        min_x = pt[0] if pt[0] < min_x
        max_x = pt[0] if pt[0] > max_x
        min_y = pt[1] if pt[1] < min_y
        max_y = pt[1] if pt[1] > max_y
      end
      x0 = min_x.floor
      y0 = min_y.floor
      w = max_x.ceil - x0
      h = max_y.ceil - y0
      box = { x: x0, y: y0, w: w, h: h }
      return box if w <= 0 || h <= 0 || w > 2048 || h > 2048
      # Texture space is top-down: row 0 is the TOP row of the box.
      local = pts.map { |pt| [pt[0] - x0, (y0 + h) - pt[1]] }
      name = pixel_polygon_texture(local, w, h)
      prim = { x: x0, y: y0, w: w, h: h, path: name, scale_quality_enum: 0 }
      col = Palette.to_hash(color, alpha)
      col[:a] = 255 if col[:a].nil?
      prim.merge!(col)
      emit(prim, :sprite)
      box
    end

    # A white, hard-edged polygon texture: a pixel is ink when its CENTRE is
    # inside the shape (even-odd), so an edge is a whole pixel or nothing.
    def pixel_polygon_texture(pts, w, h)
      key = "pxpoly_#{w}x#{h}_" +
            pts.map { |p| "#{p[0].round},#{p[1].round}" }.join(';')
      cached = @textures[key]
      return cached if cached
      name = self.class.next_texture_name('pxpoly')
      pa = @args.pixel_array(name)
      pa.width = w
      pa.height = h
      pixels = Array.new(w * h, 0)
      n = pts.size
      row = 0
      while row < h
        sy = row + 0.5
        xs = []
        i = 0
        while i < n
          a = pts[i]
          b = pts[(i + 1) % n]
          ay = a[1]
          by = b[1]
          if (ay > sy) != (by > sy)
            xs << (a[0] + ((sy - ay) * (b[0] - a[0]) / (by - ay)))
          end
          i += 1
        end
        # Insertion sort, as polygon_texture does: n is tiny and this needs
        # no method this mruby might not have.
        j = 1
        while j < xs.size
          v = xs[j]
          k = j - 1
          while k >= 0 && xs[k] > v
            xs[k + 1] = xs[k]
            k -= 1
          end
          xs[k + 1] = v
          j += 1
        end
        j = 0
        base = row * w
        while j + 1 < xs.size
          xa = xs[j]
          xb = xs[j + 1]
          j += 2
          from = (xa - 0.5).ceil
          to = (xb - 0.5).ceil - 1
          from = 0 if from < 0
          to = w - 1 if to > w - 1
          x = from
          while x <= to
            pixels[base + x] = 0xFFFFFFFF
            x += 1
          end
        end
        row += 1
      end
      pa.pixels = pixels
      @textures[key] = name
      name
    end

    # Emit a rect that has ALREADY been resolved (and therefore already has the
    # camera applied). Primitives that consume another primitive's resolved
    # output must use these instead of rect/border, which resolve -- and so
    # transform -- a second time.
    def emit_rect(r, color, alpha)
      col = Palette.to_hash(color, alpha)
      prim = { x: r[:x], y: r[:y], w: r[:w], h: r[:h] }.merge(col)
      emit(prim, :solid)
      r
    end

    def emit_border(r, color, alpha = nil, thickness = 1)
      thickness = thickness.to_i
      thickness = 1 if thickness < 1
      return pixel_border(r, color, thickness) if Pixel.on?
      col = Palette.to_hash(color, alpha)
      thickness.times do |i|
        w = r[:w] - (i * 2)
        h = r[:h] - (i * 2)
        next if w < 0 || h < 0
        emit({ x: r[:x] + i, y: r[:y] + i, w: w, h: h }.merge(col), :border)
      end
      r
    end

    # The colour for a pixel-mode border, ring or line: the palette colour,
    # fully opaque. An alpha blend is what puts a colour on screen that is not
    # in the palette, so these three never take one.
    def pixel_opaque(color)
      col = Palette.to_hash color
      col[:a] = 255
      col
    end

    # A pixel-mode border: one whole LOGICAL pixel per ring, drawn as four
    # opaque rects. The engine's :border primitive is a hairline one DEVICE
    # pixel wide whatever the scale, so at 4x it would be a quarter of a
    # logical pixel and would not line up with the grid.
    def pixel_border(r, color, thickness)
      col = pixel_opaque(color)
      x0 = r[:x].round
      y0 = r[:y].round
      w0 = r[:w].round
      h0 = r[:h].round
      thickness.times do |i|
        w = w0 - (i * 2)
        h = h0 - (i * 2)
        next if w < 1 || h < 1
        emit({ x: x0 + i, y: y0 + i, w: w, h: 1 }.merge(col), :solid)
        emit({ x: x0 + i, y: y0 + h0 - 1 - i, w: w, h: 1 }.merge(col), :solid)
        emit({ x: x0 + i, y: y0 + i, w: 1, h: h }.merge(col), :solid)
        emit({ x: x0 + w0 - 1 - i, y: y0 + i, w: 1, h: h }.merge(col), :solid)
      end
      r
    end

    # A pixel-mode line: whole logical pixels in an opaque palette colour. An
    # axis-aligned line is one rect; any other is walked pixel by pixel, so a
    # diagonal is the staircase a pixel artist would draw and never an engine
    # hairline one device pixel wide.
    def pixel_line(x1, y1, x2, y2, color, thickness)
      col = pixel_opaque(color)
      a = logical_transform({ x: x1, y: y1, w: 0, h: 0 })
      b = logical_transform({ x: x2, y: y2, w: 0, h: 0 })
      ax = a[:x].round
      ay = a[:y].round
      bx = b[:x].round
      by = b[:y].round
      t = thickness.to_i
      t = 1 if t < 1
      # A thicker line grows downwards and to the right of its endpoints, so
      # a 1px line sits exactly on them.
      off = -(((t - 1) / 2.0).floor).to_i
      if ay == by
        x = ax < bx ? ax : bx
        emit({ x: x, y: ay + off, w: ((bx - ax).abs + 1), h: t }.merge(col), :solid)
        return nil
      end
      if ax == bx
        y = ay < by ? ay : by
        emit({ x: ax + off, y: y, w: t, h: ((by - ay).abs + 1) }.merge(col), :solid)
        return nil
      end
      dx = (bx - ax).abs
      dy = -((by - ay).abs)
      sx = ax < bx ? 1 : -1
      sy = ay < by ? 1 : -1
      err = dx + dy
      x = ax
      y = ay
      steps = 0
      while true
        emit({ x: x + off, y: y + off, w: t, h: t }.merge(col), :solid)
        break if x == bx && y == by
        e2 = 2 * err
        if e2 >= dy
          err += dy
          x += sx
        end
        if e2 <= dx
          err += dx
          y += sy
        end
        steps += 1
        break if steps > 4096
      end
      nil
    end

    def emit_panel_highlight(r, radius, alpha)
      return unless r[:w] > 2 && r[:h] > 2
      edge_alpha = alpha ? [alpha, 100].min : 100
      inset = radius > 0 ? radius : 1
      hw = r[:w] - (inset * 2)
      return unless hw > 0
      emit_rect({ x: r[:x] + inset, y: r[:y] + r[:h] - 2, w: hw, h: 1 },
                Style.get(:edge), edge_alpha)
    end

    # --- ordered-primitive helpers ---------------------------------------

    def infer_marker(p)
      return p[:primitive_marker].to_sym if p[:primitive_marker]
      return :label if p.key?(:text)
      if p.key?(:path)
        return :solid if p[:path] == :solid
        return :sprite
      end
      return :line if p.key?(:x2) || p.key?(:y2)
      :solid
    end

    def resolve_raw_path(path)
      if path.is_a?(Symbol)
        return path if path == :solid
        return path if Sprites.generated?(path)
        if Sprites.exists?(path)
          return Sprites.path(path)
        end
        Console.warn "draw.raw: sprite not found: #{path}" if Console.respond_to?(:warn)
        return nil
      end
      return path unless path.is_a?(String)
      return path if path.empty? || path.include?('://')
      resolved = Assets.resolve(path)
      if DR.stat_file(resolved)
        resolved
      else
        Console.warn "draw.raw: asset not found: #{path}" if Console.respond_to?(:warn)
        nil
      end
    end

    def triangle_spec?(spec)
      !spec[:x2].nil? && !spec[:y2].nil? && !spec[:x3].nil? && !spec[:y3].nil?
    end

    def emit_triangle_sprite(spec, path)
      x0 = spec[:x] || 0.0
      y0 = spec[:y] || 0.0
      y0 = logical_grid.h - spec[:top] if spec[:y].nil? && spec[:top]
      pa = transform_point(x0, y0)
      pb = transform_point(spec[:x2], spec[:y2])
      pc = transform_point(spec[:x3], spec[:y3])

      prim = { path: path }
      color = spec[:color]
      alpha = spec[:alpha]
      if color
        tint = Palette.to_hash(color, alpha)
        # Triangle rendering reads the per-vertex alpha; a missing :a would
        # make a tinted triangle invisible instead of opaque.
        tint[:a] = 255 if tint[:a].nil?
        prim = prim.merge(tint)
      elsif alpha
        prim = prim.merge(Palette.to_hash(:white, alpha))
      end
      prim = apply_sprite_extras(prim, spec)
      prim[:x] = pa[0]
      prim[:y] = pa[1]
      prim[:x2] = pb[0]
      prim[:y2] = pb[1]
      prim[:x3] = pc[0]
      prim[:y3] = pc[1]

      unless spec.key?(:source_x2) || spec.key?(:source_x3)
        nw, nh = natural_size(path, nil, nil)
        if nw.to_f > 0 && nh.to_f > 0
          prim[:source_x] = 0 unless spec.key?(:source_x)
          prim[:source_y] = 0 unless spec.key?(:source_y)
          prim[:source_x2] = nw
          prim[:source_y2] = 0
          prim[:source_x3] = 0
          prim[:source_y3] = nh
        end
      end
      emit(prim, :sprite)
      bounds_of_points([pa, pb, pc])
    end

    def bounds_of_points(pts)
      min_x = pts[0][0]
      max_x = pts[0][0]
      min_y = pts[0][1]
      max_y = pts[0][1]
      pts.each do |pt|
        min_x = pt[0] if pt[0] < min_x
        max_x = pt[0] if pt[0] > max_x
        min_y = pt[1] if pt[1] < min_y
        max_y = pt[1] if pt[1] > max_y
      end
      { x: min_x, y: min_y, w: max_x - min_x, h: max_y - min_y }
    end

    # --- text helpers -----------------------------------------------------

    def resolve_anchor(spec)
      ax = spec[:anchor_x]
      if ax.nil?
        case spec[:align]
        when :center then ax = 0.5
        when :right then ax = 1.0
        else ax = 0.0
        end
      end
      ay = spec[:anchor_y]
      ay = 0.0 if ay.nil?
      [ax, ay]
    end

    # Resolve role/scale/size/tracking once, for text, tracked and measurement.
    def text_metrics(str, spec)
      scale = (spec[:scale] || 1.0).to_f
      role = spec[:role]
      size_enum = spec[:size_enum]
      size_px = spec[:size_px]
      ramp = role ? Style.type(role) : nil
      # Text that names neither a role nor a size is body text. Falling
      # through to DragonRuby's own default size is the one mistake a cart
      # makes by accident, and CART_STYLE.md bans what it produces.
      if ramp.nil? && size_px.nil? && size_enum.nil?
        ramp = Style.type(:body)
      end
      if size_px.nil? && size_enum.nil? && ramp
        size_px = ramp[:px]
      end
      if scale != 1.0
        if size_px
          size_px = size_px.to_f * scale
        else
          base_px = 22.0 + ((size_enum || 0).to_f * 2.0)
          size_px = base_px * scale
          size_enum = nil
        end
      end
      base_track = if spec.key?(:track)
                     spec[:track].to_f
                   elsif ramp
                     ramp[:track].to_f
                   else
                     0.0
                   end
      track = base_track * scale
      font = resolve_font spec, ramp
      { size_enum: size_enum, size_px: size_px, font: font,
        track: track, scale: scale, role: role }
    end

    # Which face a piece of text is drawn in. In order: an explicit path;
    # one of the console's font tokens by name (:mono, :bold, :regular,
    # :cjk); `mono: true` for the numbers face; and otherwise the weight the
    # role asks for -- display, title and heading are bold, everything else
    # is regular.
    def resolve_font(spec, ramp)
      explicit = spec[:font]
      return explicit if explicit.is_a?(String)
      return font_token(explicit) if explicit.is_a?(Symbol)
      return font_token(:mono) if spec[:mono]
      weight = spec[:weight] || (ramp && ramp[:weight])
      Style.font_for weight
    end

    def font_token(name)
      case name.to_sym
      when :mono then Style.get(:font_mono)
      when :bold then Style.get(:font_bold)
      when :cjk then Style.get(:font_cjk)
      when :regular then Style.get(:font)
      else
        Console.warn "unknown font token #{name} (have: mono, bold, regular, cjk)" if Console.respond_to?(:warn)
        Style.get(:font)
      end
    end

    def measure_raw(str, size_enum = nil, size_px = nil, font = nil)
      # Measuring has to use the face the label will be drawn in, or a
      # measured box is right for a font nobody can see.
      font = Style.get(:font) if font.nil?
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

    # --- surface helpers --------------------------------------------------

    def rgba_of(color, alpha = nil)
      h = Palette.to_hash(color, alpha)
      [h[:r].to_i & 255, h[:g].to_i & 255, h[:b].to_i & 255,
       (h[:a].nil? ? 255 : h[:a].to_i) & 255]
    end

    # Generate (or fetch) the small rounded surface skin used by 9-slice.
    # `r_eff` is the corner radius in pixels; the texture is 2r+2 square
    # (corner, 2px stretchable centre, corner) with fill, border, highlight or
    # outline stroke baked into its pixels.
    def skin_texture(r_eff, outline, fill_rgba, border_rgba, stroke_rgba,
                     edge_rgba, thickness)
      fill_key = fill_rgba ? fill_rgba.join(',') : '-'
      border_key = border_rgba ? border_rgba.join(',') : '-'
      stroke_key = stroke_rgba ? stroke_rgba.join(',') : '-'
      edge_key = edge_rgba ? edge_rgba.join(',') : '-'
      key = "skin_#{r_eff}_#{outline ? 1 : 0}_#{thickness}_#{fill_key}_#{border_key}_#{stroke_key}_#{edge_key}"
      cached = @textures[key]
      return [cached, (r_eff * 2) + 2] if cached

      s = (r_eff * 2) + 2
      name = self.class.next_texture_name('skin')
      pa = @args.pixel_array(name)
      pa.width = s
      pa.height = s

      highlight = !outline && !edge_rgba.nil? && !fill_rgba.nil?
      if highlight
        blend_a = edge_rgba[3] / 255.0
        hl_r = (fill_rgba[0] * (1.0 - blend_a)) + (edge_rgba[0] * blend_a)
        hl_g = (fill_rgba[1] * (1.0 - blend_a)) + (edge_rgba[1] * blend_a)
        hl_b = (fill_rgba[2] * (1.0 - blend_a)) + (edge_rgba[2] * blend_a)
        hl_rgb = [hl_r.to_i, hl_g.to_i, hl_b.to_i]
      end

      inset = outline ? 0 : (border_rgba ? thickness : 0)
      inner_rad = r_eff - inset
      inner_rad = 0 if inner_rad < 0
      stroke_inset = thickness
      stroke_rad = r_eff - thickness
      stroke_rad = 0 if stroke_rad < 0

      s.times do |py|
        s.times do |px|
          value = 0
          outer_cov = sample_coverage(px, py, s, r_eff, 0, r_eff)
          if outer_cov > 0.0
            if outline
              inner_cov = sample_coverage(px, py, s, stroke_rad,
                                          stroke_inset, r_eff)
              cov = outer_cov - inner_cov
              if cov > 0.0
                cov = 1.0 if cov > 1.0
                a = (stroke_rgba[3] * cov).to_i
                value = Sprites.rgba([stroke_rgba[0], stroke_rgba[1],
                                      stroke_rgba[2]], a)
              end
            else
              cx = px + 0.5
              cy = py + 0.5
              inside_inner = point_in_rounded(cx, cy, inset, inset,
                                              s - (inset * 2), s - (inset * 2),
                                              inner_rad)
              if inside_inner
                if highlight && py == (s - inset - 1)
                  value = Sprites.rgba(hl_rgb, fill_rgba[3])
                else
                  value = Sprites.rgba([fill_rgba[0], fill_rgba[1],
                                        fill_rgba[2]], fill_rgba[3])
                end
              elsif border_rgba
                a = (border_rgba[3] * outer_cov).to_i
                value = Sprites.rgba([border_rgba[0], border_rgba[1],
                                      border_rgba[2]], a)
              else
                a = (fill_rgba[3] * outer_cov).to_i
                value = Sprites.rgba([fill_rgba[0], fill_rgba[1],
                                      fill_rgba[2]], a)
              end
            end
          end
          row = s - 1 - py
          pa.pixels[(row * s) + px] = value
        end
      end
      @textures[key] = name
      [name, s]
    end

    def point_in_rounded(x, y, x0, y0, w, h, rad)
      x1 = x0 + w
      y1 = y0 + h
      return false if x < x0 || y < y0 || x > x1 || y > y1
      return true if rad <= 0
      cx = if x < x0 + rad
             x0 + rad
           elsif x > x1 - rad
             x1 - rad
           else
             x
           end
      cy = if y < y0 + rad
             y0 + rad
           elsif y > y1 - rad
             y1 - rad
           else
             y
           end
      dx = x - cx
      dy = y - cy
      (dx * dx) + (dy * dy) <= (rad * rad)
    end

    # 4x4 supersampled coverage of a rounded rect within one texture pixel.
    # Sixteen samples give the cached 9-slice skin 17 possible coverage levels
    # per pixel instead of 5, so panel corners get a smooth arc rather than a
    # four-step staircase. The skin is generated once per radius/colour pair
    # and cached, so this costs nothing per frame.
    def sample_coverage(px, py, s, rad, inset, unused)
      hits = 0
      4.times do |ix|
        4.times do |iy|
          x = px + 0.125 + (ix * 0.25)
          y = py + 0.125 + (iy * 0.25)
          hits += 1 if point_in_rounded(x, y, inset, inset,
                                        s - (inset * 2), s - (inset * 2), rad)
        end
      end
      hits / 16.0
    end

    # Draw a rounded surface as a 9-slice of the cached skin texture: nine
    # non-overlapping sprites (four corners, four stretched edges, centre).
    def rounded_surface(r, radius, fill_rgba, border_rgba, stroke_rgba,
                        edge_rgba, thickness, outline)
      w = r[:w]
      h = r[:h]
      return false if w <= 1 || h <= 1
      r_eff = radius.to_i
      half_w = (w / 2.0).to_i
      half_h = (h / 2.0).to_i
      r_eff = half_w if r_eff > half_w
      r_eff = half_h if r_eff > half_h
      return false if r_eff < 1
      tex, s = skin_texture(r_eff, outline, fill_rgba, border_rgba,
                            stroke_rgba, edge_rgba, thickness)
      emit_9slice(r, tex, s, r_eff)
      true
    end

    def emit_9slice(r, tex, s, r_eff)
      x = r[:x]
      y = r[:y]
      w = r[:w]
      h = r[:h]
      mid_w = w - (r_eff * 2)
      mid_h = h - (r_eff * 2)
      xs = [
        [x, 0, r_eff, r_eff],
        [x + r_eff, r_eff, 2, mid_w],
        [x + w - r_eff, r_eff + 2, r_eff, r_eff]
      ]
      ys = [
        [y, 0, r_eff, r_eff],
        [y + r_eff, r_eff, 2, mid_h],
        [y + h - r_eff, r_eff + 2, r_eff, r_eff]
      ]
      ys.each do |dy, sy, sh, dh|
        next if dh <= 0
        xs.each do |dx, sx, sw, dw|
          next if dw <= 0
          prim = { x: dx, y: dy, w: dw, h: dh,
                   path: tex,
                   source_x: sx, source_y: sy,
                   source_w: sw, source_h: sh,
                   scale_quality_enum: 0 }
          emit(prim, :sprite)
        end
      end
    end

    def drop_shadow(r, radius, elevation)
      off = elevation_offset(elevation)
      return if off.nil? || off <= 0
      shadow = { x: r[:x] + (off / 2.0), y: r[:y] - off,
                 w: r[:w], h: r[:h] }
      if radius > 0 && r[:w] > 2 && r[:h] > 2
        rgba = rgba_of(:black, 90)
        unless rounded_surface(shadow, radius, rgba, nil, nil, nil, 0, false)
          emit_rect shadow, :black, 90
        end
      else
        emit_rect shadow, :black, 90
      end
    end

    def elevation_offset(elevation)
      return nil if elevation.nil? || elevation == false
      if elevation.is_a?(Symbol)
        table = Style.get(:elevation)
        table.is_a?(Hash) ? table[elevation] : nil
      else
        elevation.to_i
      end
    end

    def expand_rect(r, by)
      { x: r[:x] - by, y: r[:y] - by, w: r[:w] + (by * 2), h: r[:h] + (by * 2) }
    end

    # Blend two colours. `t` is 0 for the first and 1 for the second.
    def mix(a, b, t)
      ca = Palette.to_hash a
      cb = Palette.to_hash b
      rgb = [((ca[:r] * (1 - t)) + (cb[:r] * t)).to_i,
             ((ca[:g] * (1 - t)) + (cb[:g] * t)).to_i,
             ((ca[:b] * (1 - t)) + (cb[:b] * t)).to_i]
      # A blended colour is not a palette colour. In pixel mode it snaps to
      # the nearest of the sixteen, so a gradient band or a hover tint stays
      # on the palette.
      return Pixel.nearest(rgb) if Pixel.on?
      { r: rgb[0], g: rgb[1], b: rgb[2] }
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

    def apply_sprite_extras(prim, spec)
      SPRITE_EXTRA_KEYS.each do |k|
        prim[k] = spec[k] if spec[k]
      end
      prim
    end

    # --- backdrop helpers ------------------------------------------------

    # Where the default glows sit, as fractions of the screen. Two is enough
    # to stop a gradient reading as a flat wash: one warm corner, one cool.
    def default_backdrop_glows
      [{ x: 0.16, y: 0.88, r: 0.34, color: :accent, alpha: 54 },
       { x: 0.88, y: 0.10, r: 0.30, color: :accent2, alpha: 36 }]
    end

    # A fixed scatter of twinkling specks. The positions come from the index,
    # not from rand, so the same frame is the same picture on every run and a
    # capture can be compared against the last one.
    def draw_backdrop_specks(count)
      grid = @args.grid
      t = Kernel.tick_count
      i = 0
      while i < count
        sx = speck_value i, 3
        sy = speck_value i, 7
        phase = speck_value(i, 11) * 6.2832
        size = 1.0 + (speck_value(i, 13) * 1.6)
        twinkle = 0.5 + (0.5 * Math.sin((t * 0.045) + phase))
        circle x: sx * grid.w, y: sy * grid.h, r: size,
               color: :text, alpha: (18 + (66 * twinkle)).to_i
        i += 1
      end
      nil
    end

    # A repeatable pseudo-random 0.0..1.0 from an index and a salt.
    def speck_value(i, salt)
      v = Math.sin(((i + 1) * 12.9898) + (salt * 78.233)) * 43758.5453
      v - v.floor
    end

    # --- runtime textures ------------------------------------------------

    # Rasterise a closed polygon into a white coverage texture using
    # 8-subrow scanline sampling with exact horizontal pixel coverage.
    # Points are in top-down texture space (row 0 is the top row). Cached by
    # the quantised geometry, so the expensive work happens once per shape.
    def polygon_texture(pts, w, h)
      key = "poly_#{w}x#{h}_" + pts.map { |p| "#{p[0]},#{p[1]}" }.join(';')
      cached = @textures[key]
      return cached if cached
      n = pts.size
      cov = Array.new(w * h, 0.0)
      sub = 8
      inv = 1.0 / sub
      row = 0
      while row < h
        s = 0
        while s < sub
          sy = row + ((s + 0.5) * inv)
          xs = []
          i = 0
          while i < n
            a = pts[i]
            b = pts[(i + 1) % n]
            ay = a[1]
            by = b[1]
            if (ay > sy) != (by > sy)
              xs << (a[0] + ((sy - ay) * (b[0] - a[0]) / (by - ay)))
            end
            i += 1
          end
          j = 1
          while j < xs.size
            v = xs[j]
            k = j - 1
            while k >= 0 && xs[k] > v
              xs[k + 1] = xs[k]
              k -= 1
            end
            xs[k + 1] = v
            j += 1
          end
          j = 0
          base = row * w
          while j + 1 < xs.size
            xa = xs[j]
            xb = xs[j + 1]
            j += 2
            if xb > xa
              xa = 0.0 if xa < 0.0
              xb = w.to_f if xb > w
              if xb > xa
                pa_x = xa.floor
                pb_x = xb.ceil - 1
                pb_x = w - 1 if pb_x > w - 1
                p = pa_x
                while p <= pb_x
                  left = p > xa ? p.to_f : xa
                  right = (p + 1) < xb ? (p + 1).to_f : xb
                  cov[base + p] += (right - left) * inv if right > left
                  p += 1
                end
              end
            end
          end
          s += 1
        end
        row += 1
      end
      name = self.class.next_texture_name('poly')
      pa = @args.pixel_array(name)
      pa.width = w
      pa.height = h
      pixels = Array.new(w * h, 0)
      i = 0
      while i < w * h
        c = cov[i]
        a = if c <= 0.0
              0
            elsif c >= 1.0
              255
            else
              (c * 255.0 + 0.5).to_i
            end
        pixels[i] = (a << 24) | 0x00FFFFFF
        i += 1
      end
      pa.pixels = pixels
      @textures[key] = name
    end

    def solid_texture
      name = :console_draw_solid_16
      return name if @textures[name]
      pa = @args.pixel_array(name)
      pa.width = 16
      pa.height = 16
      pa.pixels.fill(Sprites.rgba([255, 255, 255], 255), 0, 256)
      @textures[name] = true
      name
    end

    def circle_texture(wi, hi)
      key = "disc_#{wi}x#{hi}"
      cached = @textures[key]
      return cached if cached
      name = self.class.next_texture_name('disc')
      pa = @args.pixel_array(name)
      pa.width = wi
      pa.height = hi
      cx = wi / 2.0
      cy = hi / 2.0
      rx = wi / 2.0
      ry = hi / 2.0
      scale = rx < ry ? rx : ry
      hi.times do |py|
        wi.times do |px|
          dx = (px + 0.5) - cx
          dy = (py + 0.5) - cy
          nd = Math.sqrt(((dx * dx) / (rx * rx)) + ((dy * dy) / (ry * ry)))
          cov = ((1.0 - nd) * scale) + 0.5
          a = if cov <= 0.0
                0
              elsif cov >= 1.0
                255
              else
                (cov * 255).to_i
              end
          pa.pixels[(py * wi) + px] = (a << 24) | 0x00FFFFFF
        end
      end
      @textures[key] = name
    end

    def ring_texture(q)
      key = "ring_#{q}"
      cached = @textures[key]
      return cached if cached
      size = 128
      name = self.class.next_texture_name('ring')
      pa = @args.pixel_array(name)
      pa.width = size
      pa.height = size
      ro = size / 2.0
      ri = ro - q.to_f
      cx = size / 2.0
      cy = size / 2.0
      size.times do |py|
        size.times do |px|
          dx = (px + 0.5) - cx
          dy = (py + 0.5) - cy
          d = Math.sqrt((dx * dx) + (dy * dy))
          a_out = ro - d + 0.5
          a_in = ri <= 0.0 ? 1.0 : (d - ri + 0.5)
          cov = a_out < a_in ? a_out : a_in
          a = if cov <= 0.0
                0
              elsif cov >= 1.0
                255
              else
                (cov * 255).to_i
              end
          pa.pixels[(py * size) + px] = (a << 24) | 0x00FFFFFF
        end
      end
      @textures[key] = name
    end

    # The alpha a radial gradient's centre is drawn at, before the sprite's
    # own alpha tint is applied.
    def radial_peak(color)
      h = Palette.to_hash color
      h[:a].nil? ? 255 : h[:a].to_i
    end

    # Emit an already-resolved rect as a radial gradient sprite. The texture
    # carries the colours and the SHAPE of the falloff (centre at full
    # strength, edge at ta/fa of it); the caller's alpha is a tint on the
    # sprite. Keeping alpha out of the texture is what lets a pulsing glow
    # reuse one 64x64 texture instead of building a new one per alpha.
    def emit_radial(r, from, to, alpha = nil)
      tex = radial_texture from, to
      peak = radial_peak from
      mult = alpha.nil? ? 1.0 : (alpha.to_f / 255.0)
      a = (peak * mult).to_i
      a = 255 if a > 255
      prim = { x: r[:x], y: r[:y], w: r[:w], h: r[:h],
               path: tex, scale_quality_enum: 1 }
      prim[:a] = a if a < 255
      emit(prim, :sprite)
      r
    end

    # One line primitive, offset `off` pixels along the normal of a segment
    # whose endpoints are already through the camera.
    def emit_line_at(a, b, nx, ny, off, color)
      emit({ x: a[:x] + (nx * off), y: a[:y] + (ny * off),
             x2: b[:x] + (nx * off), y2: b[:y] + (ny * off) }.merge(color),
           :line)
    end

    # The falloff across a glow_line's halo: full strength on the centre row,
    # zero at both edges, flat along its length. Keyed by colour alone, so a
    # beam that pulses its alpha: draws the same texture every frame.
    def beam_texture(color)
      c = Palette.to_hash color
      key = "beam_#{c[:r]},#{c[:g]},#{c[:b]}"
      cached = @textures[key]
      return cached if cached
      w = 4
      h = 64
      name = self.class.next_texture_name('beam')
      pa = @args.pixel_array(name)
      pa.width = w
      pa.height = h
      h.times do |py|
        t = (((py + 0.5) / h.to_f) - 0.5) * 2.0
        f = 1.0 - (t * t)
        f = f * f
        a = (255.0 * f).to_i
        a = 0 if a < 0
        a = 255 if a > 255
        w.times do |px|
          pa.pixels[(py * w) + px] = Sprites.rgba([c[:r], c[:g], c[:b]], a)
        end
      end
      @textures[key] = name
    end

    # The radial falloff texture. Keyed by the two colours and by the RATIO
    # of the edge alpha to the centre alpha -- never by the alpha itself, so
    # an animated glow does not allocate a texture per frame.
    def radial_texture(from, to)
      cf = Palette.to_hash(from)
      transparent = to.nil? || to == :transparent
      ct = if transparent
             { r: cf[:r], g: cf[:g], b: cf[:b], a: 0 }
           else
             Palette.to_hash(to)
           end
      fa = cf[:a].nil? ? 255 : cf[:a].to_i
      ta = ct[:a].nil? ? (transparent ? 0 : 255) : ct[:a].to_i
      ratio = fa > 0 ? (ta.to_f / fa) : 0.0
      ratio = 1.0 if ratio > 1.0
      q = (ratio * 64).round
      key = "radial_#{cf[:r]},#{cf[:g]},#{cf[:b]}_#{ct[:r]},#{ct[:g]},#{ct[:b]}_#{q}"
      cached = @textures[key]
      return cached if cached
      size = 64
      name = self.class.next_texture_name('radial')
      pa = @args.pixel_array(name)
      pa.width = size
      pa.height = size
      edge_a = (q / 64.0) * 255.0
      size.times do |py|
        size.times do |px|
          dx = ((px + 0.5) / size.to_f) - 0.5
          dy = ((py + 0.5) / size.to_f) - 0.5
          d = Math.sqrt((dx * dx) + (dy * dy)) * 2.0
          t = d > 1.0 ? 1.0 : d
          r = (cf[:r] + ((ct[:r] - cf[:r]) * t)).to_i
          g = (cf[:g] + ((ct[:g] - cf[:g]) * t)).to_i
          b = (cf[:b] + ((ct[:b] - cf[:b]) * t)).to_i
          a = (255.0 + ((edge_a - 255.0) * t)).to_i
          pa.pixels[(py * size) + px] = Sprites.rgba([r, g, b], a)
        end
      end
      @textures[key] = name
    end
  end
end
