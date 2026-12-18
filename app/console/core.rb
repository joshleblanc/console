# Console -- the cartridge runtime.
#
# This is the object a cart talks to. `Console.boot` is called once by
# app/main.rb, `Console.tick` runs 60x a second, and in between it owns:
#
#   draw      Console::Draw      rendering helpers
#   input     Console::Input     one action vocabulary
#   ui        Console::UI        widgets
#   entities  Console::EntityStore
#   anim      Console::Anim      animation state machines
#   audio     Console::Audio     sfx + music
#   camera    Console::Camera    world/screen transform
#   tweens    Console::TweenHost tweens, `after`, `every`
#   particles Console::Particles `burst`, `draw_particles`
#   scenes    Console::SceneController
#
# Frame order is fixed and worth knowing:
#
#   0. network poll            so a response that lands this frame is usable
#                              in this frame's scene update (Console::Net.tick)
#   1. input snapshot          so a whole frame sees one consistent input state
#   2. timers / tickers / tweens, particles
#   3. animations advance, attached bodies move, a following camera tracks
#      its target
#      (2 and 3 are frozen while a pausing push_scene overlay is up)
#   4. scene update + scene draw   (or, with no scenes, cart update)
#   5. cart render (always last, so it is the place for a HUD)
#   6. HUD / warnings
#
module Console
  # The version string lives in exactly one place: app/console/version.rb,
  # which is required before this file. Two copies of it is how a release ends
  # up reporting one version and shipping another.
  VERSION = Version::STRING

  class << self
    attr_reader :args, :draw, :input, :ui, :entities, :anim, :audio
    attr_reader :camera, :tweens, :particles, :scenes, :cart, :cart_name
    attr_accessor :show_hud, :ui_store, :screen, :warnings, :test_mode
    attr_accessor :backdrop
    attr_accessor :quit_after
    attr_reader :booted_at
  end

  @show_hud = false
  @backdrop = true
  @ui_store = {}
  @screen = { w: 1280, h: 720 }
  @warnings = []
  @test_mode = false
  # Pending screenshots: { path:, at: }. A queue rather than one slot because
  # ./bin/look captures every scene of a cart in a single run.
  @shots = []

  # --- lifecycle --------------------------------------------------------

  # Called by app/main.rb exactly once, after every library file is required.
  #
  # `cart` is the module implementing the cart contract (see Console::API).
  def self.boot(args, cart, cart_name = nil)
    @args = args
    @booted_at = Kernel.tick_count
    @cart_name = cart_name || 'cart'

    # Give the cart the console's API as bare method calls. Extending the
    # instance (rather than including into its class) keeps the API scoped to
    # the cart that asked for it.
    @cart = cart
    @cart.extend Console::API unless @cart.respond_to?(:spawn)
    @booted = false

    # Style is global on purpose -- draw helpers read it without threading a
    # theme through every call -- so it is put back to its defaults at boot.
    # A cart that set tokens (or picked a theme) must not colour the next cart,
    # and --selftest runs after whichever cart happened to boot. Only carts get
    # the reset: a test that inspects a theme calls Console.boot itself.
    Style.reset!

    # Pixel mode is per-cart state. The palette swaps, the logical resolution
    # and every generated pixel texture go back to the shipped defaults, so
    # one cart cannot leave a low-resolution mode (or its sprites) behind for
    # the next one -- and --selftest never runs inside a previous cart's
    # pixel mode.
    Pixel.reset!
    Pixel.disable
    PixelSprite.reset!
    PixelFont.reset!

    @screen = { w: args.grid.w, h: args.grid.h }
    @ui_store = {}
    @warnings = []
    @backdrop = true

    @entities = EntityStore.new
    @tweens = TweenHost.new
    @particles = Particles.new
    @scenes = SceneController.new args
    @anim = Anim.new args
    @audio = Audio.new args
    @camera = Camera.new args
    @draw = Draw.new args
    @draw.camera = @camera
    @ui = UI.new self
    @input = Input.new args

    args.outputs.background_color = Palette.to_a(:dark)

    Sprites.index!

    register_cart_assets

    # Take one input snapshot now, so a cart's `setup` can read the pointer
    # and action state without waiting for the first frame.
    @input.refresh

    @booted = true

    cart.setup if cart.respond_to?(:setup)
    scenes.goto scenes.defs.keys.first if cart_uses_scenes?

    debug "console #{VERSION} booted with cart #{@cart_name}"
    self
  end

  def self.booted?
    @booted ? true : false
  end

  # Let a cart declare its assets in one place.
  #
  #   def self.assets
  #     { sprites: { hero: 'sprites/hero.png' },
  #       sounds:  { jump: 'sounds/jump.wav' },
  #       music:   { title: 'sounds/title.ogg' } }
  #   end
  #
  # A sprite can also be one tile inside a sheet:
  #
  #   { sprites: { hero: { sheet: 'sprites/hero.png', index: 3,
  #                         tile_w: 16, tile_h: 16, cols: 8 } } }
  #
  # Every path is relative to the cart's own directory, so the example above is
  # 'carts/space/sprites/hero.png' for a cart at carts/space -- see
  # Console::Assets. Nothing here needs the cart's name to be hardcoded.
  #
  # A single `assets` method rather than three, because names like `sfx` and
  # `music` are already taken by the playback API and a cart that declared
  # `def self.sfx` would silently shadow `sfx(:jump)`.
  def self.register_cart_assets
    # Declarations are normally class-level (`def self.assets`), while the hooks
    # are instance-level, so look in both places.
    owner = @cart.respond_to?(:assets) ? @cart : @cart.class
    if owner.respond_to?(:assets)
      assets = owner.assets || {}
      assets[:sprites]&.each { |name, decl| Sprites.register_declared name, decl }
      assets[:sounds]&.each { |name, path| audio.register name, path }
      assets[:music]&.each { |name, path| audio.register "music_#{name}", path }
    end
    if owner.respond_to?(:sprite_library)
      owner.sprite_library.each { |name, path| Sprites.register name, path }
    end
    if owner.respond_to?(:sound_library)
      owner.sound_library.each { |name, path| audio.register name, path }
    end
  end

  def self.tick(args)
    return unless @booted
    @args = args
    # A window that changed size (or a phone that rotated) gets a fresh
    # integer scale and letterbox before anything is drawn.
    Pixel.refit
    @screen = { w: logical_grid.w, h: logical_grid.h }

    tick_count = Kernel.tick_count

    # 0. network poll
    #
    # The backend client is polled first, so a response that lands this
    # frame is visible to this frame's scene update. This is a deliberate
    # change to the documented frame order: the poll is new, and it sits
    # before the input snapshot rather than after it.
    Console::Net.tick

    # 1. input snapshot
    input.refresh

    # Music crossfades and ducking advance on the console's own clock, even
    # while a pause overlay has frozen the scene underneath.
    audio.update

    # debug overlay toggle
    if input.pressed?(:debug_toggle)
      @show_hud = !@show_hud
    end

    # 2/3. scheduled work + animations.
    #
    # Frozen while a pausing push_scene overlay is up. `after`, `every` and
    # tweens are global to the console rather than scoped to the scene that
    # registered them, so without this gate a pause froze the scene's `update`
    # but let timers keep firing -- enemies stopped moving and kept despawning.
    # A `pause: false` overlay leaves them running.
    unless cart_uses_scenes? && scenes.paused?
      tweens.update
      particles.update
      anim.update
      # Attached bodies move before the cart's update, so update reads this
      # frame's grounded?/landed? and its vx/jump take effect next frame.
      entities.step_bodies
      # A followed entity is tracked without the cart calling camera.update.
      camera.update if camera.following?
    end

    # 4. gameplay + scene draw
    paint_backdrop
    if cart_uses_scenes?
      scenes.run true
    else
      cart.update if cart.respond_to?(:update)
      cart.render if cart.respond_to?(:render)
    end

    # 5. cart overlay (HUD) always runs last
    if cart_uses_scenes? && cart.respond_to?(:render)
      cart.render
    end

    # 6. diagnostics
    ui.hud if @show_hud
    draw_warnings

    # 7. the look capture, which is a scheduled screenshot per scene, then
    # whatever it queued this frame.
    Look.tick if Look.active?
    handle_shot(tick_count)
    handle_quit(tick_count)
  end

  # The frame's base colour, plus the console's own backdrop: a gradient,
  # two soft glows and a scatter of specks, drawn before anything the cart
  # draws. A cart with no backdrop code of its own therefore never gets a
  # flat single-colour screen.
  def self.paint_backdrop
    args.outputs.background_color = Palette.to_a(:dark)
    return nil unless @backdrop
    # The console backdrop is a gradient, soft glows and twinkling specks. In
    # pixel mode the frame's base colour is the palette's ink and nothing
    # else is painted: a pixel cart draws its own flat background.
    return nil if Pixel.on?
    @draw.backdrop
    nil
  end

  # The cart-facing background. Calling it means the cart is painting its
  # own backdrop, so the console stops drawing one behind it; `backdrop true`
  # turns the console's back on.
  def self.draw_background(color = :dark)
    @backdrop = false
    args.outputs.background_color = Palette.to_a(color)
  end

  # --- helpers used by the API mixin ------------------------------------

  # The shared backend client. It is created on first use, so a cart that
  # never talks to the backend never opens a file or starts a request.
  def self.net
    Console::Net.instance
  end

  # Top-of-screen layout helpers, also reachable as bare calls in a cart.
  def self.strip(top_y, h, width = nil)
    Geom.strip top_y, h, width
  end

  def self.top(y)
    Geom.top y
  end

  # The screen a cart measures against: the logical pixel screen in pixel
  # mode, the device grid otherwise.
  def self.logical_grid
    Pixel.on? ? Pixel.grid : args.grid
  end

  def self.screen_rect
    Geom.screen_rect logical_grid
  end

  def self.cart_uses_scenes?
    scenes.names.size > 0
  end

  # Jump to a scene from outside a cart (the --scene switch).
  def self.goto_scene(name)
    if scenes.defined?(name)
      scenes.goto name
      debug "jumped to scene #{name}"
      true
    else
      warn "no scene named #{name} (have: #{scenes.names.join(', ')})"
      false
    end
  end

  def self.kind_counts
    out = {}
    entities.entities.each do |e|
      k = e[:kind] || :entity
      out[k] = (out[k] || 0) + 1
    end
    out
  end

  # Log a message. Nothing on screen -- use this for normal chatter.
  def self.debug(message)
    puts "[console] #{message}"
    message
  end

  # Log a message AND surface it on screen for a few seconds.
  #
  # On-screen is reserved for things a cart author needs to notice without
  # watching a terminal, like a sprite name that does not resolve.
  # How long an on-screen warning stays up. Long enough to notice while
  # playing, short enough that a fixed warning does not cover the game forever.
  WARNING_TICKS = 420

  # Repeats of a warning that is already on screen only extend its lifetime.
  # Callers such as `sprite` run every frame, and without this a single bad
  # name flooded the log and filled every on-screen slot with the same line.
  def self.warn(message)
    until_tick = Kernel.tick_count + WARNING_TICKS
    existing = @warnings.find { |w| w[:text] == message }
    if existing
      existing[:until_tick] = until_tick
      return message
    end
    debug message
    @warnings << { text: message, until_tick: until_tick }
    @warnings = @warnings.last(6)
    message
  end

  # Typed-text collection, reached from carts as start_text_input /
  # stop_text_input.
  def self.start_text_input
    input.enable_text
  end

  def self.stop_text_input
    input.disable_text
  end

  def self.warn_sprite(name)
    warn "sprite not found: #{name} (using a placeholder)"
  end

  def self.draw_warnings
    return if @warnings.size == 0
    now = Kernel.tick_count
    @warnings = @warnings.select { |w| w[:until_tick] > now }
    return if @warnings.size == 0
    # Pixel mode lays the warnings out on the logical grid, one font line
    # apart; outside it the spacing is the desktop one.
    step = Pixel.on? ? 10 : 18
    edge = Pixel.on? ? 2 : 10
    @warnings.each_with_index do |w, i|
      draw.text w[:text],
                x: edge,
                y: @screen[:h] - edge - (i * step),
                anchor_y: 1.0,
                size_enum: -3,
                color: :warn
    end
  end

  # --- assets ------------------------------------------------------------

  # The booted cart's own directory ('carts/space'), or nil when no cart is
  # booted.
  def self.assets_root
    Assets.root
  end

  # Turn a cart-relative path into a real one:
  #
  #   asset 'sprites/hero.png'   # => 'carts/space/sprites/hero.png'
  #   asset 'data/level.json'    # => 'carts/space/data/level.json'
  #
  # The console resolves sprites, sounds, music, animation frames and maps on
  # its own; use this for anything else it does not know about, such as
  # DR.read_file on a JSON or CSV in your own data/ directory.
  def self.asset(path)
    Assets.resolve path
  end

  # Assets this cart is borrowing from the console root rather than owning.
  #
  # A published cart stages its own directory alone, so an empty list is what a
  # cart wants: every entry is a file that will be missing from the build until
  # it moves into the cart.
  def self.shared_assets
    Assets.shared_assets
  end

  # Resolve a sprite name to a renderable path.
  def self.sprite(name)
    resolved = Sprites.path name
    warn_sprite name if resolved == :solid && !Sprites.exists?(name)
    resolved
  end

  # Resolve or synthesise a sprite, so a cart can run before art exists.
  #
  # w/h are optional: a name that is a tile in a sheet takes the size of its
  # tile, and everything else takes the default 16x16.
  def self.auto_sprite(name, w = nil, h = nil, color = :accent, pattern = :solid)
    Sprites.auto args, name, w, h, color, pattern
  end

  # --- headless helpers --------------------------------------------------

  # Queue a screenshot at `at_tick`, written into the game directory.
  #
  # Several may be pending at once -- `--shot` queues one, ./bin/look queues
  # one per scene -- and each fires on the first frame at or after its tick,
  # so a missed tick (a hitched frame) still writes the image.
  def self.screenshot(path, at_tick = nil)
    @shots << { path: path, at: at_tick || Kernel.tick_count }
    path
  end

  def self.pending_shots
    @shots.dup
  end

  def self.handle_shot(tick_count)
    return if @shots.size == 0
    # The capture region is explicit: DragonRuby expects x/y/w/h (and an
    # alpha) alongside the path, and silently does nothing without them.
    grid = args.grid
    fired = []
    @shots.each do |shot|
      next if tick_count < shot[:at]
      args.outputs.screenshots << { x: 0, y: 0, w: grid.w, h: grid.h,
                                    path: shot[:path], a: 255 }
      fired << shot
    end
    fired.each { |shot| @shots.delete shot }
    fired.size
  end

  def self.handle_quit(tick_count)
    return unless @quit_after
    if tick_count >= @quit_after
      DR.request_quit
    end
  end
