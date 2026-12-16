# Console::Sprites -- name -> texture resolution, plus procedural generation.
#
# Two jobs:
#
# 1. RESOLUTION. Carts refer to sprites by short name (`:star`,
#    `:'misc/star'`) instead of by path. The index is built once at boot by
#    walking the sprites tree of the booted cart, then the console's own
#    (DR.list_files is not recursive). The cart's files win, so two carts can
#    both have a `sprites/hero.png` without colliding.
#
# 2. ZERO-ART PROTOTYPING. `auto` will synthesise a placeholder texture for any
#    name that has no file, so a cart can be written and played before any art
#    exists. Generated textures are deterministic, so they double as test
#    fixtures.
module Console
  module Sprites
    extend self

    # The logical directory art lives in. Every path built from it goes through
    # Console::Assets, so it is a name and not a location.
    ROOT = Assets::SPRITES_DIR

    class << self
      attr_reader :registry, :generated, :missing
    end

    @registry = {}
    @generated = {}
    @crops = {}
    @missing = []
    @indexed = false

    # --- indexing ---------------------------------------------------------

    # Build the name -> path index. Cheap enough to call once at boot.
    #
    # The cart's own tree is walked first, so a cart's `hero.png` shadows the
    # console's; the console root is then walked as starter art. `||=` in walk
    # is what makes "first one wins" true.
    def index!
      @registry = {}
      @crops = {}
      @indexed = false
      walk "#{Assets.root}/#{ROOT}", '' if Assets.scoped?
      walk ROOT, ''
      @indexed = true
      self
    end

    def indexed?
      @indexed
    end

    def walk(dir, prefix)
      return unless DR.stat_file(dir)
      DR.list_files(dir).each do |entry|
        full = "#{dir}/#{entry}"
        key = prefix.empty? ? entry : "#{prefix}/#{entry}"
        info = DR.stat_file full
        next unless info
        if info[:file_type] == :directory
          walk full, key
        else
          # Register the extension-less key too, preferring the shallowest
          # match. A file with no extension only has the one key.
          dot = key.rindex('.')
          stem = dot && dot > 0 ? key[0, dot] : key
          @registry[stem] ||= full
          @registry[key] ||= full
        end
      end
    end

    # Register an explicit alias. Use this for names that should be short.
    # A path is resolved against the booted cart, so `register :ship,
    # 'sprites/hero/idle/0.png'` inside a cart means that cart's file.
    def register(name, path)
      @registry[name.to_s] = Assets.resolve path
    end

    # Register a sprite that is ONE TILE inside a sheet.
    #
    #   register_sheet :hero, 'sprites/hero.png',
    #                  tile_x: 48, tile_y: 0, tile_w: 16, tile_h: 16
    #
    # The name still resolves to the sheet, but the crop travels with the NAME,
    # so every draw of :hero draws that tile and nothing else. See
    # `register_declared` for the cart-facing form.
    def register_sheet(name, path, crop)
      register name, path
      @crops[name.to_s] = crop if crop
      name
    end

    # The crop registered for a name, or nil.
    def crop(name)
      return nil if name.nil?
      @crops[name.to_s]
    end

    # Register a DECLARED sprite. The declaration is either a plain path or a
    # hash describing a tile inside a sheet:
    #
    #   register_declared :crate, 'sprites/crate.png'
    #   register_declared :hero, { sheet: 'sprites/hero.png', index: 3,
    #                             tile_w: 16, tile_h: 16, cols: 8 }
    #   register_declared :hero, { sheet: 'sprites/hero.png',
    #                             tile_x: 48, tile_y: 0,
    #                             tile_w: 16, tile_h: 16 }
    def register_declared(name, decl)
      if decl.is_a?(Hash)
        sheet = decl[:sheet] || decl[:path]
        register_sheet name, sheet, sheet_crop(decl)
      else
        register name, decl
      end
    end

    # Build a tile crop from a sheet declaration.
    #
    # A grid declaration is numbered from the TOP LEFT, the way a tileset is
    # drawn, so tile 0 is the top-left tile. That matches DragonRuby's tile_*
    # crop, whose origin is top-left.
    def sheet_crop(decl)
      return nil unless decl.is_a?(Hash)
      tw = decl[:tile_w] || 16
      th = decl[:tile_h] || tw
      if decl[:index]
        cols = decl[:cols] || 1
        cols = 1 if cols < 1
        i = decl[:index]
        { tile_x: (i % cols) * tw,
          tile_y: ((i / cols).to_i) * th,
          tile_w: tw,
          tile_h: th }
      elsif decl[:tile_x] || decl[:tile_y]
        { tile_x: decl[:tile_x] || 0,
          tile_y: decl[:tile_y] || 0,
          tile_w: tw,
          tile_h: th }
      end
    end

    # --- resolution -------------------------------------------------------

    # Resolve a sprite reference to something renderable.
    #
    # Order: explicit registry -> index (with and without extension) ->
    # already-generated procedural texture -> a visible warning + :solid.
    def path(name)
      # Already-generated textures are addressed by symbol.
      return name if name.is_a?(Symbol) && generated?(name)

      key = name.to_s
      hit = @registry[key]
      hit ||= @registry[Console::Str.chop(key, '.png')]
      if hit
        # It resolved after all: stop reporting it as missing, or the warning
        # would outlive the problem.
        @missing.delete key
        return hit
      end
      return key.to_sym if @generated[key]

      # A string that already looks like a real asset path is resolved against the
      # cart, so `draw_sprite('sprites/blue.png')` finds the cart's own copy
      # even if the index has not been built.
      return Assets.resolve key if key.include? '/'

      note_missing key
      :solid
    end

    def note_missing(key)
      @missing << key unless @missing.include?(key)
    end

    def missing_names
      @missing.dup
    end

    def exists?(name)
      key = name.to_s
      return true if @registry[key] || @generated[key]
      false
    end

    def generated?(name)
      @generated.key?(name.to_s) || @generated.key?(name)
    end

    # Natural [w, h] of a sprite reference.
    #
    # get_sprite_rect only understands file paths, so generated textures are
    # measured from the pixel array itself.
    def size(name, args = nil)
      # A tile in a sheet is as big as the tile, not as big as the sheet.
      c = crop(name)
      return [c[:tile_w], c[:tile_h]] if c
      p = path(name)
      if p.is_a?(Symbol) && generated?(p)
        recorded = @generated[p.to_s] || @generated[p]
        return [recorded[0], recorded[1]] if recorded.is_a?(Array)
        pa = (args || $args).pixel_array(p)
        return [pa.width, pa.height]
      end
      begin
        rect = DR.get_sprite_rect p
        [rect.w, rect.h]
      rescue
        [0, 0]
      end
    end

    # --- animation groups -------------------------------------------------

    # Collect a numbered directory of frames into an ordered Array of paths.
    #
    # `sprites/hero/run/0.png .. 3.png` -> frames('hero/run')
    #
    # Falls back to a single frame holding the base sprite. The directory is
    # resolved like every other asset, so this reads the booted cart's frames.
    def frames(group)
      dir = Assets.resolve "#{ROOT}/#{group}"
      return [] unless DR.stat_file(dir)
      entries = DR.list_files(dir)
      pngs = []
      entries.each do |e|
        full = "#{dir}/#{e}"
        info = DR.stat_file full
        next unless info
        next unless info[:file_type] == :regular
        next unless e.end_with?('.png')
        pngs << [numeric_prefix(e), full]
      end
      return [] if pngs.size == 0
      pngs.sort_by { |n, _| n }.map { |_, p| p }
    end

    def animation?(group)
      frames(group).size > 1
    end

    # The frame number a filename sorts by: '3.png' and 'run-3.png' are both
    # frame 3. Anything without a trailing number sorts last.
    def numeric_prefix(filename)
      stem = filename.split('.').first.to_s
      num = stem.split('-').last.to_s
      Console::Str.digits?(num) ? num.to_i : 9999
    end

    # --- procedural generation -------------------------------------------

    # Create (or fetch) a procedural texture. `auto` is the forgiving version:
    # it never overwrites a real file on disk.
    #
    # A name that is a TILE in a sheet is the interesting case:
    #
    #   - the sheet exists: the sheet is returned and the crop is kept, so
    #     drawing the name draws that tile out of the real art;
    #   - the sheet is missing: a placeholder the size of the tile is
    #     generated, and the crop is dropped, because the placeholder IS the
    #     tile and cropping it again would cut it to nothing.
    def auto(args, name, w = nil, h = nil, color = :accent, pattern = :solid)
      key = name.to_s
      return key.to_sym if @generated[key]

      c = @crops[key]
      if c
        sheet = @registry[key]
        return sheet if sheet && DR.stat_file(sheet)
        @crops.delete key
        tw = w || c[:tile_w] || 16
        th = h || c[:tile_h] || tw
        return generate(args, key, tw, th, color, pattern)
      end

      return @registry[key] if @registry[key]
      generate(args, key, w || 16, h || 16, color, pattern)
    end

    # Record a texture another module generated (a pixel-grid sprite, for
    # instance) under a name, so it resolves, measures and draws like any
    # other generated texture.
    def register_generated(name, w, h)
      key = name.to_s
      @generated[key] = [w, h]
      @registry[key] = key.to_sym
      key.to_sym
    end

    # Point a NAME at a texture another module generated, without claiming
    # the name is itself a texture. This is how a multi-frame pixel sprite
    # answers to its own name (frame 0) and to a name per frame.
    def register_alias(name, texture)
      @registry[name.to_s] = texture
      texture
    end

    # Force-generate a texture, even if a file exists.
    def generate(args, name, w, h, color = :accent, pattern = :solid)
      key = name.to_s
      pa = args.pixel_array(key.to_sym)
      pa.width = w
      pa.height = h
      rgb = Palette.to_a(color)
      case pattern
      when :solid
        pa.pixels.fill(rgba(rgb), 0, w * h)
      when :checker
        checker args, key, w, h, rgb
      when :stripes
        stripes args, key, w, h, rgb
      when :frame
        frame_pixels args, key, w, h, rgb
      when :circle
        circle args, key, w, h, rgb
      when :ring
        ring args, key, w, h, rgb
      else
        pa.pixels.fill(rgba(rgb), 0, w * h)
      end
      # Store the natural size with the generated flag: the pixel-array
      # handle is not readable across the boot/tick boundary in every
      # engine version, and natural_size must stay accurate for sprites that
      # were synthesised in setup (e.g. a triangle cut from a generated texture).
      @generated[key] = [w, h]
      @registry[key] = key.to_sym
      key.to_sym
    end

    # 8-bit helpers -------------------------------------------------------

    def rgba(rgb, a = 255)
      (a << 24) | ((rgb[2] & 255) << 16) | ((rgb[1] & 255) << 8) | (rgb[0] & 255)
    end

    # Pixel arrays index from the top-left, while the console talks in
    # bottom-left screen coordinates. These helpers take bottom-left coords.
    def put(args, key, x, y, value)
      pa = args.pixel_array(key.to_sym)
      return if x < 0 || y < 0 || x >= pa.width || y >= pa.height
      row = pa.height - y - 1
      pa.pixels[(row * pa.width) + x] = value
    end

    # NOTE: Numeric#zmod? is a boolean divisibility predicate
    # ("is this evenly divisible?"), NOT a modulo. Use % for modulo maths.
    def checker(args, key, w, h, rgb)
      pa = args.pixel_array(key.to_sym)
      dim = rgba([(rgb[0] / 2).to_i, (rgb[1] / 2).to_i, (rgb[2] / 2).to_i])
      h.times do |y|
        w.times do |x|
          put args, key, x, y, (((x + y) % 2) == 0 ? rgba(rgb) : dim)
        end
      end
      pa
    end

    def stripes(args, key, w, h, rgb)
      dim = rgba([(rgb[0] / 2).to_i, (rgb[1] / 2).to_i, (rgb[2] / 2).to_i])
      h.times do |y|
        w.times do |x|
          put args, key, x, y, ((y % 4) < 2 ? rgba(rgb) : dim)
        end
      end
    end

    def frame_pixels(args, key, w, h, rgb)
      inner = rgba([(rgb[0] / 3).to_i, (rgb[1] / 3).to_i, (rgb[2] / 3).to_i])
      h.times do |y|
        w.times do |x|
          edge = x < 1 || y < 1 || x >= w - 1 || y >= h - 1
          put args, key, x, y, (edge ? rgba(rgb) : inner)
        end
      end
    end

    def circle(args, key, w, h, rgb)
      cx = (w - 1) / 2.0
      cy = (h - 1) / 2.0
      rad = [cx, cy].min
      h.times do |y|
        w.times do |x|
          dx = x - cx
          dy = y - cy
          inside = ((dx * dx) + (dy * dy)) <= (rad * rad)
          put args, key, x, y, (inside ? rgba(rgb) : 0x00000000)
        end
      end
    end

    def ring(args, key, w, h, rgb)
      cx = (w - 1) / 2.0
      cy = (h - 1) / 2.0
      rad = [cx, cy].min
      inner = rad - 2
      h.times do |y|
        w.times do |x|
          dx = x - cx
          dy = y - cy
          d = (dx * dx) + (dy * dy)
          edge = d <= (rad * rad) && d >= (inner * inner)
          put args, key, x, y, (edge ? rgba(rgb) : 0x00000000)
        end
      end
    end
  end
end