end

# Console::API -- the entire surface a cart is expected to touch.
#
# This module is extended into the cart module, so every method below is
# callable without a receiver from anywhere in a cart. It also includes cleanly
# into scene classes, because every method delegates to the Console singleton.
#
# The methods are deliberately few. Anything that is not here is a DragonRuby
# primitive you can still reach through `args`.
module Console
  module API
    # --- scenes ----------------------------------------------------------

    # scene :title, TitleScene      register a scene
    # scene :title                  go to a scene
    def scene(name = nil, klass = nil, options = {})
      if klass.nil? && options.size == 0
        Console.scenes.goto name
      else
        Console.scenes.define name, klass, options
      end
    end

    def goto(name, options = {})
      Console.scenes.goto name, options
    end

    # Set a default transition for later scene changes:
    #   transition :slide, duration: 14
    def transition(type = nil, options = {})
      Console.scenes.transition type, options
    end

    # push_scene :pause                                  paused, opaque
    # push_scene :menu, transparent: true, dim: 160     paused, world visible
    # push_scene :hud, pause: false, transparent: true  world keeps running
    def push_scene(name, options = {})
      Console.scenes.push name, options
    end

    def pop_scene(options = {})
      Console.scenes.pop options
    end

    def unwind
      Console.scenes.unwind
    end

    def current_scene
      Console.scenes.current_name
    end

    def scene_depth
      Console.scenes.depth
    end

    # Per-scene persistent state.
    def scene_data(name = nil)
      Console.scenes.store(name || Console.scenes.current_name)
    end

    # --- subsystems -------------------------------------------------------

    def draw
      Console.draw
    end

    def input
      Console.input
    end

    # Scripted input outranks hardware: used by captures and scripted intros.
    def script_pointer(options = {})
      Console.input.script_pointer options
    end

    def script_action(action, options = {})
      Console.input.script_action action, options
    end

    def clear_script_input
      Console.input.clear_script_input
    end

    def ui
      Console.ui
    end

    def entities
      Console.entities
    end

    def anim
      Console.anim
    end

    def audio
      Console.audio
    end

    def camera
      Console.camera
    end

    def tweens
      Console.tweens
    end

    def args
      Console.args
    end

    def screen
      Console.screen
    end

    # --- geometry --------------------------------------------------------
    #
    # The handful of rect maths a cart actually reaches for. Anything more
    # specific is Console::Geom, but these are the ones you would otherwise
    # write by hand every time.

    def rect(x, y, w, h)
      Console::Geom.rect x, y, w, h
    end

    # The geometric centre of a rect.
    def center(r)
      Console::Geom.center r
    end

    # Do two rects overlap?
    def overlaps?(a, b, tolerance = 0.1)
      a.intersect_rect? b, tolerance
    end

    # Is a point inside a rect?
    def inside?(r, x, y)
      Console::Geom.contains? r, x, y
    end

    # value as a 0.0..1.0 fraction of max (0 when max is zero or less).
    def percent(value, max)
      Console::Geom.perc value, max
    end

    # Keep a rect inside bounds without resizing it.
    def clamp_inside(r, bounds)
      Console::Geom.clamp_inside r, bounds
    end

    # Split a rect into `count` columns with `gap` between them.
    def columns(r, count, gap = 0)
      Console::Geom.columns r, count, gap
    end

    # Shrink a rect by `amount` on all sides.
    def inset(r, amount)
      Console::Geom.inset r, amount
    end

    # The whole screen as a rect.
    def screen_rect
      Console::Geom.screen_rect Console.logical_grid
    end

    # Persistent key/value store the UI widgets use for their own state
    # (checkbox values, slider positions, menu selection).
    def ui_store
      Console.ui_store
    end

    # --- entities ---------------------------------------------------------

    def spawn(klass = nil, attributes = {})
      Console.entities.spawn klass, attributes
    end

    def despawn(entity)
      Console.entities.despawn entity
    end

    def despawn_if(&block)
      Console.entities.despawn_if(&block)
    end

    def each_entity(kind = nil, &block)
      Console.entities.each(kind, &block)
    end

    def entities_of(kind)
      Console.entities.all kind
    end

    def entity_count(kind = nil)
      Console.entities.count kind
    end

    def colliding(rect, kind = nil)
      Console.entities.colliding rect, kind
    end

    def move(entity, options = {})
      Console.entities.move entity, options
    end

    # Point an entity's vx/vy at a target at `speed` pixels per frame.
    def toward(entity, target, speed)
      Console.entities.toward entity, target, speed
    end

    # --- animation --------------------------------------------------------

    # animate(entity, :run)
    # animate(entity, :run, sheet: 'hero.png', frame_w: 16, frame_h: 20, frames: 6)
    def animate(entity, name, options = {})
      Console.anim.play entity, name, options
    end

    def animating?(entity, name = nil)
      name.nil? ? Console.anim.active?(entity[:id]) : Console.anim.playing?(entity[:id], name)
    end

    def anim_done?(entity)
      Console.anim.finished? entity[:id]
    end

    def stop_anim(entity)
      Console.anim.stop entity[:id]
    end

    def anim_state(entity)
      Console.anim.name_of entity[:id]
    end

    # Draw an entity, resolving its active animation, tint and flips.
    def draw_entity(entity, spec = {})
      Console::EntityDraw.draw_entity Console, entity, spec
    end

    # --- tweens and scheduling -------------------------------------------

    def tween(target, property, options = {})
      Console.tweens.tween target, property, options
    end

    def tween_all(target, properties, options = {})
      Console.tweens.tween_all target, properties, options
    end

    def stagger(targets, property, options = {})
      Console.tweens.stagger targets, property, options
    end

    def after(ticks, &block)
      Console.tweens.after ticks, &block
    end

    def every(ticks, options = {}, &block)
      Console.tweens.every ticks, options, &block
    end

    def next_tick(&block)
      Console.tweens.next_tick(&block)
    end

    # --- particles --------------------------------------------------------

    # burst x: 100, y: 200, shake: 6 / burst :smoke, x: 100, y: 200
    # See Console::Particles for options and presets.
    def burst(preset = nil, options = {})
      Console.particles.burst preset, options
    end

    # A shockwave ring or a sparkle flash. See Console::Particles.
    def ring(options = {})
      Console.particles.ring options
    end

    def sparkle(options = {})
      Console.particles.sparkle options
    end

    # Draw live particles, rings and sparkles. Call inside camera.apply for
    # world space, and before the HUD so effects sit under it.
    def draw_particles
      Console.particles.draw Console.draw
    end

    # --- audio -----------------------------------------------------------

    def sfx(name, options = {})
      Console.audio.sfx name, options
    end

    # synth :coin / synth wave: :sine, freq: 440 -- see Console::Synth.
    def synth(preset = nil, options = {})
      Console.audio.synth preset, options
    end

    def music(name, options = {})
      Console.audio.music name, options
    end

    def stop_music
      Console.audio.stop_music
    end

    def music_gain(value = nil)
      Console.audio.music_gain value
    end

    # duck 0.35, duration: 1.2 / duck factor: 0.35, duration: 1.2
    def duck(factor = 0.35, options = {})
      Console.audio.duck factor, options
    end

    def unduck
      Console.audio.unduck
    end

    def mute
      Console.audio.mute
    end

    def unmute
      Console.audio.unmute
    end

    def toggle_mute
      Console.audio.toggle_mute
    end

    # --- assets -----------------------------------------------------------

    # This cart's own directory, e.g. 'carts/space'. nil outside a cart.
    def assets_root
      Console.assets_root
    end

    # Resolve a cart-relative path to a real one:
    #
    #   asset 'data/level.json'    # => 'carts/space/data/level.json'
    def asset(path)
      Console.asset path
    end

    # Assets this cart is borrowing from the console root. Empty is the goal:
    # a published cart ships its own directory alone.
    def shared_assets
      Console.shared_assets
    end

    # --- sprites ---------------------------------------------------------

    # Resolve a sprite name to a path. Warns (visibly) if it is missing.
    def sprite(name)
      Console.sprite name
    end

    # Resolve a sprite name, generating a placeholder texture if needed.
    def auto_sprite(name, w = nil, h = nil, color = :accent, pattern = :solid)
      Console.auto_sprite name, w, h, color, pattern
    end

    # Draw a sprite in one call.
    #
    # The name is handed to the draw layer rather than resolved here, so a
    # name that is a tile in a sheet draws that tile.
    def draw_sprite(name, options = {})
      resolved = Console.sprite name
      path = name.is_a?(Symbol) ? name : resolved
      Console.draw.sprite options.merge(path: path)
    end

    # The screen background colour. Call once per frame if it changes.
    # Calling this hands the backdrop to the cart: the console stops drawing
    # its own gradient and glows behind it.
    def background(color = :dark)
      Console.draw_background color
    end

    # Turn the console's default backdrop off or on.
    def backdrop(enabled = true)
      Console.backdrop = enabled
    end

    # --- layout ----------------------------------------------------------

    # DragonRuby measures y from the bottom. For UI, thinking from the top is
    # far more natural, so these wrap the same numbers:
    #
    #   draw.within ui.strip(0, 40) do ... end     # a 40px bar across the top
    #
    # `top(y)` converts "y pixels down from the top" into the bottom-left
    # origin, for when you want to place one item by hand. (DragonRuby also
    # ships `Numeric#from_top`, e.g. `y: 30.from_top`, which does the same
    # thing inline.)
    def strip(top_y, h, width = nil)
      Console::Geom.strip top_y, h, width
    end

    def row_at(top_y, index, width, line_h, gap = 0)
      Console::Geom.row_from_top top_y, index, width, line_h, gap
    end

    def top(y)
      Console::Geom.top y
    end

    # --- style ------------------------------------------------------------

    # The console's visual tokens, so a cart restyles itself without reaching
    # through the namespace:
    #
    #   style.set :accent, :accent2
    #   style.configure radius: 10
    #   style.theme :paper
    #   style.with(surface: :panel_hi) { draw.panel r }
    #
    # `Style` is the same object at top level; see app/console/style.rb.
    def style
      Console::Style
    end

    # Pick a named look: style.theme :paper
    def theme(name)
      Console::Style.theme name
    end

    # --- pixel mode -------------------------------------------------------

    # Turn pixel mode on for the whole cart, at a logical resolution. Call it
    # once in setup, before anything is drawn:
    #
    #   pixel_mode 320, 180      # 320x180 logical pixels, 4x on 1280x720
    #
    # Every coordinate a cart writes from then on is a logical pixel, snapped
    # to the grid and drawn at the largest integer scale that fits. Text uses
    # the console's pixel face and every colour resolves through the
    # sixteen-colour palette.
    def pixel_mode(width = 320, height = 180)
      Console::Pixel.enable width, height
    end

    def pixel_mode?
      Console::Pixel.on?
    end

    # Retune the palette, or retarget a console colour token onto it:
    #
    #   pixel_palette swap: { accent: :gold }
    #   pixel_palette colors: { gold: [255, 208, 64] }
    def pixel_palette(options = {})
      Console::Pixel.palette options
    end

    # Define a sprite as a character grid plus a palette. No image file:
    #
    #   pixel_sprite :hero, ['..xx..', '.xoo x.'], palette: { 'x' => :ink, 'o' => :sky }
    #   pixel_sprite :hero_run, frames: [grid_a, grid_b], palette: { ... }
    #   pixel_sprite :hero_hurt, from: :hero, swap: { 'o' => :wine }
    #
    # The first row is the TOP row; '.' and ' ' are transparent.
    def pixel_sprite(name, grid = nil, options = {})
      Console::PixelSprite.define Console.args, name, grid, options
    end

    # Is this the name of a pixel-grid sprite?
    def pixel_sprite?(name)
      Console::PixelSprite.defined? name
    end

    # --- music written as data --------------------------------------------

    # Register a chiptune written as data. Nothing is rendered until it is
    # first played (or render_tune asks for it):
    #
    #   tune :overworld, bpm: 132,
    #        lead: 'e5:2 g5:2 e5:2 c5:2',
    #        bass: 'c3:4 .:4 g2:4 .:4',
    #        drums: 'k:4 h:2 s:4 h:2',
    #        loop: 16
    def tune(name, spec = {})
      Console.audio.tune name, spec
    end

    # Render a tune ahead of its first play, so the first note is not late.
    def render_tune(name)
      Console.audio.render_tune name
    end

    # --- levels -----------------------------------------------------------

    # Load an LDTK level. Returns nil (with an on-screen warning) if the file
    # is missing, so a bad level path is visible rather than a boot crash.
    #
    #   map = load_map 'maps/Level_0.ldtk'
    #   spawn_level map
    #   attach_body @ship, gravity: 0.4
    def load_map(path, options = {})
      Console::Map.load path, options
    end

    # Spawn every entity from a loaded level into the entity store, and make
    # the level's solids the world solids attached bodies collide with.
    def spawn_level(map, extra = {})
      Console.entities.world_solids = map.solids
      map.spawn_all extra
    end

    # --- bodies -----------------------------------------------------------

    # A free-standing kinematic platformer body, stepped by hand with
    # `update(solids)`. Takes one options hash -- see the note on
    # Console::Body about why a positional list would not survive mruby.
    #
    # For a body the console steps for you, spawn with `body:` or use
    # `attach_body`.
    def body(options = {})
      Console::Body.new options
    end

    # Attach a console-stepped body to an existing entity. Returns the Body.
    #
    #   attach_body @ship, gravity: 0.4
    def attach_body(entity, options = {})
      Console.entities.attach_body entity, options
    end

    # Static rects every attached body collides with (plus `solid: true`
    # entities). Pass a list to replace them; `spawn_level` sets them for you.
    #
    #   world_solids [floor, left_wall, right_wall]
    def world_solids(list = nil)
      Console.entities.world_solids = list unless list.nil?
      Console.entities.world_solids
    end

    # --- misc ------------------------------------------------------------

    def on_enter(name, &block)
      Console.scenes.on_enter name, &block
    end

    def on_leave(name, &block)
      Console.scenes.on_leave name, &block
    end

    def debug(message)
      Console.debug message
    end

    def warn(message)
      Console.warn message
    end

    # Typed characters arrive via `input.typed` after enabling collection.
    def start_text_input
      Console.start_text_input
    end

    def stop_text_input
      Console.stop_text_input
    end

    def typed
      Console.input.typed
    end

    def tick_count
      Kernel.tick_count
    end

    def frames_elapsed
      Kernel.tick_count - Console.booted_at
    end

    def seconds
      Kernel.tick_count / 60.0
    end

    # A 0.0..1.0 ramp that repeats forever -- handy for idle motion.
    def oscillate(speed = 1.0, phase = 0.0)
      ((Kernel.tick_count * speed) + phase) % 60 / 60.0
    end

    def sine(speed = 1.0, phase = 0.0, amplitude = 1.0, center = 0.0)
      center + (Math.sin(((Kernel.tick_count * speed) + phase) * (Math::PI / 30.0)) * amplitude)
    end

    # Random helpers with sane defaults for prototyping.
    #
    # DragonRuby's `rand` takes at most one argument, so the console provides
    # range helpers rather than making every cart remember the incantation.
    def rand_int(min, max)
      return min if max <= min
      min + (rand * ((max - min) + 1)).to_i
    end

    # A random Float in min..max.
    def rand_between(min, max)
      return min.to_f if max <= min
      min + (rand * (max - min))
    end

    def pick(list)
      return nil if list.nil? || list.size == 0
      list[(rand * list.size).to_i]
    end

    def chance(probability = 0.5)
      rand < probability
    end

    # --- backend client ---------------------------------------------------
    #
    # The Forge backend client. Every method answers a Console::Http::Op:
    # nothing blocks, and a failed request is a failed Op rather than an
    # exception. See README.md ("Talking to a backend") for the full story.

    # The shared client, for a cart that wants to drive it directly.
    def net
      Console.net
    end

    # Configure the client:
    #
    #   net_config base_url: 'https://forge.jleb.dev', game_key: 'ember_gacha'
    #
    # base_url is the origin of the API, without /api. On a web build it has
    # to be the origin the game was served from: the engine blocks
    # cross-origin requests outright.
    def net_config(options = {})
      Console.net.configure options
    end

    # The current session, without touching the network.
    def net_session
      Console.net.session
    end

    # Register or resume a guest player.
    def net_sign_in_guest(options = {})
      Console.net.sign_in_guest options
    end

    # Sign in with a Forge account.
    def net_sign_in_account(options = {})
      Console.net.sign_in_account options
    end

    # Mint a play token from the website session cookie (web builds).
    def net_sign_in_web(options = {})
      Console.net.sign_in_web options
    end

    # Claim the guest player on this device into the account player.
    def net_link_account(options = {})
      Console.net.link_account options
    end

    # Revoke the current token and forget it locally.
    def net_sign_out
      Console.net.sign_out
    end

    # Re-mint a token with whatever credential is stored.
    def net_refresh_session(options = {})
      Console.net.refresh_session options
    end

    # The player, with currencies, progressions and counts.
    def net_me(options = {})
      Console.net.me options
    end

    # One of the catalogue lists.
    def net_catalog(options = {})
      Console.net.catalog options
    end

    # One drop table, with its entries and their weights.
    def net_drop_table(options = {})
      Console.net.drop_table options
    end

    # What the player owns.
    def net_inventory(options = {})
      Console.net.inventory options
    end

    # Every currency balance.
    def net_currencies(options = {})
      Console.net.currencies options
    end

    # One currency balance.
    def net_currency(options = {})
      Console.net.currency options
    end

    # The player's quests.
    def net_quests(options = {})
      Console.net.quests options
    end

    # The player's achievements.
    def net_achievements(options = {})
      Console.net.achievements options
    end

    # A leaderboard.
    def net_leaderboard(options = {})
      Console.net.leaderboard options
    end

    # The player's own entry on a leaderboard.
    def net_leaderboard_me(options = {})
      Console.net.leaderboard_me options
    end

    # The player's matches.
    def net_matches(options = {})
      Console.net.matches options
    end

    # One match.
    def net_match(options = {})
      Console.net.match options
    end

    # A pull. The server draws.
    def net_pull(options = {})
      Console.net.pull options
    end

    # Grant items.
    def net_grant(options = {})
      Console.net.grant options
    end

    # Remove items.
    def net_consume(options = {})
      Console.net.consume options
    end

    # Spend currency (a negative quantity).
    def net_spend_currency(options = {})
      Console.net.spend_currency options
    end

    # Earn currency (a positive quantity).
    def net_earn_currency(options = {})
      Console.net.earn_currency options
    end

    # Report progress on a client-reported quest.
    def net_quest_progress(options = {})
      Console.net.quest_progress options
    end

    # Unlock a client-verifiable achievement.
    def net_unlock_achievement(options = {})
      Console.net.unlock_achievement options
    end

    # Start a scoreable run.
    def net_run_start(options = {})
      Console.net.run_start options
    end

    # Finish a run and submit its score.
    def net_run_finish(options = {})
      Console.net.run_finish options
    end

    # Submit a score without a run.
    def net_submit_score(options = {})
      Console.net.submit_score options
    end

    # Create a match.
    def net_match_create(options = {})
      Console.net.match_create options
    end

    # Take an open match.
    def net_match_join(options = {})
      Console.net.match_join options
    end

    # Submit a move.
    def net_match_move(options = {})
      Console.net.match_move options
    end

    # Give up a match.
    def net_match_forfeit(options = {})
      Console.net.match_forfeit options
    end

    # Save the arena team: the three characters the player picked.
    def net_save_team(options = {})
      Console.net.save_team options
    end

    # A request the contract does not name yet.
    def net_request(options = {})
      Console.net.request options
    end

    # Poll the client by hand, for a cart that turned auto_poll off.
    def net_poll
      Console.net.tick
    end
  end
end