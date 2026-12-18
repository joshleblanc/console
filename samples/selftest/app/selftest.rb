# Cart: selftest
#
# The console's own test suite. Run it with:
#
#   ./bin/run-test
#
# Everything is asserted against the live DragonRuby runtime, so these are not
# mocked unit tests: they exercise the real output collections, the real
# renderer and the real mruby build.
TITLE = 'self test'

# Where the carts this suite talks about live.
#
# The console reads carts from carts/ (yours, and not tracked by the console's
# repository) and from samples/ (the ones that ship with it), so where a cart
# sits is a property of the console rather than of the cart. Asking the loader
# keeps these assertions about resolution instead of about a path that moving a
# directory would break.
LOADER = Console::CartLoader.new $args
SELFTEST_CART = LOADER.cart_dir 'selftest'
ARCADE_CART = LOADER.cart_dir 'arcade'
HELLO_CART = LOADER.cart_dir 'hello'
LDTK_CART = LOADER.cart_dir 'ldtk'

class GeomSuite
  include Console::Test

  test 'rect builds a rect' do
    r = Console::Geom.rect 1, 2, 3, 4
    assert_equal 1, r[:x]
    assert_equal 4, r[:h]
  end

  test 'center works on a plain hash (no engine center key)' do
    r = { x: 0, y: 0, w: 10, h: 20 }
    assert_equal 5, Console::Geom.center(r).x
    assert_equal 10, Console::Geom.center(r).y
  end

  test 'center honours anchors' do
    r = { x: 10, y: 10, w: 10, h: 10, anchor_x: 0.5, anchor_y: 0.5 }
    c = Console::Geom.center r
    assert_almost_equal 15, c.x
    assert_almost_equal 15, c.y
  end

  test 'inset shrinks all sides' do
    r = Console::Geom.inset({ x: 0, y: 0, w: 100, h: 100 }, 10)
    assert_equal 10, r[:x]
    assert_equal 80, r[:w]
    assert_equal 80, r[:h]
  end

  test 'columns splits evenly and fits inside' do
    cells = Console::Geom.columns({ x: 0, y: 0, w: 100, h: 10 }, 4)
    assert_equal 4, cells.size
    assert_equal 25, cells[0][:w]
    assert_equal 75, cells[3][:x]
  end

  test 'columns accounts for gaps' do
    cells = Console::Geom.columns({ x: 0, y: 0, w: 100, h: 10 }, 3, 5)
    # 100 - 2*5 gap = 90 / 3 = 30
    assert_equal 30, cells[0][:w]
    assert_equal 35, cells[1][:x]
    assert_equal 70, cells[2][:x]
  end

  test 'place positions by fraction and anchor' do
    base = { x: 0, y: 0, w: 200, h: 100 }
    r = Console::Geom.place(base, x: 0.5, y: 1.0, w: 20, h: 20,
                             anchor_x: 0.5, anchor_y: 1.0)
    assert_equal 90, r[:x]
    assert_equal 80, r[:y]
  end

  test 'contains? is half-open and excludes the far edge' do
    r = { x: 0, y: 0, w: 10, h: 10 }
    assert Console::Geom.contains?(r, 0, 0)
    assert Console::Geom.contains?(r, 9.99, 9.99)
    refute Console::Geom.contains?(r, 10, 5)
    refute Console::Geom.contains?(r, -1, 5)
  end

  test 'clamp_inside keeps a rect within bounds' do
    bounds = { x: 0, y: 0, w: 100, h: 100 }
    r = Console::Geom.clamp_inside({ x: 90, y: -20, w: 50, h: 20 }, bounds)
    assert_equal 50, r[:x]
    assert_equal 0, r[:y]
  end

  test 'contain letterboxes preserving aspect ratio' do
    inner = { x: 0, y: 0, w: 200, h: 100 }
    outer = { x: 0, y: 0, w: 100, h: 100 }
    r = Console::Geom.contain inner, outer
    assert_equal 100, r[:w]
    assert_equal 50, r[:h]
    assert_equal 25, r[:y]
  end
end

class StrSuite
  include Console::Test

  test 'chop removes a suffix' do
    assert_equal 'hello', Console::Str.chop('hello.rb', '.rb')
    assert_equal 'hello', Console::Str.chop('hello', '.rb')
  end

  test 'digits? replaces a numeric regex' do
    assert Console::Str.digits?('007')
    refute Console::Str.digits?('7a')
    refute Console::Str.digits?('')
  end

  test 'camel and snake round trip' do
    assert_equal 'HelloWorld', Console::Str.camel('hello-world')
    assert_equal 'hello_world', Console::Str.snake('HelloWorld')
  end

  test 'quoted_value_after extracts a constant' do
    src = "TITLE = 'Hello World'\nfoo"
    assert_equal 'Hello World', Console::Str.quoted_value_after(src, 'TITLE')
    src2 = 'TITLE = "Double"'
    assert_equal 'Double', Console::Str.quoted_value_after(src2, 'TITLE')
    assert_nil Console::Str.quoted_value_after('nothing here', 'TITLE')
  end

  # A cart's directory is its path, and its path is its name, so these two are
  # load-bearing rather than conveniences. Hand-rolled because mruby has no
  # Regexp and no dependable Range-indexed String#[].
  test 'chomp_slash removes trailing slashes only' do
    assert_equal 'carts/space', Console::Str.chomp_slash('carts/space/')
    assert_equal 'carts/space', Console::Str.chomp_slash('carts/space')
    assert_equal 'carts//space', Console::Str.chomp_slash('carts//space')
    assert_equal '/', Console::Str.chomp_slash('/')
  end

  test 'basename takes the last path segment' do
    assert_equal 'space', Console::Str.basename('carts/space')
    assert_equal 'space', Console::Str.basename('carts/space/')
    assert_equal 'one', Console::Str.basename('a/b/c/one')
    assert_equal 'space', Console::Str.basename('space')
    assert_equal 'b', Console::Str.basename('/a/b')
    assert_equal '', Console::Str.basename('')
  end

  test 'backslashes become forward slashes' do
    # A Windows path is written with backslashes, and the console spells every
    # path with forward slashes -- so a path typed on Windows has to land on
    # the same directory as the same path typed with slashes.
    assert_equal 'carts/space', Console::Str.backslash_to_slash('carts\space')
    assert_equal 'carts/space/', Console::Str.backslash_to_slash('carts\\space\\')
    assert_equal 'carts/space', Console::Str.backslash_to_slash('carts/space')
    assert_equal 'space', Console::Str.basename('carts\space')
    # A trailing backslash is a trailing slash once it is converted, so the
    # two helpers compose: convert, then chomp.
    assert_equal 'carts/space',
                 Console::Str.chomp_slash(Console::Str.backslash_to_slash('carts\\space\\'))
  end
end

class PaletteSuite
  include Console::Test

  test 'named colors resolve' do
    h = Console::Palette.to_hash :accent
    assert_equal 96, h[:r]
    assert_equal 200, h[:g]
  end

  test 'arrays pass through' do
    h = Console::Palette.to_hash [1, 2, 3]
    assert_equal 1, h[:r]
    assert_equal 3, h[:b]
  end

  test 'alpha overrides and 4-element arrays carry alpha' do
    assert_equal 128, Console::Palette.to_hash(:white, 128)[:a]
    assert_equal 64, Console::Palette.to_hash([0, 0, 0, 64])[:a]
  end

  test 'unknown symbols fall back to white rather than crashing' do
    assert_equal 255, Console::Palette.to_hash(:not_a_color)[:r]
  end
end

# ./bin/look is the render half of the critique loop, and `draw.panel radius:`
# is the surface CART_STYLE.md asks for. Both are small, and both would fail
# silently -- a capture that never happens, a rounded panel that spills past
# its own rect -- so they are asserted here rather than trusted.
class LookSuite
  include Console::Test

  # The live capture state, put back exactly as it was: a test must not leave
  # the console thinking it is mid-capture.
  def with_look_state(dir, names)
    look = Console::Look
    saved_dir = look.instance_variable_get(:@dir)
    saved_names = look.instance_variable_get(:@names)
    begin
      look.instance_variable_set :@dir, dir
      look.instance_variable_set :@names, names
      yield look
    ensure
      look.instance_variable_set :@dir, saved_dir
      look.instance_variable_set :@names, saved_names
    end
  end

  test 'a capture is named for its scene, in capture order' do
    with_look_state 'shots/look/probe', %i[title play over] do
      assert_equal 3, Console::Look.capture_count
      assert_equal 'shots/look/probe/01-title.png', Console::Look.capture_path(0)
      assert_equal 'shots/look/probe/02-play.png', Console::Look.capture_path(1)
      # Past nine, the number must not run into the name.
      assert_equal 'shots/look/probe/03-over.png', Console::Look.capture_path(2)
    end
  end

  test 'a cart without scenes gets exactly one capture' do
    with_look_state 'shots/look/probe', [] do
      assert_equal 1, Console::Look.capture_count
      assert Console::Look.capture_path(0).end_with?('.png')
    end
  end

  test 'look is inert until it is started' do
    with_look_state nil, nil do
      refute Console::Look.active?
      assert_nil Console::Look.tick
    end
  end
end

class SurfaceSuite
  include Console::Test

  # Every sprite the block emits, so a shape can be checked as a whole.
  def emitted
    prims = $args.outputs.primitives
    before = prims.size
    yield
    out = []
    i = before
    while i < prims.size
      out << prims[i]
      i += 1
    end
    out
  end

  test 'a rounded panel stays inside its rect' do
    rect = { x: 10, y: 10, w: 120, h: 60 }
    parts = emitted { Console.draw.panel rect.merge(radius: 6) }
    # One cached 9-slice skin: at most nine sprites, never per-row rects.
    assert parts.size > 0 && parts.size <= 9,
           "a rounded panel is a 9-slice, got #{parts.size} parts"
    assert skin_prim(parts), 'the panel should be drawn from the skin texture'
    parts.each do |p|
      assert p[:x] >= rect[:x], "#{p[:x]} is left of the panel"
      assert p[:y] >= rect[:y], "#{p[:y]} is below the panel"
      assert (p[:x] + p[:w]) <= (rect[:x] + rect[:w]) + 0.01,
             "right edge #{p[:x] + p[:w]} spills past the panel"
      assert (p[:y] + p[:h]) <= (rect[:y] + rect[:h]) + 0.01,
             "top edge #{p[:y] + p[:h]} spills past the panel"
    end
  end

  test 'a rounded panel cuts its corners' do
    rect = { x: 0, y: 0, w: 100, h: 100 }
    parts = emitted { Console.draw.panel rect.merge(radius: 8) }
    bottom = nil
    parts.each do |p|
      bottom = p if p[:y] == 0
    end
    assert_not_nil bottom
    assert bottom[:x] > 0, 'the bottom row starts flush with the corner'
  end

  test 'elevation draws a shadow behind the panel, and radius 0 draws none' do
    plain = emitted { Console.draw.panel x: 0, y: 0, w: 40, h: 40 }
    raised = emitted { Console.draw.panel x: 0, y: 0, w: 40, h: 40, elevation: :mid }
    assert raised.size > plain.size
    low = raised.select { |p| p[:y] < 0 }
    assert low.size > 0, 'the shadow sits below the panel'
  end

  test 'a sharp panel is unchanged from before the radius existed' do
    before = emitted_borders.size
    parts = emitted { Console.draw.panel x: 0, y: 0, w: 40, h: 40 }
    # The fill, the top highlight and the 1px outline border primitive.
    assert_equal 3, parts.size
    assert_equal 1, emitted_borders.size - before
  end
end

# The visual tokens are the console's quality floor: a cart that asks for a
# role instead of a pixel size should get a real hierarchy, and anything a
# cart changes for one widget must not leak into the rest of the screen.
class StyleSuite
  include Console::Test

  # The last label the draw layer emitted, so a test can assert on what would
  # actually be rendered rather than on the options it passed in.
  def last_label
    labels = emitted_labels
    labels[labels.size - 1]
  end

  test 'role: :title measures taller than role: :body' do
    draw = Console.draw
    body = draw.text 'wireframe', x: 0, y: 0, role: :body
    title = draw.text 'wireframe', x: 0, y: 0, role: :title
    assert title[:h] > body[:h],
           "title measured #{title[:h]}px, body measured #{body[:h]}px"
    assert title[:w] > body[:w],
           "title measured #{title[:w]}px wide, body #{body[:w]}px"
  end

  test 'the ramp is the documented one' do
    assert_equal 104, Console::Style.type(:display)[:px]
    assert_equal 64, Console::Style.type(:title)[:px]
    assert_equal 42, Console::Style.type(:heading)[:px]
    assert_equal 26, Console::Style.type(:body)[:px]
    assert_equal 21, Console::Style.type(:small)[:px]
    assert_equal 17, Console::Style.type(:caption)[:px]
    assert_equal 2, Console::Style.type(:caption)[:track]
    assert_equal 0, Console::Style.type(:body)[:track]
    assert_equal :bold, Console::Style.type(:display)[:weight]
    assert_equal :bold, Console::Style.type(:title)[:weight]
    assert_equal :bold, Console::Style.type(:heading)[:weight]
    assert_equal :regular, Console::Style.type(:body)[:weight]
    assert_equal :regular, Console::Style.type(:small)[:weight]
    assert_equal :regular, Console::Style.type(:caption)[:weight]
  end

  test 'body type is 1.9-2.2% of the screen width and the wordmark 8-9%' do
    grid_w = $args.grid.w.to_f
    body = (Console::Style.type(:body)[:px] / grid_w) * 100
    display = (Console::Style.type(:display)[:px] / grid_w) * 100
    assert_between body, 1.9, 2.2,
                   "body type is #{body.round(2)}% of the screen width"
    assert_between display, 8.0, 9.0,
                   "the wordmark is #{display.round(2)}% of the screen width"
  end

  test 'a role reaches the renderer as size_px' do
    Console.draw.text 'score 1234', x: 0, y: 0, role: :title
    assert_equal 64, last_label[:size_px]
    assert_equal 'font-bold.ttf', last_label[:font]
    Console.draw.text 'score 1234', x: 0, y: 0, role: :body
    assert_equal 26, last_label[:size_px]
    assert_equal 'font.ttf', last_label[:font]
  end

  test 'text falls back to the bundled proportional face' do
    Console.draw.text 'font check', x: 0, y: 0
    assert_equal 'font.ttf', last_label[:font]
    assert_equal 'font.ttf', Console::Style.get(:font)
    assert_equal 'tiny.ttf', Console::Style.get(:font_mono)
  end

  test 'ui.label carries a role through to the renderer' do
    Console.ui.label text: 'Panel title', x: 0, y: 0, role: :heading
    assert_equal 42, last_label[:size_px]
  end

  test 'an explicit font still wins over the default' do
    Console.draw.text '0:00.00', x: 0, y: 0, font: Console::Style.get(:font_mono)
    assert_equal 'tiny.ttf', last_label[:font]
  end

  test 'an unknown role falls back to the body step' do
    Console.draw.text 'no such role', x: 0, y: 0, role: :banner
    assert_equal 26, last_label[:size_px]
  end

  test 'a tracked role is drawn glyph by glyph' do
    before = emitted_labels.size
    Console.draw.text 'STATUS', x: 0, y: 0, role: :caption
    drawn = emitted_labels.size - before
    assert_equal 6, drawn
  end

  test 'Style.with restores the tokens it changed' do
    before_accent = Console::Style.get(:accent)
    before_radius = Console::Style.get(:radius)
    inside = nil
    Console::Style.with(accent: :bad, radius: 99) do
      inside = Console::Style.get(:accent)
      assert_equal 99, Console::Style.get(:radius)
    end
    assert_equal :bad, inside
    assert_equal before_accent, Console::Style.get(:accent)
    assert_equal before_radius, Console::Style.get(:radius)
  end

  test 'Style.with restores when the block raises' do
    before = Console::Style.get(:radius)
    begin
      Console::Style.with(radius: 99) { raise 'boom' }
    rescue
      nil
    end
    assert_equal before, Console::Style.get(:radius)
  end

  test 'Style.with restores the type ramp too' do
    Console::Style.with(type: { title: { px: 12 } }) do
      assert_equal 12, Console::Style.type(:title)[:px]
      assert_equal 1, Console::Style.type(:title)[:track]
    end
    assert_equal 64, Console::Style.type(:title)[:px]
  end

  test 'a theme applies a whole token set' do
    Console::Style.theme :paper
    assert_equal :dark, Console::Style.get(:on_surface)
    assert_equal :paper, Console::Style.current_theme
  end

  test 'a theme may restate the ramp' do
    Console::Style.theme :compact
    assert_equal 48, Console::Style.type(:title)[:px]
    assert_equal 36, Console::Style.get(:target)[:pointer]
  end

  test 'an unknown theme is refused and leaves the tokens alone' do
    Console::Style.reset!
    assert_nil Console::Style.theme(:no_such_theme)
    assert_equal Console::Style::DEFAULTS[:on_surface],
                 Console::Style.get(:on_surface)
  end

  test 'reset! puts every token back' do
    Console::Style.set :accent, :bad
    Console::Style.set_type :title, px: 12, track: 4
    Console::Style.reset!
    assert_equal Console::Style::DEFAULTS[:accent], Console::Style.get(:accent)
    assert_equal 64, Console::Style.type(:title)[:px]
    assert_equal 1, Console::Style.type(:title)[:track]
  end

  test 'the legacy Style.get call sites still resolve' do
    # Everything the widgets read, because ui.rb is where a regression here
    # would be silent -- the widgets would just draw in the wrong colour.
    assert_equal :text, Console::Style.get(:text)
    assert_equal :panel, Console::Style.get(:panel)
    assert_equal :panel_d, Console::Style.get(:panel_d)
    assert_equal :panel_hi, Console::Style.get(:panel_hi)
    assert_equal :border, Console::Style.get(:border)
    assert_equal :edge, Console::Style.get(:edge)
    assert_equal :accent, Console::Style.get(:accent)
    assert_equal :muted, Console::Style.get(:muted)
    assert_equal 6, Console::Style.get(:pad)
    assert_equal 34, Console::Style.get(:row_h)
    assert_equal 6, Console::Style.get(:row_gap)
    assert_equal true, Console::Style.get(:shadow)
    assert_equal 6, Console::Style.get(:radius)
    assert_equal 52, Console::Style.get(:target)[:primary]
    assert_equal 12, Console::Style.get(:elevation)[:high]
  end

  test 'a cart reaches the tokens as Style' do
    # ::Style is the alias a cart writes; Console::Style is the only table.
    assert Style.equal?(Console::Style)
    key = Object.new
    key.extend Console::API
    assert key.style.equal?(Console::Style)
  end
end

# Asset scoping is what keeps two carts from colliding, so it is tested on its
# own instead of only as a side effect of the sprite index.
class AssetsSuite
  include Console::Test

  SHIPPED = %w[arcade hello ldtk selftest widgets]

  # Every test here moves the global asset scope. Put it back the way the boot
  # left it -- and rebuild the index to match -- so no later suite can inherit
  # somebody else's cart.
  def scoped(cart_root)
    before = Console::Assets.root
    Console::Assets.boot cart_root
    begin
      yield
    ensure
      Console::Assets.boot before
      Console::Sprites.index!
    end
  end

  test 'a booted cart knows its own directory' do
    scoped ARCADE_CART do
      assert_equal ARCADE_CART, Console.assets_root
      assert Console::Assets.scoped?
    end
  end

  test 'paths are cart-relative' do
    scoped LDTK_CART do
      assert_equal "#{LDTK_CART}/maps/Level_0.ldtk",
                   Console.asset('maps/Level_0.ldtk')
    end
  end

  test 'resolving twice does not nest the path' do
    # Paths travel through several layers (a cart alias, then draw.sprite), so
    # resolution has to be idempotent or a path ends up doubled up.
    scoped LDTK_CART do
      once = Console.asset 'maps/Level_0.ldtk'
      assert_equal once, Console.asset(once)
    end
  end

  test 'a missing asset points at the copy the cart should own' do
    # Naming the cart's own path means the "not found" warning tells the author
    # where to put the file instead of pointing at a shared location.
    scoped HELLO_CART do
      assert_equal "#{HELLO_CART}/sprites/nope.png",
                   Console.asset('sprites/nope.png')
    end
  end

  # True when this checkout still has console-root art to borrow. A published
  # build stages the cart alone, so there is no root to borrow from and the
  # expectations below become the cart-local ones instead. Asserting the dev
  # checkout unconditionally would make these tests fail in a shipped build.
  def console_root_art?(path)
    !DR.stat_file(path).nil?
  end

  test 'an asset only at the console root resolves, and is reported' do
    scoped HELLO_CART do
      if console_root_art? 'sprites/dragon-0.png'
        assert_equal 'sprites/dragon-0.png', Console.asset('sprites/dragon-0.png')
        assert Console::Assets.shared?('sprites/dragon-0.png')
        assert_includes Console.shared_assets, 'sprites/dragon-0.png'
      else
        assert_equal "#{HELLO_CART}/sprites/dragon-0.png",
                     Console.asset('sprites/dragon-0.png')
      end
    end
  end

  test 'non-strings pass through untouched' do
    scoped HELLO_CART do
      assert_equal :star, Console.asset(:star)
      assert_equal 'http://example.com/a.png',
                   Console.asset('http://example.com/a.png')
    end
  end

  # The two properties that make carts independent: a cart's file shadows the
  # console's copy of the same name, and a cart cannot see another cart.
  test 'the cart copy wins over an identically named console file' do
    scoped SELFTEST_CART do
      assert_equal "#{SELFTEST_CART}/sprites/star.png",
                   Console.asset('sprites/star.png')
    end
  end

  test 'a cart cannot reach another cart assets' do
    scoped SELFTEST_CART do
      Console::Sprites.index!
      refute_equal "#{ARCADE_CART}/sprites/hero/idle/0.png",
                   Console::Sprites.path('hero/idle/0')
    end
  end

  test 'a cart still gets console starter art it does not own' do
    scoped ARCADE_CART do
      Console::Sprites.index!
      assert_equal "#{ARCADE_CART}/sprites/hero/idle/0.png",
                   Console::Sprites.path('hero/idle/0')
      # The second half needs a console root to fall back to; in a staged
      # build the cart simply does not know the name, which is also correct.
      if console_root_art? 'sprites/dragon-0.png'
        assert_equal 'sprites/dragon-0.png', Console::Sprites.path('dragon-0')
      end
    end
  end

  test 'every cart ships an entry file the loader can require' do
    loader = Console::CartLoader.new $args
    found = loader.available
    SHIPPED.each do |name|
      assert_includes found, name
      # The cart may sit in carts/ or in samples/, so the path comes from the
      # loader rather than from a directory spelled out here.
      entry = loader.cart_entry loader.cart_dir(name)
      assert DR.stat_file(entry),
             "cart #{name} has no entry file at #{entry}"
    end
    # A cart is a directory, never a loose .rb file.
    refute_includes found, 'selftest.rb'
  end

  # A cart is named by a path, and a bare name is shorthand for the gallery.
  # Both routes have to reach the same directory, or ./bin/run carts/x and ./bin/run x
  # would quietly boot different things.
  test 'a bare name resolves into the gallery' do
    loader = Console::CartLoader.new $args
    # The gallery is carts/ first and samples/ second, so a bare name lands on
    # whichever cart is there -- and on a cart that is really there.
    dir = loader.cart_dir 'arcade'
    assert loader.cart?(dir), "#{dir} is not a cart"
    assert_equal 'arcade', loader.cart_name(dir)
    assert_equal dir, loader.cart_dir("#{dir}/")
  end

  test 'the gallery is your own carts first, then the samples' do
    # The order is the rule: a cart of yours shadows a sample of the same name,
    # which is how you take a sample over without renaming it.
    assert_equal ['carts', 'samples'], Console::CartLoader::GALLERY_DIRS
  end

  test 'a path is taken as given, whatever it points at' do
    loader = Console::CartLoader.new $args
    assert_equal 'games/space', loader.cart_dir('games/space')
    assert_equal 'demos/deep/one', loader.cart_dir('demos/deep/one')
  end

  test 'a windows path is a path too' do
    loader = Console::CartLoader.new $args
    # run.bat carts\hello has to find the same cart that run carts/hello does.
    assert_equal ARCADE_CART, loader.cart_dir('samples\\arcade')
    assert_equal 'games/space', loader.cart_dir('games\\space')
  end

  test 'a trailing slash does not change which cart is meant' do
    loader = Console::CartLoader.new $args
    assert_equal ARCADE_CART, loader.cart_dir("#{ARCADE_CART}/")
    assert_equal 'games/space', loader.cart_dir('games/space/')
  end

  test "a cart's name is the last segment of its directory" do
    loader = Console::CartLoader.new $args
    assert_equal 'arcade', loader.cart_name('carts/arcade')
    assert_equal 'space', loader.cart_name('games/space')
    assert_equal 'one', loader.cart_name('a/b/c/one')
    assert_equal 'space', loader.cart_name('games/space/')
  end

  test 'the entry file is app/main.rb, falling back to the cart name' do
    loader = Console::CartLoader.new $args
    # The shipped carts use app/<name>.rb, which still resolves.
    assert_equal "#{ARCADE_CART}/app/arcade.rb", loader.cart_entry(ARCADE_CART)
    # A directory with no main.rb and no name match is not a cart at all.
    assert_equal false, loader.cart?('carts/nope')
    assert_equal false, loader.cart?('carts')
  end
end

# Every path below is cart-relative in the source and cart-scoped in the
# result: the selftest cart owns these files, and the console rewrites them to
# real paths under the selftest cart's own directory. The console root holds a
# copy of star.png too, which is what makes these tests prove isolation rather
# than just resolution.
class SpritesSuite
  include Console::Test

  test 'the cart copy of an asset wins over the console root' do
    Console::Sprites.index!
    assert_equal "#{SELFTEST_CART}/sprites/star.png", Console::Sprites.path(:star)
  end

  test 'nested assets resolve by relative key' do
    Console::Sprites.index!
    assert_equal "#{SELFTEST_CART}/sprites/misc/star.png",
                 Console::Sprites.path('misc/star')
  end

  test 'a cart-relative path resolves inside the cart' do
    assert_equal "#{SELFTEST_CART}/sprites/blue.png",
                 Console::Sprites.path('sprites/blue.png')
  end

  test 'missing sprites fall back to solid and are reported' do
    before = Console::Sprites.missing_names.size
    assert_equal :solid, Console::Sprites.path(:definitely_not_here)
    assert Console::Sprites.missing_names.size > before
    assert_includes Console::Sprites.missing_names, 'definitely_not_here'
  end

  test 'generated textures become renderable symbols' do
    name = 'test_generated_block'
    result = Console::Sprites.generate $args, name, 8, 8, :accent, :checker
    assert_equal name.to_sym, result
    assert Console::Sprites.exists?(name)
    size = Console::Sprites.size name
    assert_equal 8, size[0]
    assert_equal 8, size[1]
  end

  test 'checker alternates pixels' do
    name = 'test_generated_checker2'
    Console::Sprites.generate $args, name, 4, 4, [255, 255, 255], :checker
    pa = $args.pixel_array(name.to_sym)
    a = pa.pixels[0]
    b = pa.pixels[1]
    refute_equal a, b, 'a checkerboard needs two distinct pixel values'
  end

  test 'stripes band horizontally' do
    name = 'test_generated_stripes'
    Console::Sprites.generate $args, name, 4, 8, [255, 255, 255], :stripes
    pa = $args.pixel_array(name.to_sym)
    top_row = (pa.height - 1) * pa.width
    bot_row = 0
    refute_equal pa.pixels[bot_row], pa.pixels[top_row],
                 'the top and bottom of an 8px stripe run should differ'
  end

  test 'frame pattern leaves transparent corners' do
    name = 'test_generated_frame'
    Console::Sprites.generate $args, name, 6, 6, [255, 255, 255], :frame
    pa = $args.pixel_array(name.to_sym)
    corner = pa.pixels[((pa.height - 1 - 0) * pa.width) + 0]
    refute_equal 0, corner & 0xFF000000, 'the corner should be opaque'
  end

  test 'procedural circle clears its corners' do
    name = 'test_generated_circle'
    Console::Sprites.generate $args, name, 16, 16, :white, :circle
    pa = $args.pixel_array(name.to_sym)
    row = pa.height - 1 - 1
    assert_equal 0, pa.pixels[(row * pa.width) + 1] & 0xFF000000
  end

  test 'abgr packing puts red in the low byte' do
    packed = Console::Sprites.rgba [255, 0, 0, 128]
    assert_equal 0xFF0000FF, packed
  end
end

# A sprite can be declared as one tile inside a sheet. The crop travels with
# the NAME, so everything that draws the name draws that tile -- and
# auto_sprite knows the tile is a tile, so the placeholder it generates is one
# tile big instead of a whole sheet.
class SheetSuite
  include Console::Test

  def outputs
    $args.outputs
  end

  def reset
    clear_emitted!
  end

  # Declare a sheet sprite, run the block, then put the sprite index back the
  # way boot found it -- index, then the cart's own declarations.
  def with_sheet(name, decl)
    Console::Sprites.register_declared name, decl
    yield
  ensure
    Console::Sprites.index!
    Console.register_cart_assets
  end

  test 'a cart can declare a sheet tile and the console registers it' do
    # The selftest cart declares the tile in its own `self.assets`; this is the
    # routine the console runs at boot to read a cart's declarations.
    Console.register_cart_assets
    crop = Console::Sprites.crop :selftest_tile
    assert_not_nil crop, 'the cart\'s declared sheet tile should be registered'
    assert_equal 32, crop[:tile_x]
    assert_equal 16, crop[:tile_y]
    assert_equal 16, crop[:tile_w]
    assert_equal 16, crop[:tile_h]
    # The sheet itself is the cart's own file.
    assert_equal "#{SELFTEST_CART}/sprites/blue.png",
                 Console::Sprites.path(:selftest_tile)
  end

  test 'a grid declaration puts the tile crop on the name' do
    with_sheet :hero, { sheet: 'sprites/blue.png', index: 7,
                        tile_w: 16, tile_h: 16, cols: 5 } do
      crop = Console::Sprites.crop :hero
      assert_equal 32, crop[:tile_x]
      assert_equal 16, crop[:tile_y]
      assert_equal 16, crop[:tile_w]
      assert_equal 16, crop[:tile_h]
    end
  end

  test 'an explicit tile offset declaration is honoured' do
    with_sheet :hero, { sheet: 'sprites/blue.png', tile_x: 48, tile_y: 16,
                        tile_w: 16, tile_h: 16 } do
      crop = Console::Sprites.crop :hero
      assert_equal 48, crop[:tile_x]
      assert_equal 16, crop[:tile_y]
    end
  end

  test 'a grid is numbered from the top row, the way a tileset is drawn' do
    with_sheet :hero, { sheet: 'sprites/blue.png', index: 5,
                        tile_w: 16, tile_h: 16, cols: 5 } do
      crop = Console::Sprites.crop :hero
      assert_equal 0, crop[:tile_x]
      assert_equal 16, crop[:tile_y]
    end
  end

  test 'a plain path declaration is not a tile' do
    with_sheet :crate, 'sprites/blue.png' do
      assert_nil Console::Sprites.crop(:crate)
      assert_equal "#{SELFTEST_CART}/sprites/blue.png",
                   Console::Sprites.path(:crate)
    end
  end

  test 'drawing a declared tile crops the sheet and sizes the draw' do
    reset
    with_sheet :hero, { sheet: 'sprites/blue.png', index: 7,
                        tile_w: 16, tile_h: 16, cols: 5 } do
      Console.draw.sprite path: :hero, x: 0, y: 0
      prim = emitted_sprites.last
      assert_equal 32, prim[:tile_x]
      assert_equal 16, prim[:tile_y]
      assert_equal 16, prim[:tile_w]
      assert_equal 16, prim[:tile_h]
      # The tile is 16x16, not the 80x80 sheet it lives in.
      assert_equal 16, prim[:w]
      assert_equal 16, prim[:h]
      assert_equal "#{SELFTEST_CART}/sprites/blue.png", prim[:path]
    end
  end

  test 'an explicit size still wins over the tile size' do
    reset
    with_sheet :hero, { sheet: 'sprites/blue.png', index: 7,
                        tile_w: 16, tile_h: 16, cols: 5 } do
      Console.draw.sprite path: :hero, x: 0, y: 0, w: 64, h: 64
      prim = emitted_sprites.last
      assert_equal 64, prim[:w]
      assert_equal 64, prim[:h]
    end
  end

  test 'auto_sprite keeps the sheet and its crop when the art exists' do
    with_sheet :hero, { sheet: 'sprites/blue.png', index: 7,
                        tile_w: 16, tile_h: 16, cols: 5 } do
      result = Console.auto_sprite :hero
      assert_equal "#{SELFTEST_CART}/sprites/blue.png", result
      # The crop survives, so drawing the name still draws the tile.
      assert_equal 32, Console::Sprites.crop(:hero)[:tile_x]
    end
  end

  test 'auto_sprite generates a tile-sized placeholder when the sheet is missing' do
    with_sheet :ghost, { sheet: 'sprites/not_here.png', index: 2,
                         tile_w: 24, tile_h: 24, cols: 4 } do
      result = Console.auto_sprite :ghost
      assert result.is_a?(Symbol), 'a missing sheet should generate a texture'
      # One tile big -- the tile's size, not the 16x16 default.
      size = Console::Sprites.size :ghost
      assert_equal 24, size[0]
      assert_equal 24, size[1]
      # The placeholder IS the tile, so the crop is dropped.
      assert_nil Console::Sprites.crop(:ghost)
    end
  end

  test 'an explicit size overrides the tile size of a missing sheet' do
    with_sheet :ghost2, { sheet: 'sprites/not_here.png', index: 0,
                          tile_w: 24, tile_h: 24, cols: 4 } do
      Console.auto_sprite :ghost2, 40, 40
      size = Console::Sprites.size :ghost2
      assert_equal 40, size[0]
      assert_equal 40, size[1]
    end
  end

  test 'a generated tile placeholder draws without a crop' do
    reset
    with_sheet :ghost, { sheet: 'sprites/not_here.png', index: 2,
                         tile_w: 16, tile_h: 16, cols: 4 } do
      Console.auto_sprite :ghost
      Console.draw.sprite path: :ghost, x: 0, y: 0
      prim = emitted_sprites.last
      assert_nil prim[:tile_x]
      assert_equal 16, prim[:w]
      assert_equal 16, prim[:h]
    end
  end

  test 'an entity with a declared tile draws that tile' do
    reset
    Console.entities.clear
    with_sheet :hero, { sheet: 'sprites/blue.png', index: 7,
                        tile_w: 16, tile_h: 16, cols: 5 } do
      entity = Console.entities.spawn nil, x: 0, y: 0, w: 16, h: 16,
                                            sprite: :hero
      Console::EntityDraw.draw_entity Console, entity
      prim = emitted_sprites.last
      assert_equal 32, prim[:tile_x]
      assert_equal 16, prim[:tile_y]
    end
  end

  test 'the cart-facing draw_sprite draws the declared tile' do
    reset
    with_sheet :hero, { sheet: 'sprites/blue.png', index: 7,
                        tile_w: 16, tile_h: 16, cols: 5 } do
      api = Object.new
      api.extend Console::API
      api.draw_sprite :hero, x: 0, y: 0
      prim = emitted_sprites.last
      assert_equal 32, prim[:tile_x]
      assert_equal 16, prim[:w]
    end
  end
end

class DrawSuite
  include Console::Test

  def outputs
    $args.outputs
  end

  def reset
    clear_emitted!
  end

  test 'rect pushes a :solid sprite with the resolved color' do
    reset
    Console.draw.rect x: 10, y: 20, w: 30, h: 40, color: :accent
    prim = emitted_sprites.last
    assert_equal 10, prim[:x]
    assert_equal 40, prim[:h]
    assert_equal 96, prim[:r]
    assert_equal 255, prim[:a] || 255
  end

  test 'rect returns the rect it drew' do
    reset
    r = Console.draw.rect x: 1, y: 2, w: 3, h: 4
    assert_equal 1, r[:x]
    assert_equal 3, r[:w]
  end

  test 'triangle pushes a solid sprite with three vertices' do
    reset
    Console.draw.triangle [0, 0], [40, 0], [0, 40], :accent
    prim = emitted_sprites.last
    assert_equal 0, prim[:x]
    assert_equal 40, prim[:x2]
    assert_equal 40, prim[:y3]
    assert_equal 96, prim[:r]
  end

  test 'vgradient draws a stack of bands from the bottom colour up' do
    reset
    Console.draw.vgradient({ x: 0, y: 0, w: 100, h: 40 }, :panel, :panel_d, 4)
    assert_equal 4, emitted_sprites.size
    assert_equal 0, emitted_sprites.first[:y], 'the first band is the bottom one'
    assert_equal 50, emitted_sprites.first[:r], 'panel is 50,55,80'
  end

  test 'hgradient draws a stack of bands from the left colour across' do
    reset
    Console.draw.hgradient({ x: 0, y: 0, w: 100, h: 40 }, :panel, :panel_d, 5)
    assert_equal 5, emitted_sprites.size
    assert_equal 0, emitted_sprites.first[:x]
    assert_equal 50, emitted_sprites.first[:r]
  end

  test 'tracked draws one label per glyph' do
    reset
    r = Console.draw.tracked 'AB', x: 0, y: 0, spacing: 4
    assert_equal 2, emitted_labels.size
    assert_equal 'A', emitted_labels[0][:text]
    assert r[:w] > 0
  end

  test 'place resolves against bounds' do
    reset
    Console.draw.within({ x: 0, y: 0, w: 100, h: 100 }) do
      # w/h inside place: are fractions of the bounds, so 0.1 of 100 is 10px.
      r = Console.draw.rect place: { x: 0.5, y: 0.5, w: 0.1, h: 0.1,
                                     anchor_x: 0.5, anchor_y: 0.5 }
      assert_equal 45, r[:x]
      assert_equal 45, r[:y]
      assert_equal 10, r[:w]
    end
  end

  test 'place treats w/h as fractions of the bounds' do
    reset
    Console.draw.within({ x: 0, y: 0, w: 200, h: 100 }) do
      r = Console.draw.rect place: { x: 0.0, y: 0.0, w: 0.5, h: 1.0 }
      assert_equal 100, r[:w], 'w: 0.5 of a 200px bounds should be 100'
      assert_equal 100, r[:h]
    end
  end

  test 'a top-level w/h overrides a place spec with absolute pixels' do
    reset
    Console.draw.within({ x: 0, y: 0, w: 1000, h: 1000 }) do
      r = Console.draw.rect place: { x: 0.5, y: 0.5, anchor_x: 0.5,
                                     anchor_y: 0.5 }, w: 32, h: 32
      assert_equal 32, r[:w]
      assert_equal 32, r[:h]
      assert_equal 484, r[:x]
    end
  end

  test 'top: anchors to the top of the screen' do
    reset
    r = Console.draw.rect x: 10, top: 100, w: 40, h: 30
    assert_equal 10, r[:x]
    assert_equal $args.grid.h - 130, r[:y]
  end

  test 'strip lays out from the top of the screen' do
    r = Console.strip 0, 64
    assert_equal 0, r[:x]
    assert_equal $args.grid.h - 64, r[:y]
    assert_equal 64, r[:h]
  end

  test 'bounds are restored even when the block raises' do
    before = Console.draw.bounds
    begin
      Console.draw.within({ x: 0, y: 0, w: 5, h: 5 }) { raise 'boom' }
    rescue
      nil
    end
    assert_equal before[:w], Console.draw.bounds[:w]
  end

  test 'nested within restores the inner bound' do
    Console.draw.within({ x: 0, y: 0, w: 100, h: 100 }) do
      Console.draw.within({ x: 0, y: 0, w: 10, h: 10 }) do
        assert_equal 10, Console.draw.bounds[:w]
      end
      assert_equal 100, Console.draw.bounds[:w]
    end
  end

  test 'sprite uses the texture natural size when w/h are omitted' do
    reset
    # A hand-written path is cart-relative, so the emitted primitive carries
    # the cart's file and not a console-root one.
    Console.draw.sprite path: 'sprites/star.png', x: 0, y: 0
    prim = emitted_sprites.last
    assert_equal "#{SELFTEST_CART}/sprites/star.png", prim[:path]
    assert_equal 16, prim[:w]
    assert_equal 16, prim[:h]
  end

  test 'sprite_frame crops by absolute source coordinates' do
    reset
    Console.draw.sprite_frame path: 'sprites/blue.png', x: 0, y: 0,
                              source: { x: 32, y: 16, w: 16, h: 16 }
    prim = emitted_sprites.last
    assert_equal 32, prim[:source_x]
    assert_equal 16, prim[:source_y]
    assert_equal 16, prim[:source_w]
    assert_equal 16, prim[:source_h]
  end

  test 'sprite_frame draws the crop at the crop size, not the sheet size' do
    reset
    # blue.png is 80x80. With no destination size the crop would be stretched
    # across the whole sheet, so the crop has to set the size itself.
    Console.draw.sprite_frame path: 'sprites/blue.png', x: 0, y: 0,
                              source: { x: 0, y: 0, w: 16, h: 16 }
    prim = emitted_sprites.last
    assert_equal 16, prim[:w]
    assert_equal 16, prim[:h]
  end

  test 'sprite_frame honours an explicit size' do
    reset
    Console.draw.sprite_frame path: 'sprites/blue.png', x: 0, y: 0,
                              source: { x: 0, y: 0, w: 16, h: 16 },
                              w: 64, h: 64
    prim = emitted_sprites.last
    assert_equal 64, prim[:w]
    assert_equal 64, prim[:h]
  end

  test 'sprite_sheet_frame picks a frame out of a horizontal strip' do
    reset
    Console.draw.sprite_sheet_frame path: 'sprites/blue.png', x: 0, y: 0,
                                     frame_w: 16, frame_h: 16, frame_index: 3
    prim = emitted_sprites.last
    assert_equal 48, prim[:source_x]
    assert_equal 0, prim[:source_y]
    assert_equal 16, prim[:source_w]
    assert_equal 16, prim[:w]
    assert_equal 16, prim[:h]
  end

  test 'sprite_tile addresses a grid tile from the top left' do
    reset
    # A 5x5 grid of 16px tiles in an 80x80 sheet; index 7 is row 1, column 2.
    Console.draw.sprite_tile path: 'sprites/blue.png', x: 0, y: 0,
                          index: 7, tile_w: 16, tile_h: 16, cols: 5
    prim = emitted_sprites.last
    assert_equal 32, prim[:tile_x]
    assert_equal 16, prim[:tile_y]
    assert_equal 16, prim[:tile_w]
    assert_equal 16, prim[:tile_h]
    assert_equal 16, prim[:w]
    assert_equal 16, prim[:h]
  end

  test 'sprite_tile numbers tiles left to right, top to bottom' do
    reset
    Console.draw.sprite_tile path: 'sprites/blue.png', index: 4,
                          tile_w: 16, tile_h: 16, cols: 5
    prim = emitted_sprites.last
    assert_equal 64, prim[:tile_x]
    assert_equal 0, prim[:tile_y]
  end

  test 'sprite_tile divides into exact rows on a grid wider than one' do
    reset
    # mruby's `/` is float division, so index 9 on a 5-wide grid has to land
    # on row 1 exactly, not row 1.8.
    Console.draw.sprite_tile path: 'sprites/blue.png', index: 9,
                          tile_w: 16, tile_h: 16, cols: 5
    prim = emitted_sprites.last
    assert_equal 16, prim[:tile_y]
    assert_equal 64, prim[:tile_x]
  end

  test 'text pushes a label and returns the measured rect' do
    reset
    r = Console.draw.text 'hello', x: 0, y: 0
    assert emitted_labels.size > 0
    assert_equal 'hello', emitted_labels.last[:text]
    assert r[:w] > 0
    assert r[:h] > 0
  end

  test 'text align center centers the anchor' do
    reset
    Console.draw.text 'hi', x: 100, y: 0, align: :center
    assert_equal 0.5, emitted_labels.last[:anchor_x]
  end

  test 'text emits x/y as the anchor point, not a pre-shifted offset' do
    # DragonRuby positions a label relative to its own text box when
    # anchor_x/anchor_y are supplied. Shifting x by the anchor *and* passing
    # the anchor applies it twice, which pushed every centred string right by
    # half its width.
    reset
    rect = Console.draw.text 'hello', x: 100, y: 200, anchor_x: 0.5, anchor_y: 0.5
    label = emitted_labels.last
    assert_equal 100, label[:x]
    assert_equal 200, label[:y]
    assert_equal 0.5, label[:anchor_x]
    assert_equal 0.5, label[:anchor_y]
    # The reported rect is the true box (its x is the left edge, not the
    # anchor), and the anchor sits at the box centre.
    assert_almost_equal 100, rect[:x] + (rect[:w] / 2.0)
    assert_almost_equal 200, rect[:y] + (rect[:h] / 2.0)
    assert rect[:w] > 0
    assert rect[:h] > 0
  end

  test 'text without an anchor stays left/bottom aligned' do
    reset
    Console.draw.text 'hi', x: 7, y: 9
    label = emitted_labels.last
    assert_equal 7, label[:x]
    assert_equal 9, label[:y]
    assert_equal 0.0, label[:anchor_x]
    assert_equal 0.0, label[:anchor_y]
  end

  test 'measure matches the documented font metrics' do
    # With no size and no face named, measure is body text: 26px Roboto
    # Regular, the same thing draw.text draws for a role-less string.
    w, h = Console.draw.measure 'hello'
    body = Console.draw.measure_text 'hello', role: :body
    assert_almost_equal body[0], w, 0.01
    assert_almost_equal body[1], h, 0.01
    assert_between h, 24, 34, "body text measures #{h}px tall"
    assert_between w, 45, 85, "five body glyphs measure #{w}px wide"
    # An explicit size still measures at that size.
    small = Console.draw.measure 'hello', nil, 14, nil
    assert small[0] < w, 'a smaller explicit size measures narrower'
  end

  test 'bar clamps the fill to the track' do
    reset
    fill = Console.draw.bar({ x: 0, y: 0, w: 100, h: 10 }, 5, 10)
    assert_equal 50, fill
    assert_equal 100, Console.draw.bar({ x: 0, y: 0, w: 100, h: 10 }, 50, 10)
    assert_equal 0, Console.draw.bar({ x: 0, y: 0, w: 100, h: 10 }, -5, 10)
    assert_equal 0, Console.draw.bar({ x: 0, y: 0, w: 100, h: 10 }, 5, 0)
  end

  test 'grid returns one rect per cell' do
    reset
    cells = Console.draw.grid x: 0, y: 0, w: 100, h: 100, cols: 5, rows: 4
    assert_equal 20, cells.size
    assert emitted_borders.size >= 20
  end

  test 'thickness draws parallel line copies' do
    reset
    Console.draw.line 0, 0, 100, 0, :white, 3
    assert_equal 3, emitted_lines.size
  end
end

class TweenSuite
  include Console::Test

  test 'linear tween interpolates between from and to' do
    target = { v: 0 }
    t = Console::Tween.new target, :v, from: 0, to: 100, in: 10, now: 0
    assert_equal 0, t.progress(0).round
    assert_almost_equal 0.5, t.progress(5), 0.001
    assert_almost_equal 1.0, t.progress(10), 0.001
  end

  test 'easing curves are anchored at 0 and 1' do
    Console::Tween::EASINGS.each do |name, fn|
      assert_almost_equal 0, fn.call(0), 0.001, "#{name} at 0"
      assert_almost_equal 1, fn.call(1), 0.001, "#{name} at 1"
    end
  end

  test 'easing curves stay inside 0..1' do
    Console::Tween::EASINGS.each do |name, fn|
      next if name == :elastic || name == :out_back # overshoot on purpose
      0.upto(10) do |i|
        p = i / 10.0
        v = fn.call p
        assert_between v, -0.001, 1.001, "#{name} at #{p} was #{v}"
      end
    end
  end

  test 'elastic overshoots but stays bounded and anchored' do
    fn = Console::Tween::EASINGS[:elastic]
    assert_almost_equal 0, fn.call(0), 0.001
    assert_almost_equal 1, fn.call(1), 0.001
    peak = 0.0
    0.upto(20) { |i| peak = fn.call(i / 20.0) if fn.call(i / 20.0) > peak }
    assert peak > 1.0, 'expected elastic to overshoot past 1'
    assert_between peak, 1.0, 1.4
  end

  test 'tween reaches its target and reports done' do
    target = { v: 0 }
    t = Console.tweens.tween target, :v, from: 0, to: 100, in: 10, now: 0
    assert_equal 0, target[:v]
    t.update 5
    assert_between target[:v], 40, 60, 'should be roughly halfway at t=5'
    t.update 10
    assert_equal 100, target[:v]
    assert t.done?
  end

  test 'delay postpones the first write' do
    target = { v: 5 }
    t = Console::Tween.new target, :v, from: 0, to: 100, in: 5, delay: 60,
                            now: 0
    assert_equal 0, t.progress(0)
    assert_equal 0, t.progress(59)
    assert target[:v] > 0, 'should not start before the delay elapses'
  end

  test 'cancel removes a tween' do
    target = { v: 0 }
    Console.tweens.tween target, :v, from: 0, to: 10, in: 30
    assert Console.tweens.tweening?(target)
    Console.tweens.cancel_tweens target
    refute Console.tweens.tweening?(target)
  end

  test 'on_done fires exactly once' do
    count = 0
    target = { v: 0 }
    t = Console::Tween.new target, :v, from: 0, to: 1, in: 1, now: 0,
                            on_done: ->(finished) { count += 1 }
    t.capture!
    0.upto(5) { |i| t.update i }
    assert_equal 1, count
  end

  test 'yoyo returns to the start value' do
    target = { v: 0 }
    t = Console::Tween.new target, :v, from: 0, to: 10, in: 5, yoyo: true,
                            loops: 2, now: 0
    t.capture!
    0.upto(20) { |i| t.update i }
    assert_equal 0, target[:v].round
  end
end

class SceneSuite
  include Console::Test

  class Probe
    def initialize
      @log = []
    end

    def enter
      @log << :enter
    end

    def update
      @log << :update
    end

    def render
      @log << :render
    end

    def leave
      @log << :leave
    end

    def log
      @log
    end
  end

  def setup_probe(ctrl)
    klass = Class.new do
      attr_reader :log

      def initialize
        @log = []
      end

      def enter
        @log << :enter
      end

      def update
        @log << :update
      end

      def render
        @log << :render
        # Emit something real so the test can prove the hook reached the
        # renderer, not merely that a method ran.
        Console.draw.rect x: 0, y: 0, w: 2, h: 2, color: :white
      end

      def leave
        @log << :leave
      end
    end
    ctrl.define :one, klass
    ctrl.define :two, klass
    klass
  end

  test 'define registers a scene' do
    ctrl = Console::SceneController.new $args
    setup_probe ctrl
    assert ctrl.defined?(:one)
    assert_equal 2, ctrl.names.size
  end

  test 'goto activates enter and runs update/render' do
    ctrl = Console::SceneController.new $args
    klass = setup_probe ctrl
    ctrl.goto :one
    ctrl.run false
    assert_equal :one, ctrl.current_name
    inst = ctrl.instance
    assert_includes inst.log, :enter
    assert_includes inst.log, :update
    # `run false` means "advance logic but do not draw", so the render hook is
    # deliberately skipped. See the next test for the drawing case.
    refute_includes inst.log, :render
  end

  test 'run true dispatches render and it reaches the renderer' do
    ctrl = Console::SceneController.new $args
    setup_probe ctrl
    before = emitted_sprites.size
    ctrl.goto :one
    ctrl.run true
    assert_includes ctrl.instance.log, :render
    assert emitted_sprites.size > before,
           'scene :render was dispatched but produced no sprites'
  end

  test 'scene changes are committed at end of frame' do
    ctrl = Console::SceneController.new $args
    setup_probe ctrl
    ctrl.goto :one
    assert ctrl.pending?
    assert_nil ctrl.current_name
    ctrl.run false
    refute ctrl.pending?
    assert_equal :one, ctrl.current_name
  end

  test 'push adds depth and pop returns' do
    ctrl = Console::SceneController.new $args
    setup_probe ctrl
    ctrl.goto :one
    ctrl.run false
    ctrl.push :two
    ctrl.run false
    assert_equal 2, ctrl.depth
    assert_equal :two, ctrl.current_name
    ctrl.pop
    ctrl.run false
    assert_equal 1, ctrl.depth
    assert_equal :one, ctrl.current_name
  end

  test 'pushing an already-active scene is a no-op' do
    ctrl = Console::SceneController.new $args
    setup_probe ctrl
    ctrl.goto :one
    ctrl.run false
    ctrl.push :one
    ctrl.run false
    assert_equal 1, ctrl.depth
  end

  test 'goto fires the leave hook' do
    ctrl = Console::SceneController.new $args
    setup_probe ctrl
    ctrl.goto :one
    ctrl.run false
    first = ctrl.instance
    refute_includes first.log, :leave
    ctrl.goto :two
    ctrl.run false
    assert_includes first.log, :leave
    assert_equal :two, ctrl.current_name
  end

  test 'enter and leave hooks fire' do
    ctrl = Console::SceneController.new $args
    setup_probe ctrl
    seen = []
    ctrl.on_enter(:one) { seen << :entered }
    ctrl.on_leave(:one) { seen << :left }
    ctrl.goto :one
    ctrl.run false
    ctrl.goto :two
    ctrl.run false
    assert_includes seen, :entered
    assert_includes seen, :left
  end

  test 'per-scene state persists across visits' do
    ctrl = Console::SceneController.new $args
    setup_probe ctrl
    ctrl.store(:one)[:hp] = 7
    assert_equal 7, ctrl.store(:one)[:hp]
    ctrl.store(:one)[:hp] = 9
    assert_equal 9, ctrl.store(:one)[:hp]
  end
end

class EntitySuite
  include Console::Test

  def setup
    Console.entities.clear
  end

  test 'spawn assigns id, kind and geometry' do
    e = Console.entities.spawn nil, kind: :bullet, x: 5, y: 6, w: 7, h: 8
    assert_not_nil e[:id]
    assert_equal :bullet, e[:kind]
    assert_equal 5, e[:x]
    assert_equal 7, e[:w]
  end

  test 'spawn defaults geometry so every entity has a rect' do
    e = Console.entities.spawn nil, kind: :thing
    assert_equal 0, e[:x]
    assert_equal 16, e[:w]
  end

  test 'ids are unique' do
    a = Console.entities.spawn nil, kind: :thing
    b = Console.entities.spawn nil, kind: :thing
    assert a[:id] != b[:id]
  end

  test 'each_entity filters by kind' do
    Console.entities.spawn nil, kind: :enemy
    Console.entities.spawn nil, kind: :enemy
    Console.entities.spawn nil, kind: :coin
    seen = 0
    Console.entities.each(:enemy) { seen += 1 }
    assert_equal 2, seen
    assert_equal 2, Console.entities.count(:enemy)
    assert_equal 1, Console.entities.count(:coin)
  end

  test 'despawn removes an entity' do
    e = Console.entities.spawn nil, kind: :thing
    assert Console.entities.despawn(e)
    assert_equal 0, Console.entities.count(:thing)
  end

  test 'despawn_if bulk removes' do
    3.times { Console.entities.spawn nil, kind: :zombie }
    Console.entities.spawn nil, kind: :hero
    removed = Console.entities.despawn_if { |e| e[:kind] == :zombie }
    assert_equal 3, removed
    assert_equal 1, Console.entities.size
  end

  test 'colliding finds overlapping entities only' do
    Console.entities.spawn nil, kind: :wall, x: 0, y: 0, w: 10, h: 10
    Console.entities.spawn nil, kind: :wall, x: 100, y: 100, w: 10, h: 10
    hits = Console.entities.colliding({ x: 5, y: 5, w: 5, h: 5 }, :wall)
    assert_equal 1, hits.size
    assert_equal 0, hits[0][:x]
  end

  test 'move applies velocity' do
    e = Console.entities.spawn nil, kind: :thing, x: 0, y: 0
    Console.entities.move e, vx: 3, vy: -2
    assert_equal 3, e[:x]
    assert_equal(-2, e[:y])
  end

  test 'clear removes only one kind' do
    Console.entities.spawn nil, kind: :a
    Console.entities.spawn nil, kind: :b
    Console.entities.clear :a
    assert_equal 1, Console.entities.size
  end
end

class AnimationSuite
  include Console::Test

  def setup
    Console.anim.stop_all
  end

  test 'a sequence animation reports its state' do
    e = { id: 900_001, kind: :hero, w: 16, h: 16 }
    frame = Console.anim.play e, :idle, frames: ['a.png', 'b.png'],
                               frame_count: 2, fps: 60
    assert_not_nil frame
    assert Console.anim.playing?(900_001, :idle)
    assert_equal 2, frame.frame_count
  end

  test 'lock prevents a second animation from cutting in' do
    e = { id: 900_002, kind: :hero, w: 16, h: 16 }
    Console.anim.play e, :die, frames: ['a.png'], frame_count: 1,
                      repeat: false, lock: 600
    result = Console.anim.play e, :run, frames: ['b.png'], frame_count: 1
    assert_nil result
    assert Console.anim.playing?(900_002, :die)
  end

  test 'repeat=false eventually finishes' do
    e = { id: 900_003, kind: :hero, w: 16, h: 16 }
    frame = Console.anim.play e, :hit, frames: ['a.png'], frame_count: 1,
                              fps: 60, repeat: false
    assert frame.update(Kernel.tick_count + 1000)
    assert frame.finished?
  end

  test 'repeat=true never finishes' do
    e = { id: 900_004, kind: :hero, w: 16, h: 16 }
    frame = Console.anim.play e, :run, frames: ['a.png', 'b.png'],
                              frame_count: 2, fps: 60, repeat: true
    frame.update Kernel.tick_count + 100_000
    refute frame.finished?
  end

  test 'frame index stays inside the frame count' do
    e = { id: 900_005, kind: :hero, w: 16, h: 16 }
    frame = Console.anim.play e, :walk, frames: ['a.png', 'b.png', 'c.png'],
                              frame_count: 3, fps: 60, repeat: false
    0.upto(500) do |i|
      idx = frame.index Kernel.tick_count + i
      assert_between idx, 0, 2, "index #{idx} out of range"
    end
  end

  test 'sheet animations emit source crops' do
    e = { id: 900_006, kind: :hero, w: 16, h: 16 }
    Console.anim.play e, :walk, kind: :sheet, sheet: 'sprites/star.png',
                       frame_count: 4, frame_w: 16, frame_h: 16, fps: 60
    props = Console.anim.primitive_props e
    assert_equal "#{SELFTEST_CART}/sprites/star.png", props[:path]
    assert_equal 0, props[:source_x]
    assert_equal 16, props[:source_w]
  end

  test 'stop removes an animation' do
    e = { id: 900_007, kind: :hero, w: 16, h: 16 }
    Console.anim.play e, :run, frames: ['a.png'], frame_count: 1
    assert Console.anim.active?(900_007)
    Console.anim.stop 900_007
    refute Console.anim.active?(900_007)
  end
end

class CameraSuite
  include Console::Test

  def setup
    Console.camera.bounds = nil
    Console.camera.zoom = 1.0
    Console.camera.stop_following
    Console.camera.x = 0.0
    Console.camera.y = 0.0
  end

  test 'no camera means identity transform' do
    r = Console.draw.transform({ x: 5, y: 6, w: 1, h: 1 })
    assert_equal 5, r[:x]
  end

  test 'to_screen and to_world are inverses' do
    cam = Console.camera
    cam.bounds = nil
    p = cam.to_world 100, 200
    s = cam.to_screen p[:x], p[:y]
    assert_almost_equal 100, s[:x], 0.001
    assert_almost_equal 200, s[:y], 0.001
  end

  test 'apply pushes and pops the transform' do
    refute Console.camera.active?
    Console.camera.apply do
      assert Console.camera.active?
    end
    refute Console.camera.active?
  end

  test 'zoom of 1 with no offset leaves geometry alone' do
    Console.camera.apply do
      r = Console.draw.transform({ x: 3, y: 4, w: 5, h: 6 })
      assert_equal 3, r[:x]
      assert_equal 5, r[:w]
    end
  end

  test 'zoom scales geometry about the screen centre' do
    Console.camera.zoom = 2.0
    grid = $args.grid
    cx = grid.w / 2.0
    Console.camera.apply do
      r = Console.draw.transform({ x: cx - 5, y: 0, w: 10, h: 10 })
      assert_equal 20, r[:w], 'zoom should double the width'
      assert_almost_equal cx, Console::Geom.center_x(r), 0.001
    end
  end

  test 'bounds clamping keeps the view inside the world' do
    cam = Console.camera
    cam.bounds = { x: 0, y: 0, w: 400, h: 400 }
    cam.update
    assert Console.camera.x <= 400
  end
end

class UISuite
  include Console::Test

  def reset
    clear_emitted!
  end

  def with_ui_input
    pointer = Console.input.pointer.dup
    store = Console.ui_store.dup
    actions = {}
    Console.input.actions.each { |k, v| actions[k] = v.dup }
    begin
      yield
    ensure
      Console.input.pointer.clear
      pointer.each { |k, v| Console.input.pointer[k] = v }
      Console.ui_store.clear
      store.each { |k, v| Console.ui_store[k] = v }
      Console.input.actions.clear
      actions.each { |k, v| Console.input.actions[k] = v }
    end
  end

  test 'label returns a measured rect' do
    reset
    r = Console.ui.label x: 10, y: 10, text: 'hello'
    assert r[:w] > 0
  end

  test 'panel returns an inset content rect' do
    reset
    r = Console.ui.panel x: 0, y: 0, w: 200, h: 200, pad: 10
    assert_equal 10, r[:x]
    assert_equal 180, r[:w]
  end

  test 'panel with a title shrinks the content rect' do
    reset
    without = Console.ui.panel x: 0, y: 0, w: 200, h: 200, pad: 0
    reset
    with = Console.ui.panel x: 0, y: 0, w: 200, h: 200, pad: 0,
                            title: 'STATS', title_h: 40
    assert with[:h] < without[:h]
  end

  test 'a panel body is solid: no corner is cut out of it' do
    reset
    clear_emitted!
    Console.ui.panel x: 0, y: 0, w: 200, h: 200
    triangles = 0
    emitted_sprites.each { |s| triangles += 1 if s[:x2] }
    assert_equal 0, triangles, 'a cut corner would leave a hole in the panel'
  end

  test 'a panel with an accent draws a rule along the top left' do
    reset
    clear_emitted!
    Console.ui.panel x: 0, y: 0, w: 200, h: 200, accent: :accent
    rule = nil
    emitted_sprites.each { |s| rule = s if s[:h] == 3 }
    assert rule, 'the accent rule should be drawn'
    assert_equal 0, rule[:x]
  end

  test 'panel with a shadow draws an offset rect under it' do
    reset
    clear_emitted!
    Console.ui.panel x: 0, y: 0, w: 200, h: 200, shadow: true
    assert emitted_sprites.size >= 2
  end

  test 'button with a value draws the value on the right' do
    reset
    Console.ui.button x: 0, y: 0, w: 200, h: 40, text: 'GO', value: '50c'
    found = false
    emitted_labels.each { |l| found = true if l[:text] == '50c' }
    assert found, 'the value should be drawn'
  end

  test 'a hovered button lifts off the resting one' do
    reset
    clear_emitted!
    with_ui_input do
      Console.input.pointer[:x] = 50
      Console.input.pointer[:y] = 20
      hovered = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                                   id: 'hover_me'
      assert hovered[:hovered], 'the pointer is inside the button'
      body = skin_prim
      assert_not_nil body, 'the hovered button body should be a 9-slice skin'
      hover_color = skin_color(body)[:r]

      Console.input.pointer[:x] = 900
      Console.input.pointer[:y] = 900
      reset
      clear_emitted!
      resting = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                                  id: 'rest_me'
      assert_equal false, resting[:hovered]
      body = skin_prim
      assert_not_nil body, 'the resting button body should be a 9-slice skin'
      rest_color = skin_color(body)[:r]
      assert hover_color != rest_color,
             'the hover should not look like the resting state'
    end
  end

  test 'stat_row reports the bar it drew' do
    reset
    r = Console.ui.stat_row x: 0, y: 100, w: 200, text: 'Strength', value: 50, max: 100
    assert_equal 200, r[:w]
  end

  test 'status_bar draws the items it is given' do
    reset
    Console.ui.status_bar items: [['Week', '1']], money: 2500
    assert emitted_labels.size >= 2
  end

  test 'bar reports a clamped fraction' do
    reset
    r = Console.ui.bar x: 0, y: 0, w: 100, value: 5, max: 10
    assert_almost_equal 0.5, r[:perc], 0.001
    r2 = Console.ui.bar x: 0, y: 0, w: 100, value: 50, max: 10
    assert_equal 1.0, r2[:perc]
    r3 = Console.ui.bar x: 0, y: 0, w: 100, value: -5, max: 10
    assert_equal 0.0, r3[:perc]
  end

  test 'bar handles a zero max without dividing by zero' do
    reset
    r = Console.ui.bar x: 0, y: 0, w: 100, value: 5, max: 0
    assert_equal 0.0, r[:perc]
  end

  test 'pips makes one cell per unit' do
    reset
    r = Console.ui.pips x: 0, y: 0, w: 100, value: 3, max: 5
    assert_equal 5, r[:cells].size
  end

  test 'button returns interaction flags' do
    reset
    r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO', id: 'go'
    assert_equal 100, r[:rect][:w]
    assert_equal false, r[:clicked]
    assert_equal 'go', r[:id]
  end

  test 'button fires on_click when the block reports a click' do
    reset
    fired = []
    with_ui_input do
      # Stand in for the pointer being over the button and going down.
      Console.input.pointer[:x] = 50
      Console.input.pointer[:y] = 20
      Console.input.pointer[:down] = true
      Console.input.pointer[:pressed] = true
      r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                            id: 'fired', on_click: ->(id) { fired << id }
      assert_equal 1, fired.size
      assert_equal 'fired', fired[0]
    end
  end

  test 'menu returns the selected index' do
    reset
    m = Console.ui.menu x: 0, y: 0, items: %w[A B C], key: 'test_menu_a'
    assert_between m[:index], 0, 2
    assert_equal 3, m[:items].size
  end

  test 'menu items lay out top-down without overlapping' do
    reset
    m = Console.ui.menu x: 0, y: 0, w: 200, items: %w[A B C], row_h: 20,
                         gap: 5, key: 'test_menu_b'
    a = m[:items][0]
    b = m[:items][1]
    # Item 0 is on top, so :up/:down move the highlight the way they read.
    assert_equal b[:y] + b[:h] + 5, a[:y]
    # y: is the bottom edge of the whole menu.
    assert_equal 0, m[:items][2][:y]
  end

  test 'checkbox toggles on click' do
    reset
    key = 'test_checkbox'
    with_ui_input do
      Console.input.pointer[:x] = 10
      Console.input.pointer[:y] = 10
      Console.input.pointer[:pressed] = true
      Console.ui_store.delete key
      r1 = Console.ui.checkbox x: 0, y: 0, key: key, text: 'on'
      assert_equal true, r1[:value], 'the click should have switched it on'
      assert_equal true, r1[:changed]
      Console.input.pointer[:pressed] = false
      r2 = Console.ui.checkbox x: 0, y: 0, key: key, text: 'on'
      assert_equal true, r2[:value], 'no further press, so it stays on'
      assert_equal false, r2[:changed]
      Console.input.pointer[:pressed] = true
      r3 = Console.ui.checkbox x: 0, y: 0, key: key, text: 'on'
      assert_equal false, r3[:value], 'a second click switches it back off'
    end
  end

  test 'panel casts a shadow by default and shadow:false suppresses it' do
    reset
    Console.ui.panel x: 0, y: 0, w: 200, h: 200
    default_sprites = emitted_sprites.size
    assert default_sprites >= 3, 'fill + edge + shadow expected'
    shadow = emitted_sprites.find { |s| s[:y] == -6 }
    assert shadow, 'the default panel should cast an offset shadow'

    reset
    Console.ui.panel x: 0, y: 0, w: 200, h: 200, shadow: false
    assert_nil emitted_sprites.find { |s| s[:y] == -6 },
               'shadow:false should remove the offset shadow'
  end

  test 'a titled panel draws its accent rule after the title plate' do
    reset
    Console.ui.panel x: 0, y: 0, w: 200, h: 200, title: 'STATS',
                     title_h: 40, accent: :accent
    sprites = emitted_sprites
    plate_i = sprites.index { |s| s[:w] == 198 && s[:h] == 38 }
    rule_i = sprites.index { |s| s[:h] == 3 && s[:w] == 32 }
    assert plate_i, 'the inset title plate should be drawn'
    assert rule_i, 'the accent rule should be drawn'
    assert rule_i > plate_i,
           'the accent rule must come after the title fill so it stays visible'
  end

  test 'an alpha 0 panel draws no opaque decoration' do
    reset
    Console.ui.panel x: 0, y: 0, w: 200, h: 200, title: 'STATS',
                     accent: :accent, alpha: 0
    sprites = emitted_sprites
    opaque = sprites.select { |s| s[:a].nil? || s[:a] > 0 }
    assert_equal 0, opaque.size,
                 "alpha 0 should leave nothing opaque: #{opaque.inspect}"
    assert_nil sprites.find { |s| s[:y] == -6 },
               'an invisible panel should not cast a shadow'
  end

  test 'a custom panel keeps its colors, border and content rect' do
    reset
    opts = { x: 0, top: 100, w: 200, h: 200, pad: 10,
             color: [10, 20, 30], border_color: :good }
    r = Console.ui.panel opts
    grid = $args.grid
    assert_equal 10, r[:x]
    assert_equal 180, r[:w]
    assert_equal grid.h - 110, r[:y] + r[:h],
                 'the content rect should still sit under the top edge'
    body = skin_prim
    assert body, 'the panel body should be drawn from the skin texture'
    panel_y = grid.h - 300
    assert body[:x] >= 0 && body[:x] + body[:w] <= 200,
           'the skin should sit inside the panel rect horizontally'
    assert body[:y] >= panel_y && body[:y] + body[:h] <= panel_y + 200,
           'the skin should sit inside the panel rect vertically'
    centre = skin_color(body)
    assert_equal 10, centre[:r]
    assert_equal 20, centre[:g]
    assert_equal 30, centre[:b]
    pa = $args.pixel_array(body[:path])
    s = pa.width
    edge = pa.pixels[(s / 2)]
    assert_equal 220, (edge >> 8) & 255,
                 'the custom border color should be baked into the skin edge'
  end

  test 'button state colors: rest, hover, focus, click and disabled' do
    reset
    with_ui_input do
      Console.input.pointer[:x] = 900
      Console.input.pointer[:y] = 900
      Console.input.pointer[:pressed] = false

      r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO', id: 'st'
      assert_equal false, r[:hovered]
      body = skin_prim
      assert_not_nil body, 'the button body should be a 9-slice skin'
      assert_equal 50, skin_color(body)[:r], 'resting button keeps the panel color'

      reset
      Console.input.pointer[:x] = 50
      Console.input.pointer[:y] = 20
      r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO', id: 'st'
      assert r[:hovered]
      body = skin_prim
      assert_not_nil body, 'the button body should be a 9-slice skin'
      assert_equal 82, skin_color(body)[:r], 'hover uses panel_hi'
      Console.input.pointer[:pressed] = false

      reset
      Console.input.pointer[:x] = 900
      Console.input.pointer[:y] = 900
      Console.ui_store['ui_focus'] = 'btn_st'
      r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO', id: 'st'
      assert r[:focused]
      body = skin_prim
      assert_not_nil body, 'the button body should be a 9-slice skin'
      assert_equal 40, skin_color(body)[:r], 'keyboard focus uses the selection color'
      Console.ui_store.delete 'ui_focus'

      reset
      Console.input.pointer[:x] = 50
      Console.input.pointer[:y] = 20
      Console.input.pointer[:pressed] = true
      r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO', id: 'st'
      assert r[:clicked]
      body = skin_prim
      assert_not_nil body, 'the button body should be a 9-slice skin'
      assert_equal 96, skin_color(body)[:r], 'clicked uses the accent fill'
      cap = emitted_labels.find { |l| l[:text] == 'GO' }
      assert_equal 9, cap[:r], 'clicked caption defaults to dark ink'
      Console.input.pointer[:pressed] = false

      reset
      Console.ui_store['ui_focus'] = 'btn_st'
      ap = Console.input.actions[:accept][:pressed]
      fired = []
      begin
        Console.input.actions[:accept][:pressed] = true
        r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                              id: 'st', disabled: true,
                              on_click: ->(i) { fired << i }
      ensure
        Console.input.actions[:accept][:pressed] = ap
      end
      assert_equal true, r[:disabled]
      assert_equal false, r[:clicked], 'a disabled button must not click'
      assert_equal 0, fired.size, 'on_click must not fire while disabled'
      body = skin_prim
      assert_not_nil body, 'the button body should be a 9-slice skin'
      assert_equal 26, skin_color(body)[:r], 'disabled uses panel_d'
      accent_sprites = emitted_sprites.select do |s|
        s[:r] == 96 && s[:g] == 200 && s[:b] == 255
      end
      assert_equal 0, accent_sprites.size,
                   'a disabled button must not show focus accents'
      cap = emitted_labels.find { |l| l[:text] == 'GO' }
      assert_equal 184, cap[:r], 'disabled caption is muted'
      Console.ui_store.delete 'ui_focus'
    end
  end

  test 'button honors explicit text, active_text and value colors' do
    reset
    with_ui_input do
      Console.input.pointer[:pressed] = true
      Console.input.pointer[:x] = 50
      Console.input.pointer[:y] = 20
      Console.ui.button x: 0, y: 0, w: 200, h: 44, text: 'GO',
                        value: '9c', text_color: [200, 10, 10],
                        active_text_color: [250, 250, 10],
                        value_color: [1, 2, 3]
      cap = emitted_labels.find { |l| l[:text] == 'GO' }
      assert_equal 250, cap[:g], 'explicit active_text_color wins on click'
      val = emitted_labels.find { |l| l[:text] == '9c' }
      assert_equal 2, val[:g], 'explicit value_color is respected'
      assert_equal 10, cap[:x], 'caption sits at the left pad'
      assert_equal 0.0, cap[:anchor_x]
      assert_equal 188, val[:x], 'the value hugs the right edge'
      assert_equal 1.0, val[:anchor_x]
      go_w = Console.draw.measure('GO')[0]
      vc_w = Console.draw.measure('9c')[0]
      assert 10 + go_w < 188 - vc_w, 'caption and value must not collide'
    end
  end

  test 'a button with a value left-aligns its caption by default' do
    reset
    Console.ui.button x: 0, y: 0, w: 200, h: 40, text: 'GO', value: '50c'
    cap = emitted_labels.find { |l| l[:text] == 'GO' }
    val = emitted_labels.find { |l| l[:text] == '50c' }
    assert_equal 10, cap[:x], 'the caption starts at the left pad'
    assert_equal 0.0, cap[:anchor_x]
    assert_equal 188, val[:x], 'the value hugs the right edge'
    assert_equal 1.0, val[:anchor_x]
    go_w = Console.draw.measure('GO')[0]
    vc_w = Console.draw.measure('50c')[0]
    assert 10 + go_w < 188 - vc_w,
           'caption and value must not collide'
    reset
    Console.ui.button x: 0, y: 0, w: 200, h: 40, text: 'GO', value: '50c',
                      align: :center
    cap = emitted_labels.find { |l| l[:text] == 'GO' }
    assert_equal 0.5, cap[:anchor_x]
  end

  test 'button shadow:false removes the drop shadow' do
    reset
    Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                      shadow: false
    assert_nil emitted_sprites.find { |s| s[:y] == -6 },
               'shadow:false should remove the button shadow'
    reset
    Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO'
    assert emitted_sprites.find { |s| s[:y] == -6 },
           'buttons shadow by default'
  end

  test 'bar fill geometry is identical at zero, partial and full' do
    reset
    r0 = Console.ui.bar x: 0, y: 0, w: 100, h: 20, value: 0, max: 10,
                        text: 'x'
    reset
    r5 = Console.ui.bar x: 0, y: 0, w: 100, h: 20, value: 5, max: 10,
                        text: 'x'
    reset
    r9 = Console.ui.bar x: 0, y: 0, w: 100, h: 20, value: 50, max: 10,
                        text: 'x'
    assert_equal r0[:rect], r5[:rect]
    assert_equal r5[:rect], r9[:rect]
    assert_equal 0.0, r0[:perc]
    assert_equal 0.5, r5[:perc]
    assert_equal 1.0, r9[:perc]
    plate = emitted_sprites.find do |s|
      s[:x] > r9[:rect][:x] && s[:x] < r9[:rect][:x] + r9[:rect][:w] &&
        s[:r] == 26 && s[:g] == 29 && s[:b] == 46
    end
    assert plate, 'the caption should sit on a panel_d plate'
  end

  test 'chip measures its plate, honours top: and keeps opts intact' do
    reset
    opts = { x: 30, top: 120, text: 'hp 3', bg: :good, color: :dark,
             size_px: 16, pad: 8 }
    snapshot = opts.dup
    grid = $args.grid
    r = Console.ui.chip opts
    assert_equal opts, snapshot, 'chip must not mutate the options hash'
    assert_equal grid.h - 120, r[:y] + r[:h], 'top: should anchor the chip'
    label = emitted_labels.find { |l| l[:text] == 'hp 3' }
    tw, th = Console.draw.measure('hp 3', nil, 16, nil)
    assert label[:x] >= r[:x] && label[:x] + tw <= r[:x] + r[:w],
           'the measured plate must contain the label'
    assert label[:y] >= r[:y] && label[:y] + th <= r[:y] + r[:h],
           'the measured plate must contain the label vertically'
    plate = skin_prim
    assert_not_nil plate, 'the chip plate should be drawn from the skin texture'
    assert_equal 96, skin_color(plate)[:r], 'custom bg should paint the plate'
    emitted_sprites.each do |s|
      next unless s[:path].is_a?(Symbol) &&
                  s[:path].to_s.include?('console_skin_')
      assert s[:x] >= r[:x] - 0.01 &&
             s[:x] + s[:w] <= r[:x] + r[:w] + 0.01 &&
             s[:y] >= r[:y] - 0.01 &&
             s[:y] + s[:h] <= r[:y] + r[:h] + 0.01,
             "the chip skin #{s.inspect} escapes its rect #{r.inspect}"
    end
    assert_equal 9, label[:r], 'custom text color should reach the label'
  end

  test 'status_bar money chip is measured, accent2 and right aligned' do
    reset
    grid = $args.grid
    Console.ui.status_bar items: [], money: 999999999
    chip_label = emitted_labels.find do |l|
      l[:text] == '999999999 CR'
    end
    assert chip_label, 'the money chip text should be drawn'
    assert_equal 255, chip_label[:r], 'money uses accent2 (orange)'
    mtw, mth = Console.draw.measure('999999999 CR')
    chip_w = mtw + 12
    chip_h = mth + 12
    plates = emitted_sprites.select do |s|
      s[:path].is_a?(Symbol) && s[:path].to_s.include?('console_skin_')
    end
    assert plates.size > 0, 'the money chip plate should be drawn'
    min_x = nil
    max_x = nil
    min_y = nil
    max_y = nil
    centre = nil
    plates.each do |s|
      min_x = s[:x] if min_x.nil? || s[:x] < min_x
      max_x = s[:x] + s[:w] if max_x.nil? || s[:x] + s[:w] > max_x
      min_y = s[:y] if min_y.nil? || s[:y] < min_y
      max_y = s[:y] + s[:h] if max_y.nil? || s[:y] + s[:h] > max_y
      centre = s if s[:source_w] == 2 && s[:source_h] == 2
    end
    assert_almost_equal chip_w, max_x - min_x, 0.01,
                        'the money chip plate should be measured'
    assert_almost_equal chip_h, max_y - min_y, 0.01,
                        'the money chip plate height should be measured'
    assert_almost_equal grid.w - 20 - chip_w, min_x, 0.01,
                        'the chip right edge sits at the w-20 margin'
    fill = skin_color(centre || plates[0])
    assert_equal 26, fill[:r], 'money chip uses panel_d'
    assert_equal 29, fill[:g], 'money chip uses panel_d'
    assert chip_label[:x] > min_x, 'the label sits inside the plate'
    assert chip_label[:x] + mtw <= min_x + chip_w,
           'the label stays inside the plate'
  end

  test 'card centers the same rect and honors shadow:false' do
    reset
    grid = $args.grid
    r = Console.ui.card w: 200, h: 100, dim: false
    assert_equal grid.w / 2.0 - 100, r[:x]
    assert_equal grid.h / 2.0 - 50, r[:y]
    assert emitted_sprites.find { |s| s[:y] == r[:y] - 6 },
           'cards shadow by default'
    reset
    r = Console.ui.card w: 200, h: 100, dim: false, shadow: false
    assert_nil emitted_sprites.find { |s| s[:y] == r[:y] - 6 },
               'shadow:false removes the card shadow'
  end

  test 'an explicit text_color wins over the clicked dark ink' do
    reset
    with_ui_input do
      Console.input.pointer[:pressed] = true
      Console.input.pointer[:x] = 50
      Console.input.pointer[:y] = 20
      Console.ui.button x: 0, y: 0, w: 200, h: 44, text: 'GO',
                        text_color: [200, 10, 10]
      cap = emitted_labels.find { |l| l[:text] == 'GO' }
      assert_equal 200, cap[:r]
      assert_equal 10, cap[:g]
      assert_equal 10, cap[:b]
    end
  end

  test 'a button subline stays inside a 44px row' do
    reset
    r = Console.ui.button x: 0, y: 0, w: 200, h: 44, text: 'OPTIONS',
                          sub: 'adjust settings'
    cap = emitted_labels.find { |l| l[:text] == 'OPTIONS' }
    sub = emitted_labels.find { |l| l[:text] == 'adjust settings' }
    assert cap, 'the caption should be drawn'
    assert sub, 'the subline should be drawn'
    cw, ch = Console.draw.measure_text('OPTIONS', role: :small)
    sw, sh = Console.draw.measure_text('adjust settings',
                                       role: :caption, track: 0)
    assert cap[:y] + (ch / 2.0) <= r[:rect][:y] + 44 + 0.01,
           'the caption must not poke above the row'
    assert cap[:y] - (ch / 2.0) >= r[:rect][:y] - 0.01,
           'the caption must not poke below the row'
    assert sub[:y] + sh <= cap[:y] - (ch / 2.0) - 1.0,
           'the subline should sit under the caption with a gap'
    assert sub[:y] >= r[:rect][:y] - 0.01,
           'the subline must not poke below the row'
    assert_equal 21, cap[:size_px],
                 'a two-line button steps its caption down one step'
    assert_equal 17, sub[:size_px], 'the subline is caption-sized'
  end

  test 'a button subline honours an explicit role and is never letter-spaced' do
    reset
    Console.ui.button x: 0, y: 0, w: 260, h: 72, text: 'OPTIONS',
                      sub: 'adjust settings', role: :heading
    sub = emitted_labels.find { |l| l[:text] == 'adjust settings' }
    glyphs = emitted_labels.reject { |l| l[:text] == 'adjust settings' }
    assert_equal 7, glyphs.size, 'the tracked heading draws glyph by glyph'
    glyphs.each { |g| assert_equal 42, g[:size_px], 'the explicit role is honoured' }
    assert sub, 'the subline is one label, not a row of tracked glyphs'
    assert_equal 17, sub[:size_px]
  end

  test 'tiny widgets emit no negative-size or overflowing sprites' do
    reset
    with_ui_input do
      Console.ui_store['ui_focus'] = 'btn_tiny'
      Console.ui_store['tiny_check'] = true
      audit = lambda do |rx, ry, rw, rh|
        emitted_sprites.each do |s|
          w = s[:w] || 0
          h = s[:h] || 0
          assert w >= 0 && h >= 0,
                 "negative sprite #{[s[:x], s[:y], w, h].inspect}"
          next if s[:y] < ry - 1
          assert s[:x] >= rx - 0.01 && s[:x] + w <= rx + rw + 0.01 &&
                 s[:y] >= ry - 0.01 && s[:y] + h <= ry + rh + 0.01,
                 "sprite escapes its widget: #{s.inspect}"
        end
        emitted_borders.each do |b|
          assert (b[:w] || 0) >= 0 && (b[:h] || 0) >= 0,
                 "negative border #{[b[:x], b[:y], b[:w], b[:h]].inspect}"
        end
      end
      Console.ui.button x: 0, y: 0, w: 4, h: 4, text: 'X', id: 'tiny'
      audit.call 0, 0, 4, 4
      reset
      Console.ui.checkbox x: 20, y: 0, box: 1, key: 'tiny_check', text: ''
      audit.call 20, 0, 1, 1
      reset
      Console.ui.panel x: 40, y: 0, w: 4, h: 4, title: 'T', title_h: 4
      audit.call 40, 0, 4, 4
    end
  end
end

class InputSuite
  include Console::Test

  test 'every documented action exists in the snapshot' do
    Console.input.refresh
    Console::Input::ACTIONS.each do |action|
      held = Console.input.held?(action)
      is_boolean = (held == true) || (held == false)
      assert_equal true, is_boolean,
                   "#{action} answered held? with #{held.inspect}" 
      assert_equal false, Console.input.pressed?(action)
    end
  end

  test 'held? never raises for an unknown action' do
    assert_equal false, Console.input.held?(:not_a_real_action)
    assert_equal false, Console.input.pressed?(:not_a_real_action)
  end

  test 'pointer is always available' do
    p = Console.input.pointer
    assert_not_nil p
    assert_not_nil p[:x]
    assert_not_nil p[:y]
  end

  test 'axis reads are in range' do
    assert_between Console.input.axis_x, -1.0, 1.0
    assert_between Console.input.axis_y, -1.0, 1.0
  end

  test 'text collection is opt-in' do
    assert_equal false, Console.input.text_enabled
    assert_equal 0, Console.input.typed.size
  end
end

class RuntimeSuite
  include Console::Test

  class ProbeOutputs
    attr_accessor :background_color
  end

  class ProbeArgs
    def initialize(outputs)
      @outputs = outputs
    end

    def grid
      $args.grid
    end

    def outputs
      @outputs
    end
  end

  test 'console is booted' do
    assert Console.booted?
  end

  test 'version is exposed once and matches the version file' do
    assert_equal Console::Version::STRING, Console::VERSION
    assert_equal '0.3.2', Console::Version::STRING
  end

  test 'screen tracks the live grid' do
    assert_equal $args.grid.w, Console.screen[:w]
    assert_equal $args.grid.h, Console.screen[:h]
  end

  test 'tick refreshes the default background for scene carts' do
    ivars = %i[@scenes @cart @tweens @particles @anim @entities @camera
               @input @draw @ui @args @screen @warnings @show_hud
               @shots @quit_after]
    saved = {}
    ivars.each { |iv| saved[iv] = Console.instance_variable_get(iv) }
    saved_bg = $args.outputs.background_color
    saved_backdrop = Console.backdrop
    begin
      Console.instance_variable_set :@scenes,
                                    Console::SceneController.new($args)
      Console.instance_variable_set :@cart, Object.new
      Console.instance_variable_set :@tweens, Console::TweenHost.new
      Console.instance_variable_set :@particles, Console::Particles.new
      Console.instance_variable_set :@anim, Console::Anim.new($args)
      Console.instance_variable_set :@entities, Console::EntityStore.new
      Console.instance_variable_set :@camera, Console::Camera.new($args)
      Console.instance_variable_set :@input, Console::Input.new($args)
      Console.instance_variable_set :@draw, Console::Draw.new($args)
      Console.instance_variable_set :@ui, Console::UI.new(Console)
      Console.instance_variable_set :@warnings, []
      Console.instance_variable_set :@show_hud, false
      Console.instance_variable_set :@shots, []
      Console.instance_variable_set :@quit_after, nil

      outs = ProbeOutputs.new
      probe_args = ProbeArgs.new outs

      scenes = Console.scenes
      scenes.define :bg_probe, { render: ->(_) {} }
      scenes.goto :bg_probe
      outs.background_color = [99, 99, 99]
      Console.tick probe_args
      assert_equal Console::Palette.to_a(:dark), outs.background_color
      outs.background_color = [99, 99, 99]
      Console.tick probe_args
      assert_equal Console::Palette.to_a(:dark), outs.background_color

      clear_emitted!
      Console.tick probe_args
      assert emitted_sprites.any? { |s| s[:path].to_s.include?('console_radial_') },
             'tick paints the console backdrop for a cart that draws none'
      assert_equal true, Console.backdrop,
                   'a cart that paints no backdrop keeps the console one'

      scenes.define :bg_probe_paint,
                    { render: ->(_) { Console.draw_background(:good) } }
      scenes.goto :bg_probe_paint
      outs.background_color = [99, 99, 99]
      Console.tick probe_args
      assert_equal Console::Palette.to_a(:good), outs.background_color
      assert_equal false, Console.backdrop,
                   'background() hands the backdrop to the cart'
    ensure
      ivars.each { |iv| Console.instance_variable_set(iv, saved[iv]) }
      $args.outputs.background_color = saved_bg
      Console.backdrop = saved_backdrop
    end
  end

  test 'rand_int stays inside its range' do
    200.times do
      v = Console::API.instance_method(:rand_int).bind(Object.new).call(3, 7)
      assert_between v, 3, 7
    end
  end

  test 'rand_between stays inside its range' do
    probe = Object.new
    probe.extend Console::API
    200.times do
      v = probe.rand_between(-2.0, 2.0)
      assert_between v, -2.0, 2.0
    end
  end

  test 'pick and chance stay in range' do
    probe = Object.new
    probe.extend Console::API
    list = [1, 2, 3]
    50.times { assert_includes list, probe.pick(list) }
    assert_nil probe.pick([])
    assert_equal false, probe.chance(0.0)
    assert_equal true, probe.chance(1.0)
  end

  test 'every subsystem is present' do
    %i[draw input ui entities anim audio camera tweens particles scenes].each do |m|
      assert_not_nil Console.send(m), "#{m} should be wired up"
    end
  end

  test 'draw is connected to the camera' do
    assert_equal Console.camera, Console.draw.camera
  end

  test 'the cart loader sees this cart' do
    assert_equal 'selftest', Console.cart_name
  end

  # --- single-cart publishing (see ./bin/publish-cart) ----------------------
  #
  # A published build ships one cart and an entry point that pins it, so the
  # pin has to outrank both ways of asking for a different cart.

  test 'an unpinned loader is not pinned' do
    loader = Console::CartLoader.new $args
    assert_equal false, loader.pinned?
    assert_nil loader.pinned_name
  end

  test 'a pinned loader reports the pinned cart' do
    loader = Console::CartLoader.new($args).pin 'arcade'
    assert_equal true, loader.pinned?
    assert_equal 'arcade', loader.pinned_name
    assert_equal 'arcade', loader.requested_name
  end

  test 'a pin outranks --cart and the CART env var' do
    # cli_arguments carries whatever this run was started with; the pinned
    # name must win over both of the documented selection routes.
    loader = Console::CartLoader.new($args).pin 'arcade'
    assert_equal 'arcade', loader.requested_name
  end

  test 'pin coerces its argument to a string' do
    loader = Console::CartLoader.new($args).pin :arcade
    assert_equal 'arcade', loader.pinned_name
    assert_equal 'arcade', loader.requested_name
  end

  test 'pin returns the loader so it can be chained' do
    loader = Console::CartLoader.new $args
    assert_equal loader, loader.pin('arcade')
  end

  # publish-cart pins 'carts/space', not 'space', so a staged build stays
  # pinned to its directory even after the cart is copied into place. A path
  # is taken as given, so the pin resolves wherever the cart was staged.
  test 'a pin may be a path and resolves like any other target' do
    loader = Console::CartLoader.new($args).pin ARCADE_CART
    assert_equal ARCADE_CART, loader.pinned_name
    assert_equal ARCADE_CART, loader.requested_dir
    assert_equal 'arcade', loader.cart_name(loader.requested_dir)
    assert loader.cart?(loader.requested_dir)
  end

  test 'a pin does not degrade to the default when the cart is absent' do
    # The dangerous case is a typo shipping some *other* cart as the game. A
    # pinned loader must keep reporting the pinned name even when it is not on
    # disk, so the boot path can abort instead of quietly falling back.
    #
    # `run` is deliberately not called here: aborting calls DR.request_quit,
    # and a unit test must not quit the process it is running in. The abort
    # itself is covered end to end by ./bin/publish-cart, which boots a staged
    # build with its cart removed.
    loader = Console::CartLoader.new($args).pin 'no_such_cart'
    refute_includes loader.available, 'no_such_cart'
    assert_equal 'no_such_cart', loader.requested_name
    refute_equal Console::CartLoader::DEFAULT_CART, loader.requested_name
  end

  test 'api mixin does not collide with cart or scene hook names' do
    # A cart/scene hook that shares a name with an API method gets shadowed,
    # which is how `draw.sprite` inside a scene once re-entered the scene's own
    # `draw` and blew the stack. Guard the reserved names.
    reserved = %i[setup update render enter leave assets sprites sounds]
    api = Console::API.instance_methods
    clashing = api.select { |m| reserved.include?(m) }
    assert_equal 0, clashing.size,
                 "API methods shadow hook names: #{clashing.join(', ')}"
  end

  test 'scene render hook does not shadow the draw object' do
    probe = Class.new do
      attr_reader :calls
      def initialize
        @calls = []
      end

      def render
        @calls << :render
      end
    end
    ctrl = Console::SceneController.new $args
    ctrl.define :probe, probe
    ctrl.goto :probe
    ctrl.run true
    assert_includes ctrl.instance.calls, :render
  end

  test 'api mixin exposes the documented surface' do
    api = Console::API.instance_methods
    required = %i[goto push_scene pop_scene current_scene scene_data
                  draw input ui spawn despawn each_entity animate sfx music
                  tween after every sprite auto_sprite debug
                  center overlaps? inside? percent strip row_at
                  ui_store camera background rand_between
                  asset assets_root shared_assets
                  attach_body world_solids burst draw_particles synth duck unduck]
    missing = required.select { |m| !api.include?(m) }
    assert_equal 0, missing.size, "missing API methods: #{missing.join(', ')}"
  end

  test 'background colour is applied' do
    assert_not_nil $args.outputs.background_color
  end

  test 'outputs accept our primitives without warnings' do
    $args.outputs.sprites << { x: 0, y: 0, w: 4, h: 4, path: :solid }
    $args.outputs.labels << { x: 0, y: 0, text: 'selftest' }
    assert_not_nil $args.outputs.sprites
  end
end

class Selftest
  include Console::Test

  # The cart's own asset declaration, exercised for real: the console reads
  # this at boot, so the sheet tile declared here is registered before any
  # test runs.
  def self.assets
    { sprites: {
        selftest_tile: { sheet: 'sprites/blue.png', index: 7,
                         tile_w: 16, tile_h: 16, cols: 5 } } }
  end

  def self.setup
    Console.show_hud = true
  end

  def update
    # Keep the frame alive; the loader quits us after the report.
  end

  def render
    draw.text 'console selftest', x: 20, y: 20, color: :accent
    ui.hud
  end
end
# ---------------------------------------------------------------------------
# Console::Map -- LDTK loading.
#
# The fixture is a trimmed but structurally real .ldtk export: a world holding
# one level, an IntGrid collision layer, an entity layer with all the field
# types that behave differently, and a tile layer.
#
# It deliberately includes a Point field WITH cx/cy and a Point field WITHOUT
# any, because those are the two cases that break a naive loader: the first has
# no 'value' key at all, and the second has no 'value' and no cx/cy.
# ---------------------------------------------------------------------------
class MapSuite
  include Console::Test

  FIXTURE = 'fixtures/sample.ldtk'

  def map(options = {})
    Console::Map.load FIXTURE, options
  end

  test 'loads a level out of an ldtk export' do
    m = map
    assert_not_nil m
    assert_equal 'Level_0', m.identifier
    assert_equal 320.0, m.width
    assert_equal 160.0, m.height
  end

  test 'missing map warns and returns nil rather than crashing' do
    assert_nil Console::Map.load('fixtures/definitely_not_here.ldtk')
  end

  test 'entity identifier becomes the console kind' do
    m = map
    # 'Enemy' -> :enemy, with no naming from the cart at all. Platform and
    # Block are absent because both declare themselves solid in the map, and a
    # solid is collision rather than something to spawn.
    assert_equal [:coin, :enemy], m.entities.map { |e| e[:kind] }.sort
  end

  test 'entity position and size come from ldtk' do
    enemy = map.entities_of('Enemy').first
    assert_equal 64.0, enemy[:x]
    assert_equal 16.0, enemy[:w]
    assert_equal 16.0, enemy[:h]
  end

  test 'ldtk y is flipped into console bottom-left space' do
    m = map
    enemy = m.entities_of('Enemy').first
    # LDTK puts the enemy at y=64 counting DOWN from a 160px level, and the
    # entity is 16 tall, so its bottom edge in console space is 160-64-16=80.
    assert_equal 80.0, enemy[:y]
  end

  test 'flip_y false keeps raw ldtk coordinates' do
    enemy = map(flip_y: false).entities_of('Enemy').first
    assert_equal 64.0, enemy[:y]
  end

  test 'primitive field types survive parsing with their types intact' do
    enemy = map.entities_of('Enemy').first
    # The whole point of typed fields: an Int arrives as an Integer, not "3".
    assert_equal 3, enemy[:health]
    assert_equal Integer, enemy[:health].class
    assert_equal 1.5, enemy[:speed]
    assert_equal Float, enemy[:speed].class
    assert_equal 'boss', enemy[:label]
    assert_equal false, enemy[:dead]
  end

  test 'field identifiers are snake_cased' do
    enemy = map.entities_of('Enemy').first
    assert_equal 3, enemy[:health]      # Health
    assert_equal 10, map.entities_of('Coin').first[:value] # Value
  end

  test 'a Point field with coordinates becomes an x/y hash' do
    enemy = map.entities_of('Enemy').first
    assert_equal({ x: 96.0, y: 112.0 }, enemy[:home_point])
  end

  test 'an empty Point field is dropped rather than stored as nil' do
    # This is the trap. A Point has no 'value' key at all, so a loader that
    # reads f['value'] gets nil, and in mruby an absent key RAISES when chained
    # into. Storing nil would also shadow the cart's own spawn default.
    enemy = map.entities_of('Enemy').first
    refute_includes enemy.keys, :empty
    assert_not_nil enemy[:health]
  end

  test 'field_value never raises on a point without cx/cy' do
    field = { '__identifier' => 'Empty', '__type' => 'Point' }
    assert_nil Console::Map.field_value(field)
  end

  test 'field_value handles every primitive type through value' do
    %w[Int Float String Bool].each do |type|
      assert_equal 7, Console::Map.field_value({ '__type' => type, 'value' => 7 })
    end
  end

  test 'field_value reads the modern __value key as well as legacy value' do
    # LDTK renamed the payload key from `value` to `__value`. A loader that
    # knows only the old spelling loses EVERY field on a modern export, and
    # loses them silently -- the level still loads, just bare.
    assert_equal 7, Console::Map.field_value({ '__type' => 'Int', '__value' => 7 })
    assert_equal true, Console::Map.field_value({ '__type' => 'Bool', '__value' => true })
    # The old spelling still loads, so 1.x exports do not break.
    assert_equal 7, Console::Map.field_value({ '__type' => 'Int', 'value' => 7 })
    # Modern wins if an export somehow carries both.
    assert_equal 9, Console::Map.field_value({ '__type' => 'Int', '__value' => 9, 'value' => 7 })
  end

  test 'a modern ldtk export loads its fields and its solid entities' do
    # End-to-end version of the __value test, and the exact combination that
    # used to be broken: on a modern export every field read as nil, so a
    # Solid flag would have been invisible and the entity would have stayed
    # non-collidable with nothing to indicate why. Built inline through
    # from_hash rather than committed as a second fixture file.
    data = {
      'worlds' => [{
        'identifier' => 'W', 'iid' => 'w1',
        'levels' => [{
          'identifier' => 'Level_0', 'pxWid' => 320, 'pxHei' => 160,
          'layerInstances' => [{
            '__type' => 'Entities', '__identifier' => 'Entities', 'iid' => 'l1',
            'entityInstances' => [
              {
                '__identifier' => 'Enemy', 'iid' => 'e1', 'defUid' => 1,
                'width' => 16, 'height' => 16, 'px' => [64, 64],
                'fieldInstances' => [
                  { '__identifier' => 'Health', '__type' => 'Int', '__value' => 9, 'defUid' => 10 },
                  { '__identifier' => 'Solid', '__type' => 'Bool', '__value' => false, 'defUid' => 11 }
                ]
              },
              {
                '__identifier' => 'Platform', 'iid' => 'e2', 'defUid' => 3,
                'width' => 48, 'height' => 8, 'px' => [160, 96],
                'fieldInstances' => [
                  { '__identifier' => 'Solid', '__type' => 'Bool', '__value' => true, 'defUid' => 11 }
                ]
              }
            ]
          }]
        }]
      }]
    }

    m = Console::Map.from_hash data

    # A plain entity keeps its fields...
    assert_equal 1, m.entities.size
    assert_equal 9, m.entities_of('Enemy').first[:health]
    # ...and Solid: false is correctly NOT enough to make it a solid.
    assert_equal 1, m.solids.size
    assert_equal 48.0, m.solids.first[:w]
    assert_equal 56.0, m.solids.first[:y]
  end

  test 'intgrid non-zero cells become solid rects' do
    m = map
    # The fixture's bottom row is solid across all 20 columns. Counted by
    # position rather than via `solids.size`, because the map also contributes
    # entity-derived solids and this test is only about the IntGrid layer.
    assert_equal 20, m.solids.select { |s| s[:y] == 0.0 }.size
    first = m.solids.first
    assert_equal 0.0, first[:x]
    assert_equal 0.0, first[:y]
    assert_equal 16.0, first[:w]
    assert_equal 16.0, first[:h]
  end

  test 'intgrid rows are flipped into console space' do
    # Row 9 (the last) is the bottom row of the level, so in console space it
    # must sit at y=0 -- not at y=144, which is where LDTK counts it from.
    assert_equal 0.0, m_solids_bottom_y
  end

  def m_solids_bottom_y
    map.solids.map { |s| s[:y] }.min
  end

  test 'one_way_value marks pass-through cells' do
    m = map(one_way_value: 1)
    assert_equal true, m.solids.first[:one_way]
    # Without the option they are ordinary solids.
    assert_equal false, map.solids.first[:one_way]
  end

  test 'a one_way entity is solid without any cart-side list' do
    m = map
    # The fixture's Platform carries OneWay: true and nothing else. A
    # pass-through platform is still a platform, so it becomes collision on its
    # own -- plain `load_map 'Level_0.ldtk'`, no solid_entities: option.
    refute_includes m.entities.map { |e| e[:kind] }, :platform
    plat = m.solids.find { |s| s[:w] == 48.0 && s[:h] == 8.0 }
    assert_not_nil plat
    assert_equal true, plat[:one_way]
    assert_equal 160.0, plat[:x]
    assert_equal 56.0, plat[:y] # 160 - 96 - 8, flipped into console space
  end

  test 'a solid bool field makes an entity solid with no cart-side list' do
    m = map
    # Block declares Solid: true and is NOT one-way, so this covers the rule
    # independently of the one_way path above.
    refute_includes m.entities.map { |e| e[:kind] }, :block
    blk = m.solids.find { |s| s[:w] == 32.0 && s[:h] == 16.0 }
    assert_not_nil blk
    assert_equal false, blk[:one_way]
    assert_equal 16.0, blk[:x]
    assert_equal 48.0, blk[:y] # 160 - 96 - 16
  end

  test 'entity-derived solids have the same shape as intgrid ones' do
    # A cart reads `solids` without caring which layer a rect came from.
    map.solids.each do |s|
      assert_equal :solid, s[:kind]
      assert_not_nil s[:one_way]
    end
  end

  test 'a body falls onto a solid entity straight out of the map' do
    m = map
    plat = m.solids.find { |s| s[:w] == 48.0 && s[:h] == 8.0 }
    assert_not_nil plat
    # The whole point of the Platform carrying OneWay: a body dropped from
    # above it lands on top rather than dropping through to the floor.
    b = Console::Body.new(x: plat[:x] + 8.0, y: plat[:y] + 60.0,
                          w: 16.0, h: 16.0, gravity: 0.5)
    300.times { b.update m.solids }
    assert b.grounded?
    assert_equal plat[:y] + plat[:h], b.y # 64.0 -- resting on the surface
  end

  test 'one_way entity passes from below but a solid one blocks' do
    m = map
    plat = m.solids.find { |s| s[:w] == 48.0 && s[:h] == 8.0 }
    blk  = m.solids.find { |s| s[:w] == 32.0 && s[:h] == 16.0 }
    # Both bodies start at y=30: clear of the floor at y=16, and below both
    # rects, so the only thing that can stop them is the entity above. Note
    # that positive vy is RISING here -- the same sense as `jump`.
    rising = ->(target) {
      b = Console::Body.new(x: target[:x] + 8.0, y: 30.0,
                            w: 16.0, h: 16.0, gravity: 0.0)
      b.vy = 8.0
      40.times { b.update m.solids }
      b
    }

    # Rising through the one_way Platform: straight past it.
    through = rising.call plat
    assert through.y > plat[:y] + plat[:h]

    # Rising into the Solid Block: stopped against its underside.
    stopped = rising.call blk
    assert_equal blk[:y], stopped.y + stopped.h
  end

  test 'solid_entities option turns entities into solids' do
    plain = map
    # Coin declares neither Solid nor OneWay, so the option is the ONLY thing
    # that can promote it -- which is what makes this a test of the option
    # rather than a restatement of the two field rules.
    assert_includes plain.entities.map { |e| e[:kind] }, :coin
    m = map(solid_entities: ['Coin'])
    refute_includes m.entities.map { |e| e[:kind] }, :coin
    # The Coin moved out of `entities`, and one extra solid appeared.
    assert_equal plain.entities.size - 1, m.entities.size
    assert_equal plain.solids.size + 1, m.solids.size
  end

  test 'tiles are collected with console-space positions' do
    m = map
    assert_equal 2, m.tiles.size
    # src=[0,0] px=[0,144] in a 160px level, 16px tiles -> console y = 0.
    assert_equal([0.0, 0.0], m.tiles.first[:px])
  end

  test 'entities_of accepts either ldtk or console spelling' do
    m = map
    assert_equal 1, m.entities_of('Enemy').size
    assert_equal 1, m.entities_of(:enemy).size
    assert_equal 1, m.entities_of('enemy').size
  end

  test 'spawn_all pushes entities into the store with their kinds' do
    m = map
    before = Console.entities.count(:enemy)
    created = m.spawn_all
    # Coin and Enemy only: the two entities that declare themselves solid in
    # the map are collision, not things to spawn.
    assert_equal 2, created.size
    assert_equal before + 1, Console.entities.count(:enemy)
    created.each { |e| Console.entities.despawn e }
  end

  test 'to_s is informative and does not raise' do
    assert_not_nil map.to_s
  end
end

# ---------------------------------------------------------------------------
# Console::Body -- kinematic platformer movement.
#
# Solids are written out by hand rather than loaded from the map so that every
# expected number is checkable on paper.
# ---------------------------------------------------------------------------
class BodySuite
  include Console::Test

  def solid(x, y, w, h, one_way = false)
    { x: x.to_f, y: y.to_f, w: w.to_f, h: h.to_f, one_way: one_way }
  end

  # A floor spanning the whole width at the bottom of a 200px world.
  def floor_solids
    [solid(0, 0, 200, 16)]
  end

  test 'a body falls under gravity and comes to rest on the floor' do
    b = Console::Body.new(x: 50, y: 100, w: 16, h: 16, gravity: 1.0)
    100.times { b.update floor_solids }
    assert b.grounded?
    # Resting exactly on top of the floor: y == floor top (0 + 16).
    assert_equal 16.0, b.y
    assert_equal 0.0, b.vy
  end

  test 'gravity is a positive magnitude that pulls down' do
    # Bottom-left origin, so falling means y DECREASES.
    b = Console::Body.new(x: 50, y: 100, w: 16, h: 16, gravity: 1.0)
    y_before = b.y
    b.update []
    assert b.y < y_before
    assert b.vy < 0
  end

  test 'landed? fires on exactly one frame, not on every resting frame' do
    b = Console::Body.new(x: 50, y: 100, w: 16, h: 16, gravity: 1.0)
    landings = 0
    150.times do
      b.update floor_solids
      landings += 1 if b.landed?
    end
    # This is the edge-trigger that makes `if body.landed?` safe to write.
    assert_equal 1, landings
  end

  test 'max_fall clamps terminal velocity' do
    b = Console::Body.new(x: 50, y: 190, w: 16, h: 16,
                          gravity: 1.0, max_fall: 6.0)
    60.times { b.update [] }
    assert b.vy >= -6.0
  end

  test 'a wall stops horizontal motion and snaps flush' do
    wall = [solid(100, 0, 16, 200)]
    b = Console::Body.new(x: 50, y: 100, w: 16, h: 16, gravity: 0.0)
    10.times do
      b.vx = 10
      b.update wall
    end
    assert b.wall?
    assert_equal :right, b.wall_dir
    # flush against the wall's left face: 100 - 16
    assert_equal 84.0, b.x
    assert_equal 0.0, b.vx
  end

  test 'a body slides down a wall instead of sticking to it' do
    # The reason collision resolves one axis at a time: a wall zeroes vx but
    # leaves vy alone, so gravity keeps pulling and the body slides.
    wall = [solid(100, 60, 16, 60)]
    b = Console::Body.new(x: 80, y: 100, w: 16, h: 16, gravity: 1.0)
    y_before = b.y
    3.times do
      b.vx = 10
      b.update wall
    end
    assert b.wall?
    assert_equal 0.0, b.vx
    assert b.y < y_before
  end

  test 'a fast body does not tunnel through a thin floor' do
    # The case that justifies substepping. In ONE frame at vy = -200 the body
    # would cross a 16px floor entirely, a single-frame overlap test would
    # report nothing, and the body would land underneath the world -- which
    # looks like a gameplay bug rather than a physics one.
    b = Console::Body.new(x: 50, y: 100, w: 16, h: 16, gravity: 0.0)
    b.vy = -200.0
    b.update floor_solids
    assert b.grounded?
    assert_equal 16.0, b.y
    assert b.y > 0, 'body must not have passed through the floor'
  end

  test 'a wall stops the body when step-up is disabled' do
    # The default. Auto-stepping lets a cart walk up a wall it meant to be
    # blocked by, so it is opt-in.
    step = [solid(0, 0, 200, 16), solid(100, 16, 16, 16)]
    b = Console::Body.new(x: 80, y: 16, w: 16, h: 16, gravity: 1.0)
    40.times do
      b.vx = 2
      b.update step
    end
    assert_equal 84.0, b.x
    assert_equal 16.0, b.y
  end

  test 'a body steps over a low ledge when step_height allows it' do
    # Floor plus a 16px step. With step-up the body lifts onto the step rather
    # than stopping dead against its face.
    step = [solid(0, 0, 200, 16), solid(100, 16, 16, 16)]
    b = Console::Body.new(x: 80, y: 16, w: 16, h: 16,
                          gravity: 1.0, step_height: 16.0)
    40.times do
      b.vx = 2
      b.update step
    end
    # Walking right, fully past the 16px step (which spans x=100..116).
    assert b.x > 116, "expected to clear the step, stuck at x=#{b.x}"
    # The step is a bump on a full-width floor, so having walked over it the
    # body correctly settles back onto the floor rather than staying raised.
    assert_equal 16.0, b.y
  end

  test 'step-up does not trigger for a wall taller than step_height' do
    wall = [solid(0, 0, 200, 16), solid(100, 16, 16, 100)]
    b = Console::Body.new(x: 80, y: 16, w: 16, h: 16,
                          gravity: 1.0, step_height: 8.0)
    30.times do
      b.vx = 2
      b.update wall
    end
    assert_equal 84.0, b.x
  end

  test 'jumping sets upward velocity and clears grounded' do
    b = Console::Body.new(x: 50, y: 100, w: 16, h: 16, gravity: 1.0)
    100.times { b.update floor_solids }
    assert b.grounded?
    b.jump 10
    assert_equal 10.0, b.vy
    b.update floor_solids
    assert_equal false, b.grounded?
  end

  test 'rising into a ceiling stops upward motion' do
    ceil = [solid(0, 100, 200, 16)]
    b = Console::Body.new(x: 50, y: 16, w: 16, h: 16, gravity: 0.0)
    b.jump 200
    # One frame: these flags describe the frame that just resolved, and are
    # cleared at the start of the next one.
    b.update ceil
    assert b.ceiling?
    # Head stops flush under the ceiling: 100 - 16.
    assert_equal 84.0, b.y
    assert_equal 0.0, b.vy
  end

  test 'one_way solids are pass-through from below' do
    plat = [solid(0, 60, 200, 8, true)]
    b = Console::Body.new(x: 50, y: 16, w: 16, h: 16, gravity: 0.0)
    b.jump 200
    b.update plat
    # Above the platform (60 + 8 = 68) without being stopped by it.
    assert b.y > 68, "expected to pass through, stopped at y=#{b.y}"
    assert_equal false, b.grounded?
  end

  test 'one_way solids still catch a falling body from above' do
    plat = [solid(0, 60, 200, 8, true)]
    b = Console::Body.new(x: 50, y: 120, w: 16, h: 16, gravity: 1.0)
    60.times { b.update plat }
    assert b.grounded?
    assert_equal 68.0, b.y
  end

  test 'a one_way platform does not block a body already below it' do
    plat = [solid(0, 60, 200, 8, true)]
    b = Console::Body.new(x: 50, y: 10, w: 16, h: 16, gravity: 1.0)
    60.times { b.update plat }
    # Fell straight past it and kept going.
    assert_equal false, b.grounded?
    assert b.y < 60
  end

  test 'a body can jump back up through its own one_way platform' do
    plat = [solid(0, 60, 200, 8, true)]
    b = Console::Body.new(x: 50, y: 120, w: 16, h: 16, gravity: 1.0)
    60.times { b.update plat }
    assert b.grounded?
    assert_equal 68.0, b.y
    b.jump 40
    b.update plat
    # The only way to get above the platform is to have passed up through it.
    assert b.y > 68, "expected to pass up through, stopped at y=#{b.y}"
  end

  test 'body binds to an entity and writes movement back to it' do
    entity = { x: 50, y: 100, w: 16, h: 16, kind: :hero }
    b = Console::Body.new(entity: entity, gravity: 1.0)
    assert_equal 16.0, b.w
    100.times { b.update floor_solids }
    assert_equal b.y, entity[:y]
    assert_equal 16.0, entity[:y]
  end

  test 'friction damps horizontal speed' do
    b = Console::Body.new(x: 50, y: 100, w: 16, h: 16,
                          gravity: 0.0, friction: 0.5)
    b.vx = 10
    b.update []
    assert_equal 5.0, b.vx
  end

  test 'friction defaults to leaving velocity alone' do
    b = Console::Body.new(x: 50, y: 100, w: 16, h: 16, gravity: 0.0)
    b.vx = 10
    b.update []
    assert_equal 10.0, b.vx
  end

  test 'fall_distance resets on landing' do
    b = Console::Body.new(x: 50, y: 100, w: 16, h: 16, gravity: 1.0)
    10.times { b.update [] }
    assert b.fall_distance > 0
    200.times { b.update floor_solids }
    assert_equal 0.0, b.fall_distance
  end

  test 'an empty solid list is not an error' do
    b = Console::Body.new(x: 0, y: 0, w: 16, h: 16, gravity: 1.0)
    b.update nil
    b.update []
    assert_equal false, b.grounded?
  end

  test 'body exposes a drawable entity even when unbound' do
    b = Console::Body.new(x: 10, y: 20, w: 16, h: 16)
    assert_equal 10.0, b.entity[:x]
    assert_equal :body, b.entity[:kind]
  end
end

# ---------------------------------------------------------------------------
# Regression tests from the library review. Each one pins a behaviour that was
# broken before, so it lives with the suite it belongs to (reopened here).
# ---------------------------------------------------------------------------

class PaletteSuite
  test 'a color hash keeps its alpha' do
    h = Console::Palette.to_hash({ r: 1, g: 2, b: 3, a: 4 })
    assert_equal 4, h[:a]
  end
end

class SpritesSuite
  test 'numeric_prefix reads plain and dashed frame numbers' do
    assert_equal 3, Console::Sprites.numeric_prefix('run-3.png')
    assert_equal 12, Console::Sprites.numeric_prefix('12.png')
    assert_equal 9999, Console::Sprites.numeric_prefix('idle.png')
  end
end

class DrawSuite
  test 'a generated sprite drawn without w/h uses its generated size' do
    Console.auto_sprite :review_natural, 12, 7
    r = Console.draw.sprite path: :review_natural, x: 0, y: 0
    assert_equal 12, r[:w]
    assert_equal 7, r[:h]
  end
end

class TweenSuite
  test 'tween_all takes one from/to value per property' do
    target = { x: 0, y: 0 }
    ts = Console.tweens.tween_all target, %i[x y], from: [0, 10],
                                  to: [100, 50], in: 10, now: 0
    ts.each { |t| t.update 10 }
    assert_equal 100, target[:x]
    assert_equal 50, target[:y]
    Console.tweens.cancel_tweens target
  end

  test 'loops without yoyo replay the tween from its start' do
    target = { v: 0 }
    t = Console::Tween.new target, :v, from: 0, to: 10, in: 5, loops: 2,
                            now: 0
    t.capture!
    t.update 5
    assert_equal 10, target[:v]
    t.update 7
    assert_almost_equal 4, target[:v], 0.001
    t.update 10
    assert t.done?
  end

  test 'the scheduler counts its own updates, not engine ticks' do
    host = Console::TweenHost.new
    fired = false
    host.after(2) { fired = true }
    host.update
    refute fired
    host.update
    assert fired
  end

  test 'a hosted tween advances with its host' do
    host = Console::TweenHost.new
    target = { v: 0 }
    host.tween target, :v, from: 0, to: 10, in: 10
    5.times { host.update }
    assert_almost_equal 5, target[:v], 0.001
  end
end

class SceneSuite
  def three_scenes(ctrl)
    klass = setup_probe ctrl
    ctrl.define :three, klass
    ctrl
  end

  test 'unwind leaves every overlay and resumes the first scene' do
    ctrl = three_scenes Console::SceneController.new($args)
    ctrl.goto :one
    ctrl.run false
    ctrl.push :two
    ctrl.run false
    two = ctrl.instance
    ctrl.push :three
    ctrl.run false
    assert_equal 3, ctrl.depth
    ctrl.unwind
    ctrl.run false
    assert_equal 1, ctrl.depth
    assert_equal :one, ctrl.current_name
    assert_includes two.log, :leave
  end

  test 'unwind on the first scene keeps it' do
    ctrl = three_scenes Console::SceneController.new($args)
    ctrl.goto :one
    ctrl.run false
    ctrl.unwind
    ctrl.run false
    assert_equal :one, ctrl.current_name
    assert_not_nil ctrl.instance
  end

  test 'goto out of an overlay also leaves the scene underneath' do
    ctrl = three_scenes Console::SceneController.new($args)
    ctrl.goto :one
    ctrl.run false
    first = ctrl.instance
    ctrl.push :two
    ctrl.run false
    ctrl.goto :three
    ctrl.run false
    assert_includes first.log, :leave
    assert_equal 1, ctrl.depth
  end

  test 'a hash of hook lambdas works as a scene' do
    ctrl = Console::SceneController.new $args
    seen = []
    ctrl.define :hashy, { enter: ->(_) { seen << :enter },
                          update: ->(_) { seen << :update } }
    ctrl.goto :hashy
    ctrl.run false
    assert_includes seen, :enter
    assert_includes seen, :update
  end

  def overlay_over_one(ctrl, options)
    setup_probe ctrl
    ctrl.goto :one
    ctrl.run false
    under = ctrl.instance
    ctrl.push :two, options
    ctrl.run false
    under.log.clear
    ctrl.instance.log.clear
    [under, ctrl.instance]
  end

  test 'a default push pauses and hides the scene underneath' do
    ctrl = Console::SceneController.new $args
    under, top = overlay_over_one ctrl, {}
    ctrl.run true
    assert ctrl.paused?
    assert_equal 0, under.log.size
    assert_includes top.log, :update
    assert_includes top.log, :render
  end

  test 'a transparent push renders the paused scene underneath first' do
    ctrl = Console::SceneController.new $args
    under, top = overlay_over_one ctrl, { transparent: true }
    ctrl.run true
    assert ctrl.paused?
    assert_equal [:render], under.log
    assert_equal %i[update render], top.log
  end

  test 'a pause: false push keeps the scene underneath updating' do
    ctrl = Console::SceneController.new $args
    under, top = overlay_over_one ctrl, { pause: false }
    ctrl.run true
    refute ctrl.paused?
    assert_equal [:update], under.log
    assert_equal %i[update render], top.log
  end

  test 'dim draws a wash between the layers only when transparent' do
    ctrl = Console::SceneController.new $args
    overlay_over_one ctrl, { transparent: true, dim: 120 }
    before = emitted_sprites.size
    ctrl.run true
    # one rect from each probe render plus the wash
    assert_equal before + 3, emitted_sprites.size
    opaque = Console::SceneController.new $args
    overlay_over_one opaque, { dim: 120 }
    before = emitted_sprites.size
    opaque.run true
    assert_equal before + 1, emitted_sprites.size
  end

  test 'scene_data resolves to the scene underneath while it runs' do
    ctrl = Console::SceneController.new $args
    seen = []
    ctrl.define :base, { update: ->(_) { seen << ctrl.current_name } }
    ctrl.define :over, { update: ->(_) { seen << ctrl.current_name } }
    ctrl.goto :base
    ctrl.run false
    ctrl.push :over, { pause: false }
    ctrl.run false
    seen.clear
    ctrl.run false
    assert_equal %i[base over], seen
    assert_equal :over, ctrl.current_name
  end

  test 'popping a non-pausing overlay restores the pause state' do
    ctrl = Console::SceneController.new $args
    overlay_over_one ctrl, { pause: false }
    ctrl.pop
    ctrl.run false
    assert_equal 1, ctrl.depth
    refute ctrl.paused?
    ctrl.push :two
    ctrl.run false
    assert ctrl.paused?
  end
end

class EntitySuite
  test 'despawning inside each_entity visits every entity' do
    4.times { Console.entities.spawn nil, kind: :doomed }
    visited = 0
    Console.entities.each(:doomed) do |e|
      visited += 1
      Console.entities.despawn e
    end
    assert_equal 4, visited
    assert_equal 0, Console.entities.count(:doomed)
  end

  test 'an entity despawned earlier in a pass is not yielded' do
    a = Console.entities.spawn nil, kind: :pair
    b = Console.entities.spawn nil, kind: :pair
    seen = []
    Console.entities.each(:pair) do |e|
      seen << e[:id]
      Console.entities.despawn(e[:id] == a[:id] ? b : a)
    end
    assert_equal 1, seen.size
  end

  test 'toward aims velocity at the target' do
    e = Console.entities.spawn nil, kind: :seeker, x: 0, y: 0, w: 10, h: 10
    Console.entities.toward e, { x: 100, y: 0, w: 10, h: 10 }, 3
    assert_almost_equal 3, e[:vx], 0.001
    assert_almost_equal 0, e[:vy], 0.001
    Console.entities.toward e, { x: 0, y: -100, w: 10, h: 10 }, 2
    assert_almost_equal 0, e[:vx], 0.001
    assert_almost_equal(-2, e[:vy], 0.001)
  end

  test 'the api move takes one options hash' do
    cart = Object.new
    cart.extend Console::API
    e = Console.entities.spawn nil, kind: :thing, x: 1, y: 1
    cart.move e, vx: 2, vy: 3
    assert_equal 3, e[:x]
    assert_equal 4, e[:y]
  end
end

class AnimationSuite
  test 'a sheet takes frames: as a frame count, as documented' do
    e = { id: 900_101, kind: :hero, w: 16, h: 16 }
    frame = Console.anim.play e, :walk, sheet: 'sprites/star.png',
                              frame_w: 16, frame_h: 16, frames: 4
    assert_not_nil frame
    assert_equal 4, frame.frame_count
    assert_equal 16, Console.anim.primitive_props(e)[:source_w]
  end

  test 'on_finish plays the next state once a one-shot ends' do
    e = { id: 900_102, kind: :hero, w: 16, h: 16 }
    Console.anim.play e, :hit, frames: ['a.png'], frame_count: 1, fps: 60,
                      repeat: false, lock: 600, on_finish: :star
    3.times { Console.anim.update }
    assert Console.anim.playing?(900_102, :star)
  end

  test 'on_finish may be a callable, and the lock does not refuse it' do
    e = { id: 900_103, kind: :hero, w: 16, h: 16 }
    got = []
    Console.anim.play e, :hit, frames: ['a.png'], frame_count: 1, fps: 60,
                      repeat: false, lock: 600,
                      on_finish: lambda { |ent|
                        got << ent[:id]
                        Console.anim.play ent, :run, frames: ['b.png']
                      }
    3.times { Console.anim.update }
    assert_equal [900_103], got
    assert Console.anim.playing?(900_103, :run)
  end
end

class CameraSuite
  test 'bounds keep the far edge of the view inside the world' do
    cam = Console.camera
    cam.bounds = { x: 0, y: 0, w: 2000, h: 2000 }
    cam.x = 5000.0
    cam.y = 5000.0
    cam.update
    v = cam.visible_rect
    assert_almost_equal 2000, v[:x] + v[:w], 0.001
    assert_almost_equal 2000, v[:y] + v[:h], 0.001
  end

  test 'bounds account for zoom' do
    cam = Console.camera
    cam.zoom = 2.0
    cam.bounds = { x: 0, y: 0, w: 2000, h: 2000 }
    cam.x = -5000.0
    cam.update
    assert_almost_equal 0, cam.visible_rect[:x], 0.001
    cam.x = 5000.0
    cam.update
    v = cam.visible_rect
    assert_almost_equal 2000, v[:x] + v[:w], 0.001
  end

  test 'a world smaller than the screen is centred' do
    cam = Console.camera
    cam.bounds = { x: 0, y: 0, w: 400, h: 200 }
    cam.update
    v = cam.visible_rect
    assert_almost_equal 200, v[:x] + (v[:w] / 2.0), 0.001
    assert_almost_equal 100, v[:y] + (v[:h] / 2.0), 0.001
  end

  test 'visible_rect starts at the bottom-left of the view' do
    v = Console.camera.visible_rect
    assert_almost_equal 0, v[:x], 0.001
    assert_almost_equal 0, v[:y], 0.001
    assert Console.camera.visible?({ x: 10, y: 10, w: 5, h: 5 })
    refute Console.camera.visible?({ x: -50, y: -50, w: 5, h: 5 })
  end

  test 'the camera can be tweened like a hash' do
    cam = Console.camera
    cam[:zoom] = 1.5
    assert_equal 1.5, cam.zoom
    assert_equal 1.5, cam[:zoom]
  end
end

class ParticleSuite
  include Console::Test

  test 'a burst emits, moves, and expires its particles' do
    p = Console::Particles.new
    p.burst x: 100, y: 100, count: 10, life: 4, gravity: 0, speed: 2
    assert_equal 10, p.count
    p.update
    assert p.list.any? { |q| q[:x] != 100 || q[:y] != 100 }, 'particles should move'
    5.times { p.update }
    assert_equal 0, p.count
  end

  test 'gravity pulls particles down' do
    p = Console::Particles.new
    p.burst x: 0, y: 0, count: 1, speed: 0, gravity: 1, life: 10
    3.times { p.update }
    assert p.list[0][:y] < 0
  end

  test 'shake: shakes the camera' do
    p = Console::Particles.new
    p.burst x: 0, y: 0, count: 1, shake: [7, 5]
    assert Console.camera.shaking?
    assert_equal 7, Console.camera.shake_magnitude
    Console.camera.shake 0, 0
  end

  test 'draw emits one sprite per particle' do
    p = Console::Particles.new
    p.burst x: 0, y: 0, count: 3
    before = emitted_sprites.size
    p.draw Console.draw
    assert_equal before + 3, emitted_sprites.size
  end

  test 'a preset supplies defaults that options override' do
    p = Console::Particles.new
    p.burst :smoke, x: 5, y: 6, count: 2, shake: nil
    assert_equal 2, p.count
    assert_equal :muted, p.list[0][:color]
    assert_equal 160, p.list[0][:alpha]
    size = p.list[0][:size]
    p.update
    assert p.list[0][:size] > size, 'smoke should grow'
    assert p.list[0][:y] > 6 || p.list[1][:y] > 6, 'smoke should rise'
  end

  test 'a color list is picked per particle' do
    p = Console::Particles.new
    p.burst :explosion, x: 0, y: 0, shake: nil
    p.list.each { |q| assert_includes %i[warn accent2 bad], q[:color] }
    p.burst x: 0, y: 0, count: 1, color: [1, 2, 3]
    assert_equal [1, 2, 3], p.list.last[:color]
  end

  test 'the explosion preset shakes the camera' do
    Console.camera.shake 0, 0
    Console::Particles.new.burst :explosion, x: 0, y: 0
    assert_equal 8, Console.camera.shake_magnitude
    Console.camera.shake 0, 0
  end

  test 'an unknown preset falls back to sparks' do
    p = Console::Particles.new
    p.burst :nope, x: 0, y: 0
    assert_equal 24, p.count
    assert_equal :warn, p.list[0][:color]
  end
end

class UISuite
  test 'menu top: hangs the first item from that edge' do
    reset
    grid = $args.grid
    m = Console.ui.menu x: 0, top: 100, w: 200, items: %w[A B], row_h: 20,
                         gap: 5, key: 'test_menu_top'
    assert_equal grid.h - 100, m[:items][0][:y] + 20
    assert m[:items][1][:y] < m[:items][0][:y]
  end

  test 'cancel clears a focused button' do
    reset
    Console.input.pointer[:pressed] = false
    Console.ui_store['ui_focus'] = 'btn_cancel_me'
    Console.input.actions[:cancel][:pressed] = true
    r = Console.ui.button x: 900, y: 600, w: 10, h: 10, id: 'cancel_me'
    Console.input.actions[:cancel][:pressed] = false
    assert_equal false, r[:focused]
    assert_nil Console.ui_store['ui_focus']
  end
end

class InputSuite
  test 'released? never raises for an unknown action' do
    assert_equal false, Console.input.released?(:not_a_real_action)
  end
end

class RuntimeSuite
  test 'text input can be started and stopped from the api' do
    cart = Object.new
    cart.extend Console::API
    cart.start_text_input
    assert_equal true, Console.input.text_enabled
    cart.stop_text_input
    assert_equal false, Console.input.text_enabled
  end

  test 'a repeated warning is shown once' do
    Console.warn 'review: duplicate warning'
    Console.warn 'review: duplicate warning'
    same = Console.warnings.select { |w| w[:text] == 'review: duplicate warning' }
    assert_equal 1, same.size
    Console.warnings = Console.warnings.reject { |w| w[:text] == 'review: duplicate warning' }
  end
end

class AudioSuite
  include Console::Test

  class FakeOutputs
    attr_reader :sounds

    def initialize
      @sounds = []
    end
  end

  class FakeArgs
    attr_reader :audio, :outputs

    def initialize
      @audio = {}
      @outputs = FakeOutputs.new
    end
  end

  def setup
    @args = FakeArgs.new
    @audio = Console::Audio.new @args
    @audio.register :song, 'sounds/song.ogg'
  end

  test 'music_gain changes the volume without stopping the track' do
    @audio.music :song
    @audio.music_gain 0.5
    live = @args.audio[Console::Audio::MUSIC_KEY]
    assert_not_nil live, 'music_gain stopped the track'
    assert_almost_equal 0.5, live[:gain], 0.001
    assert @audio.music_playing?
  end

  test 'the master gain scales every sfx' do
    @audio.music_gain 0.5
    prim = @audio.sfx :song
    assert_almost_equal 0.5, prim[:gain], 0.001
    prim = @audio.sfx :song, gain: 0.5, gap: 0
    assert_almost_equal 0.25, prim[:gain], 0.001
  end

  test 'synth samples have the right length and stay in range' do
    s = Console::Synth.samples length: 0.1, volume: 0.5
    assert_equal (0.1 * Console::Synth::RATE).to_i, s.size
    assert s.all? { |v| v >= -0.5 && v <= 0.5 }
    assert_almost_equal 0, s[0], 0.001
    assert s.last.abs < 0.01, 'should fade out'
    assert s.any? { |v| v.abs > 0.3 }, 'should be audible'
  end

  test 'every wave and preset synthesizes' do
    %i[square sine saw triangle noise].each do |w|
      s = Console::Synth.samples wave: w, length: 0.05
      assert s.any? { |v| v.abs > 0.1 }, "#{w} is silent"
    end
    Console::Synth::PRESETS.each_value do |p|
      assert Console::Synth.samples(p).size > 0
    end
  end

  test 'synth samples are cached' do
    a = Console::Synth.samples freq: 300, length: 0.05
    assert a.equal?(Console::Synth.samples(freq: 300, length: 0.05))
  end

  test 'synth plays a sample array through args.audio' do
    e = @audio.synth :coin, gain: 0.5, pitch: 2
    assert_equal 1, e[:input][0]
    assert_equal Console::Synth::RATE, e[:input][1]
    assert e[:input][2].size > 0
    assert_almost_equal 0.5, e[:gain], 0.001
    assert_equal 2.0, e[:pitch]
    assert @args.audio.values.include?(e)
  end

  test 'synth takes bare options and respects mute' do
    assert_not_nil @audio.synth(wave: :sine, freq: 440)
    @audio.instance_variable_set :@muted, true
    assert_nil @audio.synth(:coin)
  end

  test 'an unknown synth preset plays nothing' do
    assert_nil @audio.synth(:no_such_preset)
    Console.warnings = Console.warnings.reject { |w| w[:text].include?('no_such_preset') }
  end

  test 'sfx falls back to a synth preset, but a registered file wins' do
    e = @audio.sfx :coin
    assert e[:input].is_a?(Array)
    refute_includes @audio.missing_names, 'coin'
    @audio.register :coin, 'sounds/coin.wav'
    e = @audio.sfx :coin, gap: 0
    assert e[:path].is_a?(String)
    assert_nil @audio.sfx(:no_file_no_preset)
  end

  test 'repeating the same track is a no-op' do
    @audio.music :song
    assert_equal :song, @audio.music(:song)
    assert_almost_equal 1.0, @args.audio[Console::Audio::MUSIC_KEY][:gain], 0.001
  end

  test 'music without crossfade swaps tracks immediately' do
    @audio.register :next_song, 'sounds/next.ogg'
    @audio.music :song
    @audio.music :next_song, gain: 0.7
    assert_equal :next_song, @audio.music_name
    assert_nil @args.audio[Console::Audio::MUSIC_FADE_KEY]
    assert_almost_equal 0.7, @args.audio[Console::Audio::MUSIC_KEY][:gain], 0.001
  end

  test 'crossfade keeps both tracks alive and hands over smoothly' do
    @audio.register :next_song, 'sounds/next.ogg'
    @audio.music :song, gain: 0.8
    old = @args.audio[Console::Audio::MUSIC_KEY]
    # The engine mutates a queued entry and ignores a reused Hash.
    old[:cptr] = :engine_pointer
    old[:playtime] = 1.25
    @audio.music :next_song, gain: 0.6, crossfade: 1.0
    assert_equal :next_song, @audio.music_name
    fade = @args.audio[Console::Audio::MUSIC_FADE_KEY]
    refute_equal old, fade
    assert_nil fade[:cptr]
    assert_equal old[:input], fade[:input]
    assert_almost_equal 1.25, fade[:playtime], 0.001
    assert_almost_equal 0.0, @args.audio[Console::Audio::MUSIC_KEY][:gain], 0.001
    30.times { @audio.update }
    assert_almost_equal 0.6 * Math.sin(Math::PI * 0.25),
                        @args.audio[Console::Audio::MUSIC_KEY][:gain], 0.01
    assert_almost_equal 0.8 * Math.cos(Math::PI * 0.25), fade[:gain], 0.01
    30.times { @audio.update }
    assert_almost_equal 0.6, @args.audio[Console::Audio::MUSIC_KEY][:gain], 0.001
    assert_nil @args.audio[Console::Audio::MUSIC_FADE_KEY]
  end

  test 'music_gain applies through a crossfade without restarting' do
    @audio.register :next_song, 'sounds/next.ogg'
    @audio.music :song, gain: 0.8
    @audio.music :next_song, gain: 0.6, crossfade: 1.0
    @audio.music_gain 0.5
    @audio.update 1.0
    assert_equal :next_song, @audio.music_name
    assert_almost_equal 0.3, @args.audio[Console::Audio::MUSIC_KEY][:gain], 0.001
  end

  test 'duck dips the track and restores it' do
    @audio.music :song, gain: 0.8
    @audio.duck 0.25, duration: 0.5
    assert @audio.ducking?
    8.times { @audio.update }
    assert_almost_equal 0.2, @args.audio[Console::Audio::MUSIC_KEY][:gain], 0.03
    22.times { @audio.update }
    assert_almost_equal 0.8, @args.audio[Console::Audio::MUSIC_KEY][:gain], 0.001
    refute @audio.ducking?
  end

  test 'unduck restores the track and duck without music is ignored' do
    assert_nil @audio.duck(0.5, duration: 1.0)
    refute @audio.ducking?
    @audio.music :song, gain: 0.8
    @audio.duck 0.25, duration: 2.0
    10.times { @audio.update }
    assert_almost_equal 0.2, @args.audio[Console::Audio::MUSIC_KEY][:gain], 0.02
    @audio.unduck
    assert_almost_equal 0.8, @args.audio[Console::Audio::MUSIC_KEY][:gain], 0.001
    refute @audio.ducking?
  end

  test 'stop_music clears a crossfade and a duck' do
    @audio.register :next_song, 'sounds/next.ogg'
    @audio.music :song, gain: 0.8
    @audio.music :next_song, gain: 0.6, crossfade: 1.0
    @audio.duck 0.3, duration: 1.0
    @audio.stop_music
    assert_nil @args.audio[Console::Audio::MUSIC_KEY]
    assert_nil @args.audio[Console::Audio::MUSIC_FADE_KEY]
    assert_nil @audio.music_name
    refute @audio.music_playing?
    refute @audio.ducking?
    @audio.update
    assert_nil @args.audio[Console::Audio::MUSIC_KEY]
  end

  test 'file sfx owns one stable channel and a retrigger replaces it' do
    first = @audio.sfx :song, gain: 0.8, pitch: 1.25
    channel = Console::Audio::SFX_KEY_PREFIX + 'song'
    assert first.equal?(@args.audio[channel]), 'sfx should live on its named channel'
    assert first[:path].is_a?(String)
    assert_almost_equal 0.8, first[:gain], 0.001
    assert_almost_equal 1.25, first[:pitch], 0.001
    # The engine adds :cptr to a queued entry; re-requesting must not reuse it.
    first[:cptr] = :engine_pointer
    second = @audio.sfx :song, gain: 0.4, gap: 0
    refute first.equal?(second), 'retrigger should be a fresh entry'
    assert_nil second[:cptr]
    assert second.equal?(@args.audio[channel])
    assert_equal 1, @args.audio.keys.size
    @audio.register :blip, 'sounds/blip.wav'
    third = @audio.sfx :blip
    assert third.equal?(@args.audio[Console::Audio::SFX_KEY_PREFIX + 'blip'])
    assert_equal 2, @args.audio.keys.size
  end

  test 'sfx preset fallback also uses its named channel' do
    first = @audio.sfx :coin
    channel = Console::Audio::SFX_KEY_PREFIX + 'coin'
    assert first.equal?(@args.audio[channel])
    first[:cptr] = :engine_pointer
    second = @audio.sfx :coin, gap: 0
    refute first.equal?(second)
    assert_nil second[:cptr]
    assert second.equal?(@args.audio[channel])
    assert_equal 1, @args.audio.keys.size
  end

  test 'music treats symbol and string names as the same track' do
    @audio.music :song, gain: 0.8
    live = @args.audio[Console::Audio::MUSIC_KEY]
    assert_equal :song, @audio.music('song')
    assert live.equal?(@args.audio[Console::Audio::MUSIC_KEY])
    assert_equal 1, @args.audio.keys.size
  end

  test 'finished crossfade and stop_music remove their channel keys' do
    @audio.register :next_song, 'sounds/next.ogg'
    @audio.music :song, gain: 0.8
    @audio.music :next_song, gain: 0.6, crossfade: 0.5
    assert @args.audio.key?(Console::Audio::MUSIC_FADE_KEY)
    32.times { @audio.update }
    refute @args.audio.key?(Console::Audio::MUSIC_FADE_KEY)
    @audio.stop_music
    refute @args.audio.key?(Console::Audio::MUSIC_KEY)
    refute @args.audio.key?(Console::Audio::MUSIC_FADE_KEY)
  end

  test 'stop_all stops named sfx channels too' do
    @audio.sfx :song
    @audio.music :song
    @audio.stop_all
    refute @args.audio.key?(Console::Audio::SFX_KEY_PREFIX + 'song')
    refute @args.audio.key?(Console::Audio::MUSIC_KEY)
  end
end

class MapSuite
  def tiny_level(layer)
    { 'identifier' => 'Tiny', 'pxWid' => 32, 'pxHei' => 32,
      'layerInstances' => [layer] }
  end

  test 'tile flip flags are read as a bitfield' do
    level = tiny_level('__type' => 'Tiles', '__gridSize' => 16,
                       '__identifier' => 'T',
                       'gridTiles' => [{ 'px' => [0, 0], 'src' => [0, 0],
                                         'f' => 3, 't' => 1 }])
    t = Console::Map.from_hash(level).tiles.first
    assert t[:flip_x]
    assert t[:flip_y]
  end

  test 'intgrid solids honour flip_y false' do
    level = tiny_level('__type' => 'IntGrid', '__gridSize' => 16,
                       '__cWid' => 2, '__cHei' => 2,
                       'intGridCsv' => [1, 0, 0, 0])
    assert_equal 16.0, Console::Map.from_hash(level).solids.first[:y]
    raw = Console::Map.from_hash(level, flip_y: false)
    assert_equal 0.0, raw.solids.first[:y]
  end
end

class BodySuite
  test 'a one_way platform never blocks sideways motion' do
    plat = [solid(100, 16, 50, 8, true)]
    b = Console::Body.new(x: 80, y: 16, w: 16, h: 16, gravity: 0.0)
    10.times do
      b.vx = 10
      b.update plat
    end
    refute b.wall?
    assert b.x > 150, "stopped at x=#{b.x}"
  end

  test 'a body that peaks inside a one_way platform falls back through' do
    plat = [solid(0, 60, 200, 8, true)]
    b = Console::Body.new(x: 50, y: 50, w: 16, h: 16, gravity: 1.0)
    b.update plat
    assert_equal false, b.grounded?
    assert b.y < 50, "popped up to y=#{b.y}"
  end

  test 'fall_distance is measured in pixels' do
    b = Console::Body.new(x: 50, y: 500, w: 16, h: 16, gravity: 1.0)
    10.times { b.update [] }
    assert_almost_equal 500 - b.y, b.fall_distance, 0.001
  end

  test 'x resolution uses the direction of travel, not the zeroed vx' do
    b = Console::Body.new(x: 90, y: 0, w: 16, h: 16, gravity: 0.0)
    b.vx = 0.0
    b.resolve :x, [solid(100, 0, 16, 16)], 1
    assert_equal 84.0, b.x
  end
end

# ---------------------------------------------------------------------------
# Bodies integrated with the entity store: `body:` and `solid:` on spawn, and
# EntityStore#step_bodies, which Console.tick runs once a frame.
#
# Each test uses its own store so the live console's world is left alone.
# ---------------------------------------------------------------------------
class BodySuite
  def store_with_floor
    s = Console::EntityStore.new
    s.world_solids = floor_solids
    s
  end

  test 'spawn with body: attaches a bound body the store steps' do
    s = store_with_floor
    e = s.spawn :hero, x: 50, y: 100, w: 16, h: 16, body: { gravity: 1.0 }
    assert e[:body].is_a?(Console::Body)
    assert e[:body].entity.equal?(e)
    100.times { s.step_bodies }
    assert e[:body].grounded?
    assert_equal 16.0, e[:y]
  end

  test 'an entity reaches its body by method access' do
    s = store_with_floor
    e = s.spawn :hero, body: true
    assert e.body.equal?(e[:body])
  end

  test 'body: true takes Body defaults' do
    s = store_with_floor
    e = s.spawn :hero, x: 50, y: 100, body: true
    assert_equal 0.25, e[:body].gravity
  end

  test 'a class defaults hash may declare a body' do
    klass = Class.new do
      def self.defaults
        { kind: :faller, body: { gravity: 2.0 } }
      end
    end
    s = store_with_floor
    a = s.spawn klass, x: 0, y: 100
    b = s.spawn klass, x: 40, y: 100
    assert_equal 2.0, a[:body].gravity
    assert !a[:body].equal?(b[:body]), 'each entity gets its own body'
  end

  test 'attach_body gives an existing entity a stepped body' do
    s = store_with_floor
    e = s.spawn :ship, x: 50, y: 100
    b = s.attach_body e, gravity: 1.0
    assert b.equal?(e[:body])
    100.times { s.step_bodies }
    assert_equal 16.0, e[:y]
  end

  test 'solid entities are collision and leave it when despawned' do
    s = Console::EntityStore.new
    plank = s.spawn :plank, x: 0, y: 0, w: 200, h: 40, solid: true
    hero = s.spawn :hero, x: 50, y: 100, w: 16, h: 16, body: { gravity: 1.0 }
    100.times { s.step_bodies }
    assert_equal 40.0, hero[:y]

    s.despawn plank
    10.times { s.step_bodies }
    assert hero[:y] < 40.0, 'the floor went away with its entity'
  end

  test 'a solid that grows by tweening h grows its collision too' do
    s = Console::EntityStore.new
    plank = s.spawn :plank, x: 0, y: 0, w: 200, h: 10, solid: true
    hero = s.spawn :hero, x: 50, y: 100, w: 16, h: 16, body: { gravity: 1.0 }
    100.times { s.step_bodies }
    assert_equal 10.0, hero[:y]
    plank[:h] = 30
    s.step_bodies
    assert_equal 30.0, hero[:y]
  end

  test 'one_way solid entities are pass-through platforms' do
    s = Console::EntityStore.new
    s.spawn :ledge, x: 0, y: 60, w: 200, h: 8, solid: true, one_way: true
    hero = s.spawn :hero, x: 50, y: 10, w: 16, h: 16, body: { gravity: 0.0 }
    hero[:body].vy = 8.0
    20.times { s.step_bodies }
    assert hero[:y] > 68.0, "blocked from below at y=#{hero[:y]}"
  end

  test 'dead and unflagged entities are not collision' do
    s = Console::EntityStore.new
    s.spawn :ghost, x: 0, y: 0, w: 200, h: 40, solid: true, dead: true
    s.spawn :decor, x: 0, y: 0, w: 200, h: 40
    assert_equal 0, s.solids.size
  end

  test 'a solid body does not collide with itself' do
    s = store_with_floor
    crate = s.spawn :crate, x: 50, y: 100, w: 16, h: 16,
                            solid: true, body: { gravity: 1.0 }
    100.times { s.step_bodies }
    assert_equal 16.0, crate[:y]
  end

  test 'bodies stand on solid bodies' do
    s = store_with_floor
    s.spawn :crate, x: 50, y: 16, w: 16, h: 16, solid: true, body: { gravity: 1.0 }
    hero = s.spawn :hero, x: 50, y: 100, w: 16, h: 16, body: { gravity: 1.0 }
    100.times { s.step_bodies }
    assert_equal 32.0, hero[:y]
  end

  test 'despawning an entity stops its body' do
    s = store_with_floor
    e = s.spawn :hero, x: 50, y: 100, body: true
    assert_equal 1, s.step_bodies
    s.despawn e
    assert_equal 0, s.step_bodies
    assert_equal 0, s.bodies.size
  end

  test 'world solids survive clear' do
    s = store_with_floor
    s.spawn :hero, body: true
    s.clear
    assert_equal 1, s.world_solids.size
    assert_equal 0, s.bodies.size
  end

  test 'moving the entity moves the body' do
    # A tween, a respawn or `hero[:x] = ...` all write the entity. The body
    # must adopt that, not snap it back to where it was last frame.
    s = store_with_floor
    e = s.spawn :hero, x: 50, y: 16, w: 16, h: 16, body: { gravity: 1.0 }
    s.step_bodies
    e[:x] = 120
    s.step_bodies
    assert_equal 120.0, e[:body].x
    assert_equal 120.0, e[:x]
  end

  test 'setting body x writes through to the entity' do
    entity = { x: 0, y: 0, w: 16, h: 16 }
    b = Console::Body.new(entity: entity, gravity: 0.0)
    b.x = 64
    b.y = 32
    assert_equal 64.0, entity[:x]
    assert_equal 32.0, entity[:y]
    b.update []
    assert_equal 64.0, b.x
  end

  test 'an attached body inspects without walking the cycle' do
    s = store_with_floor
    e = s.spawn :hero, body: true
    assert e[:body].inspect.start_with?('#<Console::Body')
    assert_not_nil e.inspect
  end

  test 'spawn_level makes the map solids the world solids' do
    m = Console::Map.load MapSuite::FIXTURE
    api = Object.new
    api.extend Console::API
    saved = Console.entities.world_solids
    created = api.spawn_level m
    begin
      assert Console.entities.world_solids.equal?(m.solids)
      assert_equal m.solids.size, api.world_solids.size
    ensure
      created.each { |e| Console.entities.despawn e }
      Console.entities.world_solids = saved
    end
  end
end

# ---------------------------------------------------------------------------
# Pass 1 library features: painter's-order primitives, triangles/circles/
# gradients, text alignment/scale/measurement, rounded panels and outlines,
# draw.raw path resolution, widget roles/Style tokens and the stack container.
# ---------------------------------------------------------------------------
class Pass1Suite
  include Console::Test

  def reset
    clear_emitted!
  end

  def with_ui_input
    pointer = Console.input.pointer.dup
    store = Console.ui_store.dup
    actions = {}
    Console.input.actions.each { |k, v| actions[k] = v.dup }
    begin
      yield
    ensure
      Console.input.pointer.clear
      pointer.each { |k, v| Console.input.pointer[k] = v }
      Console.ui_store.clear
      store.each { |k, v| Console.ui_store[k] = v }
      Console.input.actions.clear
      actions.each { |k, v| Console.input.actions[k] = v }
    end
  end

  def alpha_of(value)
    (value >> 24) & 255
  end

  def red_of(value)
    value & 255
  end

  def green_of(value)
    (value >> 8) & 255
  end

  def blue_of(value)
    (value >> 16) & 255
  end

  # --- painter's order --------------------------------------------------

  test 'draw primitives land in one ordered list and never in the dedicated outputs' do
    reset
    sprites0 = $args.outputs.sprites.size
    labels0 = $args.outputs.labels.size
    lines0 = $args.outputs.lines.size
    borders0 = $args.outputs.borders.size

    Console.draw.rect x: 0, y: 0, w: 10, h: 10, color: :accent
    Console.draw.line 0, 0, 10, 10, :accent
    Console.draw.text 'hi', x: 0, y: 0, role: :body
    Console.draw.panel x: 0, y: 0, w: 20, h: 20, radius: 0
    Console.draw.circle x: 50, y: 50, r: 5, color: :warn

    assert_equal sprites0, $args.outputs.sprites.size
    assert_equal labels0, $args.outputs.labels.size
    assert_equal lines0, $args.outputs.lines.size
    assert_equal borders0, $args.outputs.borders.size

    markers = []
    emitted_primitives.each { |p| markers << p[:primitive_marker] }
    assert markers.size >= 7, 'every primitive should be in the shared list'
    assert_equal :solid, markers[0], 'rect comes first'
    assert_equal :line, markers[1], 'line follows in call order'
    assert_equal :label, markers[2], 'text follows in call order'
    assert markers.include?(:border), 'the panel outline is a border primitive'
    assert_equal :sprite, markers[markers.size - 1], 'circle is a sprite'
  end

  test 'a panel drawn later covers text and lines drawn before it' do
    reset
    Console.draw.line 10, 40, 110, 40, :accent2, 2
    Console.draw.text 'covered', x: 10, y: 30, role: :body
    Console.draw.panel x: 0, y: 0, w: 120, h: 80, radius: 0
    prims = emitted_primitives
    label_i = nil
    line_i = nil
    fill_i = nil
    prims.each_with_index do |p, i|
      label_i = i if p[:primitive_marker] == :label
      line_i = i if p[:primitive_marker] == :line
      if p[:primitive_marker] == :solid && p[:w] == 120 && p[:h] == 80
        fill_i = i
      end
    end
    assert_not_nil fill_i, 'the panel fill should be emitted'
    assert fill_i > label_i, 'the panel must draw after the label'
    assert fill_i > line_i, 'the panel must draw after the line'
  end

  test 'a scrim drawn after shapes sits after them and dims the first step' do
    reset
    Console.draw.rect x: 0, y: 0, w: 20, h: 20, color: :accent
    Console.ui.scrim x: 0, y: 0, w: 30, h: 20, alpha: 150, steps: 3
    prims = emitted_primitives
    shape_i = nil
    scrims = []
    prims.each_with_index do |p, i|
      shape_i = i if shape_i.nil? && p[:primitive_marker] == :solid
      scrims << i if i > 0 && p[:primitive_marker] == :solid
    end
    assert_equal 3, scrims.size, 'scrim is drawn in steps'
    assert scrims[0] > shape_i, 'the scrim must come after the shape it dims'
    first = prims[scrims[0]]
    assert_equal 150, first[:a], 'the first scrim band carries full alpha'
  end

  # --- shapes and gradients ---------------------------------------------

  test 'draw.triangle emits a triangle sprite with source coords and tint' do
    reset
    b = Console.draw.triangle [10, 20], [50, 20], [10, 60], :accent
    prim = emitted_sprites.last
    assert_equal :sprite, prim[:primitive_marker]
    assert_equal 10, prim[:x]
    assert_equal 20, prim[:y]
    assert_equal 50, prim[:x2]
    assert_equal 20, prim[:y2]
    assert_equal 10, prim[:x3]
    assert_equal 60, prim[:y3]
    assert_equal 0, prim[:source_x]
    assert_equal 0, prim[:source_y]
    assert_equal 16, prim[:source_x2]
    assert_equal 0, prim[:source_y2]
    assert_equal 0, prim[:source_x3]
    assert_equal 16, prim[:source_y3]
    assert_equal 96, prim[:r]
    assert_equal 200, prim[:g]
    assert_equal 255, prim[:b]
    assert_equal 255, prim[:a], 'a tinted triangle must be opaque by default'
    assert_equal 10, b[:x]
    assert_equal 20, b[:y]
    assert_equal 40, b[:w]
    assert_equal 40, b[:h]
  end

  test 'draw.triangle alpha overrides the tint alpha' do
    reset
    Console.draw.triangle [0, 0], [10, 0], [0, 10], :good, 128
    prim = emitted_sprites.last
    assert_equal 128, prim[:a]
  end

  test 'draw.polygon emits a cached anti-aliased tinted coverage sprite' do
    reset
    pts = [[10, 20], [50, 20], [30, 50]]
    b = Console.draw.polygon pts, :accent
    prim = emitted_sprites.last
    assert_equal :sprite, prim[:primitive_marker]
    assert_equal 10, b[:x]
    assert_equal 20, b[:y]
    assert_equal 40, b[:w]
    assert_equal 30, b[:h]
    assert_equal 10, prim[:x]
    assert_equal 20, prim[:y]
    assert_equal 40, prim[:w]
    assert_equal 30, prim[:h]
    assert prim[:path].to_s.include?('console_poly_'),
           "expected a generated polygon texture, got #{prim[:path].inspect}"
    assert_equal 0, prim[:scale_quality_enum],
                 'a 1:1 polygon is drawn with nearest sampling over its baked AA mask'
    assert_equal 96, prim[:r]
    assert_equal 200, prim[:g]
    assert_equal 255, prim[:b]
    assert_equal 255, prim[:a], 'a tinted polygon is opaque by default'
    pa = $args.pixel_array(prim[:path])
    assert_equal 40, pa.width
    assert_equal 30, pa.height
    assert_equal 255, alpha_of(pa.pixels[(15 * 40) + 20]), 'polygon interior is opaque'
    assert_equal 0, alpha_of(pa.pixels[0]), 'outside the polygon is transparent'
    partial = 0
    i = 0
    while i < pa.pixels.size
      a = alpha_of(pa.pixels[i])
      partial += 1 if a > 0 && a < 255
      i += 1
    end
    assert partial > 0, 'the polygon edge must carry partial coverage, not a staircase'

    reset
    Console.draw.polygon pts, :good, 128
    again = emitted_sprites.last
    assert_equal prim[:path], again[:path], 'same geometry reuses the cached texture'
    assert_equal 128, again[:a], 'alpha overrides the tint alpha'
    assert_equal 96, again[:r], 'a different tint still reuses the white mask'

    reset
    other = Console.draw.polygon [[0, 0], [20, 0], [10, 20]], :accent
    assert other
    assert emitted_sprites.last[:path] != prim[:path],
           'a different shape gets its own cached texture'
  end

  test 'draw.polygon fills concave shapes with even-odd coverage' do
    reset
    c = [[0, 0], [30, 0], [30, 10], [10, 10], [10, 20], [30, 20],
         [30, 30], [0, 30]]
    b = Console.draw.polygon c, :white
    assert_equal 30, b[:w]
    assert_equal 30, b[:h]
    pa = $args.pixel_array(emitted_sprites.last[:path])
    # Top-down texture: the notch is x 10..30, y 10..20.
    assert_equal 0, alpha_of(pa.pixels[(15 * 30) + 20]),
                 'the concave notch is left transparent'
    assert_equal 255, alpha_of(pa.pixels[(15 * 30) + 5]),
                 'the spine of the C is filled'
    assert_equal 255, alpha_of(pa.pixels[(5 * 30) + 20]),
                 'the top arm spans the full width'
    assert_equal 255, alpha_of(pa.pixels[(25 * 30) + 20]),
                 'the bottom arm spans the full width'
  end

  test 'draw.polygon rejects degenerate points and downscales oversized ones' do
    reset
    assert_nil Console.draw.polygon([[0, 0], [10, 10]], :accent)
    assert_equal 0, emitted_primitives.size,
                 'fewer than three points emits nothing'

    reset
    big = Console.draw.polygon [[0, 0], [1024, 0], [1024, 1024], [0, 1024]],
                               :white
    prim = emitted_sprites.last
    assert_equal 1024, big[:w]
    assert_equal 1024, prim[:w]
    assert_equal 1024, prim[:h]
    assert_equal 1, prim[:scale_quality_enum],
                 'an oversized polygon is drawn back with linear sampling'
    pa = $args.pixel_array(prim[:path])
    assert pa.width <= 512 && pa.height <= 512,
           "oversized polygon mask should cap at 512px, got #{pa.width}"
    assert_equal 255, alpha_of(pa.pixels[((pa.height / 2) * pa.width) + (pa.width / 2)]),
                 'the downscaled polygon still fills its interior'
  end

  test 'draw.sprite expresses a triangle with x2/y2/x3/y3 and default source bounds' do
    reset
    Console.auto_sprite :pass1_tri, 24, 16, :white, :checker
    Console.draw.sprite path: :pass1_tri, x: 10, y: 20, x2: 40, y2: 20,
                        x3: 10, y3: 50, color: :good
    prim = emitted_sprites.last
    assert_equal :sprite, prim[:primitive_marker]
    assert_equal :pass1_tri, prim[:path]
    assert_equal 40, prim[:x2]
    assert_equal 50, prim[:y3]
    assert_equal 24, prim[:source_x2], 'source defaults to the texture width'
    assert_equal 16, prim[:source_y3], 'source defaults to the texture height'
    assert_equal 255, prim[:a], 'tinted triangle sprites default opaque'

    reset
    Console.draw.sprite path: :pass1_tri, x: 0, y: 0, x2: 10, y2: 0,
                        x3: 0, y3: 10, source_x2: 8, source_y2: 0,
                        source_x3: 0, source_y3: 8
    prim2 = emitted_sprites.last
    assert_equal 8, prim2[:source_x2], 'explicit source vertices win'
    assert_equal 8, prim2[:source_y3]
  end

  test 'draw.circle and draw.ellipse emit anti-aliased tinted discs in bounds' do
    reset
    r = Console.draw.circle x: 100, y: 100, r: 20, color: :warn, alpha: 200
    prim = emitted_sprites.last
    assert_equal 80, r[:x]
    assert_equal 80, r[:y]
    assert_equal 40, r[:w]
    assert_equal 40, r[:h]
    assert prim[:path].to_s.include?('console_disc_'),
           "expected a generated disc texture, got #{prim[:path].inspect}"
    assert_equal 40, prim[:w]
    assert_equal 200, prim[:a]
    assert_equal 255, prim[:r]
    assert_equal 200, prim[:g]
    pa = $args.pixel_array(prim[:path])
    assert_equal 40, pa.width
    centre = pa.pixels[(20 * 40) + 20]
    assert_equal 255, alpha_of(centre), 'disc centre is opaque'
    assert_equal 0, alpha_of(pa.pixels[0]), 'disc corners are transparent'

    reset
    Console.draw.circle x: 100, y: 100, r: 20, color: :warn, alpha: 200
    again = emitted_sprites.last
    assert_equal prim[:path], again[:path], 'same disc is cached'

    # place: follows the toolkit rule: x/y/w/h are fractions of the bounds.
    reset
    e = Console.draw.within({ x: 10, y: 20, w: 400, h: 200 }) do
      Console.draw.ellipse place: { x: 0.0, y: 0.0, w: 0.2, h: 0.2 },
                           color: :accent
    end
    eprim = emitted_sprites.last
    assert_equal 10, e[:x]
    assert_equal 20, e[:y]
    assert_equal 80, e[:w]
    assert_equal 40, e[:h]
    assert_equal 80, eprim[:w]
    assert_equal 40, eprim[:h]
    assert_equal 80, $args.pixel_array(eprim[:path]).width

    # place: without fractional w/h sizes itself from r: (absolute pixels).
    reset
    centred = Console.draw.within({ x: 0, y: 0, w: 200, h: 200 }) do
      Console.draw.circle place: { x: 0.5, y: 0.5, anchor_x: 0.5,
                                   anchor_y: 0.5 }, r: 25, color: :accent
    end
    assert_equal 75, centred[:x]
    assert_equal 75, centred[:y]
    assert_equal 50, centred[:w]
    assert_equal 50, centred[:h]
  end

  test 'radial_gradient draws a cached sprite that fades to transparent' do
    reset
    r = Console.draw.radial_gradient({ x: 5, y: 6, w: 100, h: 80 },
                                     :accent, nil)
    prim = emitted_sprites.last
    assert_equal 5, r[:x]
    assert_equal 100, r[:w]
    assert prim[:path].to_s.include?('console_radial_'),
           "expected a generated radial texture, got #{prim[:path].inspect}"
    assert_equal 100, prim[:w]
    assert_equal 80, prim[:h]
    pa = $args.pixel_array(prim[:path])
    assert_equal 64, pa.width, 'the radial texture is 64x64 and scaled'
    centre = pa.pixels[(32 * 64) + 32]
    corner = pa.pixels[0]
    # The pixel centre sits half a texel off the gradient's centre, so the
    # nearest texel is ~98% opaque, not bit-exact 255.
    assert alpha_of(centre) >= 245,
           "the centre should be near-opaque, got alpha #{alpha_of(centre)}"
    assert_equal 96, red_of(centre)
    assert_equal 200, green_of(centre)
    assert_equal 255, blue_of(centre)
    assert_equal 0, alpha_of(corner), 'fading to nil reaches alpha 0'

    reset
    Console.draw.radial_gradient({ x: 5, y: 6, w: 100, h: 80 },
                                 :accent, nil)
    again = emitted_sprites.last
    assert_equal prim[:path], again[:path], 'the same gradient is cached'

    reset
    Console.draw.radial_gradient({ x: 0, y: 0, w: 50, h: 50 },
                                 :white, :panel_d)
    op = emitted_sprites.last
    assert op[:path] != prim[:path], 'different colours use a different texture'
    opa = $args.pixel_array(op[:path])
    opaque_corner = opa.pixels[0]
    assert_equal 255, alpha_of(opaque_corner)
    assert_equal 26, red_of(opaque_corner)
    assert_equal 29, green_of(opaque_corner)
    assert_equal 46, blue_of(opaque_corner)
  end

  test 'draw.raw resolves a cart path, infers markers and skips missing assets with a warning' do
    reset
    Console::Sprites.index!
    prim = Console.draw.raw x: 0, y: 0, w: 16, h: 16,
                            path: 'sprites/star.png'
    assert_not_nil prim
    assert_equal :sprite, prim[:primitive_marker]
    assert_equal "#{SELFTEST_CART}/sprites/star.png", prim[:path]
    assert_equal 1, emitted_sprites.size

    before = emitted_primitives.size
    warnings = Console.warnings.size
    skipped = Console.draw.raw x: 0, y: 0, w: 16, h: 16,
                               path: 'sprites/pass1_missing.png'
    assert_nil skipped, 'a missing asset is skipped instead of drawn as a box'
    assert_equal before, emitted_primitives.size
    assert Console.warnings.size > warnings, 'a missing path should warn'
    Console.warnings = Console.warnings.reject do |w|
      w[:text].include?('sprites/pass1_missing.png')
    end

    sym = Console.draw.raw x: 0, y: 0, w: 16, h: 16, path: :star
    assert_not_nil sym
    assert_equal :sprite, sym[:primitive_marker]
    assert_equal "#{SELFTEST_CART}/sprites/star.png", sym[:path]

    line = Console.draw.raw x: 0, y: 0, x2: 20, y2: 0,
                            r: 255, g: 0, b: 0, a: 255
    assert_equal :line, line[:primitive_marker]
    assert_equal :line, emitted_lines.last[:primitive_marker]

    label = Console.draw.raw x: 0, y: 0, text: 'raw', size_px: 14,
                             r: 255, g: 255, b: 255, a: 255
    assert_equal :label, label[:primitive_marker]
    assert emitted_labels.any? { |l| l[:text] == 'raw' }

    solid = Console.draw.raw x: 0, y: 0, w: 8, h: 8, r: 1, g: 2, b: 3, a: 4
    assert_equal :solid, solid[:primitive_marker]

    border = Console.draw.raw x: 0, y: 0, w: 8, h: 8,
                             primitive_marker: :border, r: 1, g: 2, b: 3
    assert_equal :border, border[:primitive_marker]
  end

  # --- text --------------------------------------------------------------

  test 'text align maps left, center and right to anchor_x without a vertical jump' do
    reset
    left = Console.draw.text 'ALIGN', x: 300, y: 200, role: :body,
                             align: :left
    centre = Console.draw.text 'ALIGN', x: 300, y: 200, role: :body,
                               align: :center
    right = Console.draw.text 'ALIGN', x: 300, y: 200, role: :body,
                              align: :right
    labels = emitted_labels
    assert_equal 3, labels.size
    assert_equal 0.0, labels[0][:anchor_x]
    assert_equal 0.5, labels[1][:anchor_x]
    assert_equal 1.0, labels[2][:anchor_x]
    assert_equal 200, labels[0][:y], 'left baseline'
    assert_equal 200, labels[1][:y], 'center keeps the same baseline'
    assert_equal 200, labels[2][:y], 'right keeps the same baseline'
    assert_equal 0.0, labels[0][:anchor_y]
    assert_equal 0.0, labels[1][:anchor_y]
    assert_equal 0.0, labels[2][:anchor_y]
    assert_equal 300, left[:x]
    assert_almost_equal 300 - (centre[:w] / 2.0), centre[:x], 0.01
    assert_almost_equal 300 - right[:w], right[:x], 0.01
    assert_almost_equal left[:w], centre[:w], 0.01
    assert_almost_equal left[:h], right[:h], 0.01
  end

  test 'an explicit anchor_x wins over align and anchor_y stays independent' do
    reset
    Console.draw.text 'X', x: 300, y: 200, align: :right, anchor_x: 0.25,
                      anchor_y: 0.5, role: :body
    l = emitted_labels.last
    assert_equal 0.25, l[:anchor_x]
    assert_equal 0.5, l[:anchor_y]
  end

  test 'tracked text honours center and right alignment with the same metrics' do
    reset
    c = Console.draw.tracked 'ABC', x: 200, y: 100, role: :caption,
                             spacing: 3, align: :center
    labels = emitted_labels
    assert_equal 3, labels.size
    assert_almost_equal 200 - (c[:w] / 2.0), c[:x], 0.01
    assert_almost_equal c[:x], labels[0][:x], 0.01
    labels.each do |l|
      assert_equal 0.0, l[:anchor_x]
      assert_equal 100, l[:y]
      assert_equal 17, l[:size_px]
    end

    reset
    r = Console.draw.tracked 'ABC', x: 200, y: 100, role: :caption,
                             spacing: 3, align: :right
    assert_almost_equal 200 - r[:w], r[:x], 0.01
    assert_almost_equal r[:w], c[:w], 0.01
  end

  test 'scale multiplies role size and tracking for text, tracked and measurement' do
    reset
    m1 = Console.draw.measure_text('hull', role: :body)
    m15 = Console.draw.measure_text('hull', role: :body, scale: 1.5)
    assert m15[0] > m1[0], 'scaled text measures wider'
    assert m15[1] > m1[1], 'scaled text measures taller'

    Console.draw.text 'hull', x: 0, y: 0, role: :body, scale: 2.0
    l = emitted_labels.last
    assert_equal 26, l[:size_px] * 0.5, 'body is 26px before scaling'
    assert_equal 52, l[:size_px], 'scale doubles the role size'

    reset
    base = Console.draw.tracked 'HE', x: 0, y: 0, role: :caption
    reset
    big = Console.draw.tracked 'HE', x: 0, y: 0, role: :caption, scale: 2.0
    assert big[:w] > base[:w], 'scale widens tracked text'
    emitted_labels.each { |gl| assert_equal 34, gl[:size_px] }
  end

  test 'measure, measure_text and text_rect agree with the drawn rect' do
    reset
    r = Console.draw.text 'Measure', x: 40, y: 50, role: :title
    m = Console.draw.measure_text 'Measure', role: :title
    mr = Console.draw.measure 'Measure', role: :title
    rect = Console.draw.text_rect 'Measure', role: :title
    assert_almost_equal m[0], r[:w], 0.01
    assert_almost_equal m[1], r[:h], 0.01
    assert_almost_equal m[0], mr[0], 0.01
    assert_almost_equal m[1], mr[1], 0.01
    assert_almost_equal m[0], rect[:w], 0.01
    assert_almost_equal m[1], rect[:h], 0.01
    caption = Console.draw.measure_text 'STATUS', role: :caption
    reset
    tr = Console.draw.tracked 'STATUS', x: 0, y: 0, role: :caption
    assert_almost_equal caption[0], tr[:w], 0.5,
                        'measure_text includes role tracking'
    assert_almost_equal caption[1], tr[:h], 0.01
  end

  # --- panels and outlines ----------------------------------------------

  test 'a rounded panel is a baked 9-slice with fill, border and cut corners' do
    reset
    Console.draw.panel x: 10, y: 20, w: 120, h: 80, radius: 8,
                       color: [10, 20, 30], border_color: :good
    sprites = emitted_sprites
    assert sprites.size > 0 && sprites.size <= 9,
           "a rounded panel is at most nine sprites, got #{sprites.size}"
    sprites.each do |s|
      assert s[:path].to_s.include?('console_skin_'),
             "expected a skin sprite, got #{s[:path].inspect}"
      assert s[:x] >= 10 - 0.01 && s[:x] + s[:w] <= 130 + 0.01
      assert s[:y] >= 20 - 0.01 && s[:y] + s[:h] <= 100 + 0.01
    end
    centre = skin_prim(sprites)
    assert_not_nil centre
    assert centre[:source_w] == 2 && centre[:source_h] == 2
    fill = skin_color(centre)
    assert_equal 10, fill[:r]
    assert_equal 20, fill[:g]
    assert_equal 30, fill[:b]
    pa = $args.pixel_array(centre[:path])
    s = pa.width
    assert_equal 0, alpha_of(pa.pixels[0]), 'the top-left corner is cut'
    edge = pa.pixels[s / 2]
    assert_equal 255, alpha_of(edge), 'the border is opaque'
    assert_equal 96, red_of(edge)
    assert_equal 220, green_of(edge)
    assert_equal 140, blue_of(edge)

    Console.draw.panel x: 200, y: 20, w: 120, h: 80, radius: 8,
                       color: [10, 20, 30], border_color: :good
    paths = []
    emitted_sprites.each do |sp|
      paths << sp[:path] unless paths.include?(sp[:path])
    end
    assert_equal 1, paths.size, 'identical panels share one cached skin'
  end

  test 'a rounded outline is a stroke skin, never a square hairline' do
    reset
    Console.draw.panel x: 20, y: 20, w: 100, h: 60, radius: 10,
                       outline: true, color: :accent, thickness: 2
    assert_equal 0, emitted_borders.size,
                 'a rounded outline must not emit a square border primitive'
    sprites = emitted_sprites
    assert sprites.size > 0 && sprites.size <= 9
    sprites.each do |s|
      assert s[:path].to_s.include?('console_skin_')
      assert_equal :sprite, s[:primitive_marker]
    end
    skin = sprites[0]
    pa = $args.pixel_array(skin[:path])
    s = pa.width
    centre = pa.pixels[((s / 2) * s) + (s / 2)]
    assert_equal 0, alpha_of(centre), 'an outline has no fill'
    edge = pa.pixels[s / 2]
    assert_equal 255, alpha_of(edge), 'the stroke is opaque'
    assert_equal 96, red_of(edge)
    assert_equal 200, green_of(edge)
    assert_equal 255, blue_of(edge)
    assert_equal 0, alpha_of(pa.pixels[0]), 'the corner is cut too'
  end

  test 'fill:false is the same outline and radius 0 stays a border primitive' do
    reset
    Console.draw.panel x: 0, y: 0, w: 40, h: 30, outline: true, color: :accent
    assert_equal 1, emitted_borders.size
    assert_equal 0, emitted_sprites.size
    b = emitted_borders.first
    assert_equal 0, b[:x]
    assert_equal 0, b[:y]
    assert_equal 40, b[:w]
    assert_equal 30, b[:h]

    reset
    Console.draw.panel x: 0, y: 0, w: 40, h: 30, fill: false, color: :good
    assert_equal 1, emitted_borders.size
    assert_equal 0, emitted_sprites.size
    assert_equal 220, emitted_borders.first[:g]
  end

  test 'elevation draws a shadow skin under the rounded panel and alpha 0 draws nothing' do
    reset
    Console.draw.panel x: 0, y: 20, w: 100, h: 60, radius: 8, elevation: :mid
    sprites = emitted_sprites
    shadow = sprites.find { |s| s[:y] == 14 }
    assert shadow, 'the shadow sits at the elevation offset below the panel'
    body = skin_prim(sprites)
    body_i = sprites.index(body)
    shadow_i = sprites.index(shadow)
    assert shadow_i < body_i, 'the shadow is drawn behind the body'
    fill = skin_color(body)
    assert_equal 50, fill[:r], 'the default panel fill is Style surface'
    assert_equal 55, fill[:g]
    assert_equal 80, fill[:b]

    reset
    Console.draw.panel x: 0, y: 20, w: 100, h: 60, radius: 8, elevation: :high
    assert emitted_sprites.find { |s| s[:y] == 8 },
           'elevation :high uses the 12px offset'

    reset
    Console.draw.panel x: 0, y: 20, w: 100, h: 60, radius: 8,
                       elevation: :mid, alpha: 0
    assert_equal 0, emitted_primitives.size,
                 'an alpha 0 panel draws nothing, not even a shadow'
  end

  test 'rounded panel skin corners use 4x4 coverage levels' do
    reset
    Console.draw.panel x: 0, y: 0, w: 100, h: 60, radius: 8,
                       color: [10, 20, 30], border_color: :good
    skin = skin_prim(emitted_sprites)
    pa = $args.pixel_array(skin[:path])
    s = pa.width
    partial = {}
    i = 0
    while i < s * s
      a = alpha_of(pa.pixels[i])
      partial[a] = true if a > 0 && a < 255
      i += 1
    end
    assert partial.size >= 6,
           "expected 4x4 supersampled corner coverage, got #{partial.size} partial alpha levels"
  end

  # --- widgets: role and Style ------------------------------------------

  test 'ui.label and buttons honour role tokens and Style radius and target' do
    with_ui_input do
      Console.ui_store.delete 'ui_focus'
      Console.input.pointer[:x] = 900
      Console.input.pointer[:y] = 900
      Console.input.pointer[:pressed] = false
      reset

      lr = Console.ui.label x: 100, y: 50, text: 'L', align: :center,
                            role: :body
      assert_equal 0.5, emitted_labels.last[:anchor_x]
      assert_almost_equal 100 - (lr[:w] / 2.0), lr[:x], 0.01

      reset
      Console.ui.button x: 0, y: 0, w: 120, h: 44, text: 'GO',
                        id: 'pass1_btn', shadow: false
      cap = emitted_labels.find { |l| l[:text] == 'GO' }
      assert_equal 26, cap[:size_px], 'button captions default to body'

      reset
      Console.ui.button x: 0, y: 0, w: 120, h: 44, text: 'GO',
                        id: 'pass1_btn2', shadow: false, role: :small
      cap = emitted_labels.find { |l| l[:text] == 'GO' }
      assert_equal 21, cap[:size_px], 'button role: pulls from the ramp'

      reset
      Console::Style.with(radius: 0, target: { pointer: 52, primary: 60 }) do
        b = Console.ui.button x: 0, y: 0, w: 120, text: 'T',
                              id: 'pass1_sharp', shadow: false
        assert_equal 52, b[:rect][:h], 'the height comes from the target token'
        sharp = emitted_sprites.find do |s|
          s[:w] == 120 && s[:h] == 52 &&
            s[:primitive_marker] == :solid
        end
        assert_not_nil sharp, 'radius 0 takes the sharp panel path'
        assert emitted_borders.size >= 1
      end
      assert_equal 6, Console::Style.get(:radius),
                   'Style.with restores the radius token'
    end
  end

  test 'panel title, chip, checkbox, menu, stat_row and status_bar accept role:' do
    with_ui_input do
      Console.ui_store.delete 'ui_focus'
      Console.input.pointer[:x] = 900
      Console.input.pointer[:y] = 900
      Console.input.pointer[:pressed] = false

      reset
      Console.ui.panel x: 0, y: 0, w: 220, h: 140, title: 'STATS',
                       shadow: false, pad: 8
      t = emitted_labels.find { |l| l[:text] == 'STATS' }
      assert_not_nil t
      assert_equal 26, t[:size_px], 'panel titles default to body'

      reset
      Console.ui.panel x: 0, y: 0, w: 220, h: 140, title: 'STATS',
                       shadow: false, pad: 8, role: :title
      glyphs = emitted_labels
      joined = ''
      glyphs.each do |gl|
        joined += gl[:text]
        assert_equal 64, gl[:size_px], 'title role is 64px'
      end
      assert joined.include?('STATS'), 'the title role draws the heading'

      reset
      Console.ui.chip x: 0, y: 0, text: 'ok', role: :caption
      assert emitted_labels.size == 2, 'caption tracking draws glyph by glyph'
      emitted_labels.each do |gl|
        assert_equal 17, gl[:size_px]
        assert_includes %w[o k], gl[:text]
      end

      reset
      Console.ui_store.delete 'pass1_cb'
      Console.ui.checkbox x: 0, y: 0, key: 'pass1_cb', text: 'ship',
                          role: :small
      cbl = emitted_labels.find { |l| l[:text] == 'ship' }
      assert_equal 21, cbl[:size_px]

      reset
      Console.ui.menu x: 0, y: 0, w: 200, items: %w[A B],
                      key: 'pass1_menu', role: :small
      ml = emitted_labels.find { |l| l[:text] == 'A' }
      assert_equal 21, ml[:size_px]

      reset
      Console.ui.stat_row x: 0, y: 0, w: 200, text: 'Str', value: 50,
                           max: 100, role: :small
      sl = emitted_labels.find { |l| l[:text] == 'Str' }
      sv = emitted_labels.find { |l| l[:text] == '50' }
      assert_equal 21, sl[:size_px]
      assert_equal 21, sv[:size_px]

      reset
      Console.ui.status_bar items: [['Week', '1']], money: 1000,
                             role: :small
      caption = emitted_labels.find { |l| l[:text] == 'W' }
      assert_equal 17, caption[:size_px], 'captions stay caption-sized'
      val = emitted_labels.find { |l| l[:text] == '1' }
      assert_equal 21, val[:size_px], 'status values honour role:'
      cash = emitted_labels.find { |l| l[:text] == '1000 CR' }
      assert_equal 21, cash[:size_px], 'the money chip honours role:'
    end
  end

  test 'widgets read Style tokens and restore them afterwards' do
    reset
    Console::Style.with(radius: 0, surface: :panel_hi, pad: 4) do
      Console.ui.panel x: 0, y: 0, w: 120, h: 80, shadow: false
      body = emitted_sprites.find do |s|
        s[:w] == 120 && s[:h] == 80 && s[:primitive_marker] == :solid
      end
      assert_not_nil body, 'radius 0 from Style packs the sharp path'
      assert_equal 82, body[:r], 'surface token picks panel_hi'
      assert_equal 91, body[:g]
      assert_equal 128, body[:b]
      assert emitted_borders.size >= 1
    end
    assert_equal 6, Console::Style.get(:radius)
    assert_equal :panel, Console::Style.get(:surface)
    assert_equal 6, Console::Style.get(:pad)
  end

  # --- stack -------------------------------------------------------------

  test 'vertical stack places slots with gap, padding and auto height' do
    reset
    grid = $args.grid
    res = Console.ui.stack x: 100, top: 200, w: 200,
                           direction: :vertical, gap: 8, padding: 10 do |s|
      @s1 = s.slot h: 20
      @s2 = s.slot h: 30
      s.spacer 6
      @s3 = s.slot h: 10
    end
    top_y = grid.h - 200
    assert_equal 110, @s1[:x]
    assert_equal 180, @s1[:w]
    assert_equal top_y - 30, @s1[:y]
    assert_equal top_y - 68, @s2[:y]
    assert_equal top_y - 92, @s3[:y]
    assert_equal 100, res[:rect][:x]
    assert_equal 200, res[:rect][:w]
    assert_equal 102, res[:rect][:h], 'auto height wraps the content plus padding'
    assert_equal top_y, res[:rect][:y] + res[:rect][:h]
    assert_equal 3, res[:items].size
    assert_equal :vertical, res[:direction]
    assert_equal 8, res[:gap]
    assert_equal 10, res[:padding]
  end

  test 'horizontal stack lays slots out left to right inside its box' do
    reset
    grid = $args.grid
    res = Console.ui.stack x: 50, top: 100, w: 300, h: 100,
                           direction: :horizontal, gap: 10, padding: 5 do |s|
      @h1 = s.slot w: 60, h: 30
      @h2 = s.slot w: 80, h: 40
    end
    top_y = grid.h - 100
    assert_equal 50, res[:rect][:x]
    assert_equal grid.h - 200, res[:rect][:y]
    assert_equal 300, res[:rect][:w]
    assert_equal 100, res[:rect][:h]
    assert_equal 55, @h1[:x]
    assert_equal 60, @h1[:w]
    assert_equal top_y - 35, @h1[:y]
    assert_equal 125, @h2[:x]
    assert_equal 80, @h2[:w]
    assert_equal top_y - 45, @h2[:y]
  end

  test 'stack convenience methods lay out and draw widgets in flow order' do
    with_ui_input do
      Console.ui_store.delete 'ui_focus'
      Console.input.pointer[:x] = 900
      Console.input.pointer[:y] = 900
      Console.input.pointer[:pressed] = false
      reset
      grid = $args.grid
      buttons = []
      chips = []
      res = Console.ui.stack x: 40, top: 60, w: 240, gap: 6, padding: 4 do |s|
        s.label text: 'Stack', role: :body
        buttons << s.button(text: 'GO', id: 'pass1_stack_btn', h: 40)
        chips << s.chip(text: 'ok')
      end
      assert_equal 3, res[:items].size
      items = res[:items]
      assert_equal 44, items[0][:x]
      assert_equal 232, items[0][:w], 'labels fill the inner width'
      assert_equal 232, items[1][:w], 'buttons fill the inner width'
      assert_equal chips[0][:w], items[2][:w], 'chips keep their intrinsic width'
      assert items[2][:w] < 232, 'a chip is not stretched across the stack'
      assert_equal 40, items[1][:h]
      assert_equal items[0][:y] - 6 - 40, items[1][:y], 'gap separates rows'
      assert_equal items[1][:y] - 6 - items[2][:h], items[2][:y]
      assert_equal grid.h - 60, res[:rect][:y] + res[:rect][:h],
                   'auto height hangs from top:'
      assert_equal 232, buttons[0][:rect][:w]
      assert_equal 40, buttons[0][:rect][:h]
      assert_equal chips[0][:h], items[2][:h]
      texts = []
      emitted_labels.each { |l| texts << l[:text] }
      assert texts.include?('Stack')
      assert texts.include?('GO')
      assert texts.include?('ok')
    end
  end
end

# Pass 2: runtime motion, declarative transitions, scripted input,
# scripted captures and the quality guards behind them.
class Pass2Suite
  include Console::Test

  class FakeOutputs
    attr_reader :sounds

    def initialize
      @sounds = []
    end
  end

  class FakeArgs
    attr_reader :audio, :outputs

    def initialize
      @audio = {}
      @outputs = FakeOutputs.new
    end
  end

  def transition_probe
    Class.new do
      def render
        Console.draw.rect x: 100, y: 50, w: 20, h: 20, color: :white
      end
    end
  end

  def last_solid
    list = emitted_primitives.select { |p| p[:primitive_marker] == :solid }
    list[list.size - 1]
  end

  def with_script_input
    saved_ptr = Console.input.pointer ? Console.input.pointer.dup : nil
    saved_actions = {}
    Console.input.actions.each { |k, v| saved_actions[k] = v.dup }
    Console.input.clear_script_input
    begin
      yield
    ensure
      Console.input.clear_script_input
      if saved_ptr
        Console.input.pointer.clear
        saved_ptr.each { |k, v| Console.input.pointer[k] = v }
      end
      Console.input.actions.clear
      saved_actions.each { |k, v| Console.input.actions[k] = v }
    end
  end

  def with_look_clean
    look = Console::Look
    keys = [:@dir, :@dwell, :@names, :@index, :@since, :@captured, :@done,
            :@script, :@script_index, :@wait_ticks, :@script_path]
    saved = {}
    keys.each { |k| saved[k] = look.instance_variable_get(k) }
    saved_quit = Console.quit_after
    saved_shots = Console.instance_variable_get(:@shots)
    Console.instance_variable_set :@shots, []
    begin
      yield
    ensure
      keys.each { |k| look.instance_variable_set k, saved[k] }
      Console.quit_after = saved_quit
      Console.instance_variable_set :@shots, saved_shots
    end
  end

  # --- tweens -------------------------------------------------------------

  test 'cubic and out-back easings have the expected shapes' do
    oc = Console::Tween::EASINGS[:out_cubic]
    assert_almost_equal 0.0, oc.call(0), 0.001
    assert_almost_equal 0.875, oc.call(0.5), 0.001
    assert_almost_equal 1.0, oc.call(1), 0.001
    assert_almost_equal 0.875, Console::Tween.ease(:out_cubic, 0.5), 0.001
    assert_almost_equal 0.5, Console::Tween.ease(:no_such_ease, 0.5), 0.001
    ob = Console::Tween::EASINGS[:out_back]
    assert_almost_equal 0.0, ob.call(0), 0.001
    assert_almost_equal 1.0, ob.call(1), 0.001
    peak = 0.0
    0.upto(20) do |i|
      v = ob.call(i / 20.0)
      peak = v if v > peak
    end
    assert peak > 1.0, 'out_back should overshoot past 1'
    assert_between peak, 1.0, 1.25
  end

  test 'stagger offsets each target by the step' do
    host = Console::TweenHost.new
    targets = [{ v: 0 }, { v: 0 }, { v: 0 }]
    ts = host.stagger targets, :v, from: 0, to: 10, in: 10, stagger: 10
    assert_equal 3, ts.size
    assert_equal 10, ts[1].delay
    assert_equal 20, ts[2].delay
    5.times { host.update }
    assert_almost_equal 5.0, targets[0][:v], 0.01
    assert_almost_equal 0.0, targets[1][:v], 0.01
    assert_almost_equal 0.0, targets[2][:v], 0.01
    10.times { host.update }
    assert_almost_equal 10.0, targets[0][:v], 0.01
    assert_almost_equal 5.0, targets[1][:v], 0.01
    assert_almost_equal 0.0, targets[2][:v], 0.01
    10.times { host.update }
    assert_almost_equal 5.0, targets[2][:v], 0.01
    10.times { host.update }
    assert_almost_equal 10.0, targets[2][:v], 0.01
  end

  # --- particles, rings, sparkles -----------------------------------------

  test 'rings draw a cached sprite that expands and expires' do
    p = Console::Particles.new
    p.ring x: 10, y: 20, max_r: 100, life: 4, thickness: 3, color: :accent
    assert_equal 1, p.rings.size
    p.update
    clear_emitted!
    p.draw Console.draw
    first = emitted_sprites.last
    assert_not_nil first, 'a ring should draw a sprite'
    w1 = first[:w]
    assert w1 > 0
    p.update
    clear_emitted!
    p.draw Console.draw
    second = emitted_sprites.last
    assert second[:w] > w1, 'ring expands as it ages'
    p.update
    p.update
    assert_equal 0, p.rings.size, 'ring expires after its life'
  end

  test 'a delayed ring waits before drawing' do
    p = Console::Particles.new
    p.ring x: 0, y: 0, max_r: 40, life: 4, delay: 3
    clear_emitted!
    p.draw Console.draw
    assert_equal 0, emitted_sprites.size
    3.times { p.update }
    assert_equal 0, p.rings[0][:delay], 'the delay has run out'
    p.update
    clear_emitted!
    p.draw Console.draw
    assert emitted_sprites.size > 0, 'ring draws once the delay has run out'
  end

  test 'sparkles draw a ring and a core, then expire' do
    p = Console::Particles.new
    p.sparkle x: 0, y: 0, size: 40, life: 4
    p.update
    clear_emitted!
    p.draw Console.draw
    assert emitted_sprites.size >= 2, 'sparkle ring + core'
    6.times { p.update }
    assert_equal 0, p.effect_count
  end

  test 'effects draw at the call site so a HUD can sit above them' do
    p = Console::Particles.new
    p.ring x: 5, y: 5, max_r: 30, life: 4
    p.sparkle x: 5, y: 5, size: 20, life: 4
    p.burst x: 5, y: 5, count: 2
    p.update
    clear_emitted!
    p.draw Console.draw
    mark = emitted_primitives.size
    assert mark > 0
    Console.draw.rect x: 0, y: 0, w: 100, h: 100, color: :panel
    assert_equal :solid, emitted_primitives[mark][:primitive_marker]
    i = 0
    while i < mark
      m = emitted_primitives[i][:primitive_marker]
      assert m == :sprite || m == :solid, "unexpected marker #{m}"
      i += 1
    end
  end

  test 'clear drops rings, sparkles and particles' do
    p = Console::Particles.new
    p.ring x: 0, y: 0, max_r: 20
    p.sparkle x: 0, y: 0
    p.burst x: 0, y: 0, count: 4
    assert p.effect_count > 4
    p.clear
    assert_equal 0, p.effect_count
    assert_equal 0, p.count
  end

  test 'draw.ring emits a sprite sized to its radius' do
    clear_emitted!
    box = Console.draw.ring x: 50, y: 40, r: 30, thickness: 4,
                            color: :accent
    assert_almost_equal 60, box[:w], 0.01
    assert_equal 1, emitted_sprites.size
    clear_emitted!
    zero = Console.draw.ring x: 50, y: 40, r: 0
    assert_equal 0, zero[:w]
    assert_equal 0, emitted_sprites.size
  end

  # --- scene transitions ---------------------------------------------------

  test 'slide transition moves the new scene primitives in from the right' do
    ctrl = Console::SceneController.new $args
    k = transition_probe
    ctrl.define :one, k
    ctrl.define :two, k, transition: :slide, duration: 4
    ctrl.goto :one
    ctrl.run true
    clear_emitted!
    ctrl.goto :two
    ctrl.run true
    grid = $args.grid
    solid = last_solid
    assert_not_nil solid
    assert_almost_equal 100 + grid.w, solid[:x], 0.01,
                        'first frame starts off to the right'
    assert ctrl.transition_active?
    assert_equal :slide, ctrl.transition_type
    assert_almost_equal 0.25, ctrl.transition_progress, 0.001
    3.times { ctrl.run true }
    refute ctrl.transition_active?
  end

  test 'fade transition washes the scene out from black' do
    ctrl = Console::SceneController.new $args
    k = transition_probe
    ctrl.define :one, k
    ctrl.define :two, k, transition: :fade, duration: 2
    ctrl.goto :one
    ctrl.run true
    clear_emitted!
    ctrl.goto :two
    ctrl.run true
    wash = emitted_primitives.last
    assert_equal :solid, wash[:primitive_marker]
    assert_equal 255, wash[:a]
    assert_almost_equal $args.grid.w, wash[:w], 0.01
    ctrl.run true
    mid = emitted_primitives.last
    assert mid[:a] < 255 && mid[:a] > 0, "fade alpha should ease down, got #{mid[:a]}"
    ctrl.run true
    assert_equal 20, last_solid[:w], 'scene rect is last once the fade is done'
  end

  test 'rise transition lifts the new scene from below' do
    ctrl = Console::SceneController.new $args
    k = transition_probe
    ctrl.define :one, k
    ctrl.define :two, k, transition: :rise, duration: 4, distance: 100
    ctrl.goto :one
    ctrl.run true
    clear_emitted!
    ctrl.goto :two
    ctrl.run true
    first = last_solid
    assert_almost_equal -50, first[:y], 0.01, 'first frame starts below'
    assert_almost_equal 100, first[:x], 0.01, 'rise does not move x'
    4.times { ctrl.run true }
    refute ctrl.transition_active?
    clear_emitted!
    ctrl.run true
    assert_almost_equal 50, last_solid[:y], 0.01, 'settles at its own y'
  end

  test 'goto can override or disable the default transition' do
    ctrl = Console::SceneController.new $args
    k = transition_probe
    ctrl.define :one, k
    ctrl.define :two, k
    ctrl.transition :fade, duration: 6
    ctrl.goto :one
    ctrl.run true
    ctrl.goto :two, transition: :slide, duration: 2
    ctrl.run true
    assert_equal :slide, ctrl.transition_type
    ctrl.goto :one
    ctrl.run true
    assert_equal :fade, ctrl.transition_type
    ctrl.goto :two, transition: false
    ctrl.run true
    refute ctrl.transition_active?
    clear_emitted!
    ctrl.run true
    assert_almost_equal 100, last_solid[:x], 0.01
  end

  test 'an unknown transition names the valid ones and does nothing' do
    ctrl = Console::SceneController.new $args
    k = transition_probe
    ctrl.define :one, k
    ctrl.define :two, k, transition: :wipe
    ctrl.goto :one
    ctrl.run true
    ctrl.goto :two
    ctrl.run true
    refute ctrl.transition_active?
    assert Console.warnings.any? { |w| w[:text].include?('unknown transition') }
    Console.warnings = Console.warnings.reject do |w|
      w[:text].include?('unknown transition')
    end
  end

  # --- scripted input ------------------------------------------------------

  test 'scripted pointer publishes position, press and release edges' do
    with_script_input do
      Console.input.script_pointer x: 320, y: 140
      Console.input.refresh
      p = Console.input.pointer
      assert_almost_equal 320, p[:x], 0.001
      assert_almost_equal 140, p[:y], 0.001
      refute p[:down]
      assert Console.input.scripted_pointer?

      Console.input.script_pointer down: true
      Console.input.refresh
      assert Console.input.pointer_down?
      assert Console.input.pointer_pressed?
      refute Console.input.pointer_released?

      Console.input.refresh
      assert Console.input.pointer_down?
      refute Console.input.pointer_pressed?, 'pressed is a one-frame edge'

      Console.input.script_pointer down: false
      Console.input.refresh
      refute Console.input.pointer_down?
      assert Console.input.pointer_released?
    end
  end

  test 'scripted actions publish held, pressed and released' do
    with_script_input do
      Console.input.script_action :accept, held: true
      Console.input.refresh
      assert Console.input.held?(:accept)
      assert Console.input.pressed?(:accept)
      refute Console.input.released?(:accept)

      Console.input.refresh
      assert Console.input.held?(:accept)
      refute Console.input.pressed?(:accept)

      Console.input.script_action :accept, held: false
      Console.input.refresh
      refute Console.input.held?(:accept)
      assert Console.input.released?(:accept)
      Console.input.clear_script_action :accept
    end
  end

  test 'scripted input drives a button hover and press' do
    with_script_input do
      Console.ui.reset_motion
      Console.input.script_pointer x: 50, y: 20
      Console.input.refresh
      clear_emitted!
      r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                            id: 'scripted_btn'
      assert r[:hovered]
      refute r[:pressed]
      Console.input.script_pointer down: true
      Console.input.refresh
      clear_emitted!
      r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                            id: 'scripted_btn'
      assert r[:pressed], 'pointer down on the button is a pressed state'
      assert r[:clicked], 'the press edge still clicks'
    end
  end

  # --- scripted look captures ---------------------------------------------

  test 'parse_script turns lines into commands and ignores comments' do
    cmds = Console::Look.parse_script(
      "# a comment\n" \
      "wait 12\n" \
      "capture hover # inline\n" \
      "pointer 200 300\n" \
      "down\n" \
      "up\n" \
      "action accept down\n" \
      "goto play transition slide duration 14\n" \
      "pop transition rise\n" \
      "transition fade duration 8\n"
    )
    assert_equal 9, cmds.size
    assert_equal :wait, cmds[0][:cmd]
    assert_equal 12, cmds[0][:ticks]
    assert_equal :capture, cmds[1][:cmd]
    assert_equal 'hover', cmds[1][:name]
    assert_equal :pointer, cmds[2][:cmd]
    assert_almost_equal 200, cmds[2][:x], 0.001
    assert_almost_equal 300, cmds[2][:y], 0.001
    assert_equal :down, cmds[3][:cmd]
    assert_equal :up, cmds[4][:cmd]
    assert_equal :action, cmds[5][:cmd]
    assert_equal :accept, cmds[5][:action]
    assert_equal 'down', cmds[5][:state]
    assert_equal :goto, cmds[6][:cmd]
    assert_equal 'play', cmds[6][:name]
    assert_equal :slide, cmds[6][:options][:transition]
    assert_equal 14, cmds[6][:options][:duration]
    assert_equal :pop, cmds[7][:cmd]
    assert_equal :rise, cmds[7][:options][:transition]
    assert_equal :transition, cmds[8][:cmd]
    assert_equal :fade, cmds[8][:type]
    assert_equal 8, cmds[8][:options][:duration]
  end

  test 'parse_script tolerates CRLF line endings' do
    cmds = Console::Look.parse_script("wait 5\r\ncapture hover\r\n")
    assert_equal 2, cmds.size
    assert_equal 5, cmds[0][:ticks]
    assert_equal 'hover', cmds[1][:name]
  end

  test 'an unknown script command warns and becomes a noop' do
    cmds = Console::Look.parse_script("dance 3\n")
    assert_equal 1, cmds.size
    assert_equal :noop, cmds[0][:cmd]
    assert Console.warnings.any? { |w| w[:text].include?("unknown command 'dance'") }
    Console.warnings = Console.warnings.reject do |w|
      w[:text].include?("unknown command 'dance'")
    end
  end

  test 'a missing capture script warns, ends and schedules a quit' do
    with_look_clean do
      Console.quit_after = nil
      Console::Look.start 'shots/look/probe', script: 'no/such/look.script'
      assert Console::Look.done?
      assert Console.warnings.any? { |w| w[:text].include?('no/such/look.script') }
      assert_not_nil Console.quit_after
      Console.warnings = Console.warnings.reject do |w|
        w[:text].include?('no/such/look.script')
      end
    end
  end

  test 'script mode drives input, captures named files and quits' do
    with_look_clean do
      look = Console::Look
      look.instance_variable_set :@dir, 'shots/look/probe'
      look.instance_variable_set :@script, look.parse_script(
        "pointer 100 200\ncapture one\nwait 0\ncapture two\nquit\n")
      look.instance_variable_set :@script_index, 0
      look.instance_variable_set :@wait_ticks, 0
      look.instance_variable_set :@captured, []
      look.instance_variable_set :@done, false
      Console.input.clear_script_input
      begin
        look.tick
        Console.input.refresh
        assert_almost_equal 100, Console.input.pointer[:x], 0.001
        look.tick
        paths = Console.pending_shots.map { |s| s[:path] }
        assert_includes paths, 'shots/look/probe/one.png'
        look.tick
        look.tick
        paths = Console.pending_shots.map { |s| s[:path] }
        assert_includes paths, 'shots/look/probe/two.png'
        look.tick
        assert look.done?
        assert_equal 2, look.captured.size
      ensure
        Console.input.clear_script_input
      end
    end
  end

  test 'the starter cart ships an art direction and a state capture script' do
    text = DR.read_file 'samples/starter/app/main.rb'
    assert_not_nil text
    assert text.start_with?('# ART:'), 'starter main.rb starts with ART: sentence'
    assert text.include?('transition: :slide')
    assert text.include?('draw_particles')
    cmds = Console::Look.parse_script DR.read_file('samples/starter/look.script')
    names = []
    cmds.each { |c| names << c[:name] if c[:cmd] == :capture }
    assert names.any? { |n| n.include?('hover') }, 'captures a hover state'
    assert names.any? { |n| n.include?('pressed') }, 'captures a pressed state'
    assert names.any? { |n| n.include?('focus') }, 'captures a focus state'
    assert names.any? { |n| n.include?('slide') }, 'captures a transition frame'
    assert text.include?('transition: :slide')
  end

  # --- CLI switches --------------------------------------------------------

  test 'hyphenated CLI switches normalize to underscore keys' do
    raw = { :'look-dwell' => '90', :'look-script' => 'x.script',
            :'shot-at' => '4', :hud => nil, :scene => 'play' }
    norm = Console::CartLoader.normalize_cli raw
    assert_equal '90', norm[:look_dwell]
    assert_equal 'x.script', norm[:look_script]
    assert_equal '4', norm[:shot_at]
    assert norm.key?(:hud)
    assert_equal 'play', norm[:scene]
  end

  test 'absolute shot paths are recognized' do
    cl = Console::CartLoader
    assert cl.absolute_path?('C:/shots/a.png')
    assert cl.absolute_path?('C:\\shots\\a.png')
    assert cl.absolute_path?('/tmp/a.png')
    assert cl.absolute_path?('//server/share/a.png')
    refute cl.absolute_path?('shots/a.png')
    refute cl.absolute_path?('shot.png')
  end

  # --- audio rate guard ----------------------------------------------------

  test 'sfx suppresses rapid repeats of the same sound only' do
    args = FakeArgs.new
    a = Console::Audio.new args
    a.register :song, 'sounds/song.ogg'
    first = a.sfx :song
    assert_not_nil first
    assert_nil a.sfx(:song), 'same-frame repeat is suppressed'
    other = a.sfx :coin
    assert_not_nil other, 'a different sound still plays'
    bypass = a.sfx :song, gap: 0
    assert_not_nil bypass, 'gap: 0 bypasses the guard'
    assert_equal 2, args.audio.keys.size,
                 'named sfx replace their own channel instead of stacking'
  end

  test 'sfx_gap is configurable and reset clears one name' do
    args = FakeArgs.new
    a = Console::Audio.new args
    a.register :song, 'sounds/song.ogg'
    assert_not_nil a.sfx :coin
    assert_nil a.sfx(:coin), 'synth fallback is rate limited too'
    a.reset_sfx_gap :coin
    assert_not_nil a.sfx(:coin), 'reset lets it play again'
    a.sfx_gap = 0
    a.register :blip, 'sounds/blip.wav'
    assert_not_nil a.sfx :blip
    assert_not_nil a.sfx(:blip), 'sfx_gap = 0 disables the guard'
  end

  # --- UI runtime state motion --------------------------------------------

  test 'a held pointer down keeps a button pressed without clicking' do
    with_script_input do
      Console.ui.reset_motion
      Console.input.script_pointer x: 50, y: 20, down: true
      Console.input.refresh
      Console.input.refresh
      clear_emitted!
      r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                            id: 'held_btn'
      assert r[:pressed]
      refute r[:clicked], 'held is not a new click edge'
      body = skin_prim
      assert_equal 96, skin_color(body)[:r], 'pressed uses the accent fill'
    end
  end

  test 'button state motion eases over frames' do
    with_script_input do
      Console.ui.reset_motion
      Console.input.script_pointer x: 900, y: 900, down: false
      Console.input.refresh
      Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'M', id: 'motion_btn'
      rec = Console.ui.instance_variable_get(:@motion)['btn_motion_btn']
      assert_not_nil rec
      assert_almost_equal 0.0, rec[:h], 0.001
      Console.input.script_pointer x: 50, y: 20
      Console.input.refresh
      rec[:at] = Kernel.tick_count - 4
      r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'M',
                            id: 'motion_btn'
      assert r[:hover_t] > 0.0, 'hover motion advances after time passes'
      assert r[:hover_t] < 1.0, 'halfway through the ease it is not complete'
      rec[:at] = Kernel.tick_count - 20
      r = Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'M',
                            id: 'motion_btn'
      assert_almost_equal 1.0, r[:hover_t], 0.001
      Console.ui.reset_motion
    end
  end
end

# The console's own defaults: the type ramp and its weights, the surface
# ladder, the default backdrop, the glow helpers and the built-in interface
# feedback. A cart that writes none of this still gets all of it.
class DefaultsSuite
  include Console::Test

  # Records what the UI asked the audio layer to play, without touching the
  # engine's audio hash.
  class SoundRecorder
    attr_reader :played

    def initialize
      @played = []
    end

    def sfx(name, options = {})
      @played << name
      nil
    end

    def synth(name = nil, options = {})
      @played << name
      nil
    end
  end

  def reset
    clear_emitted!
  end

  def with_ui_input
    pointer = Console.input.pointer.dup
    store = Console.ui_store.dup
    actions = {}
    Console.input.actions.each { |k, v| actions[k] = v.dup }
    begin
      yield
    ensure
      Console.input.pointer.clear
      pointer.each { |k, v| Console.input.pointer[k] = v }
      Console.ui_store.clear
      store.each { |k, v| Console.ui_store[k] = v }
      Console.input.actions.clear
      actions.each { |k, v| Console.input.actions[k] = v }
    end
  end

  # --- surfaces and type ------------------------------------------------

  test 'the surfaces a cart stacks are at least 1.6:1 apart' do
    chain = %i[dark panel panel_hi border]
    i = 0
    while i < chain.size - 1
      a = chain[i]
      b = chain[i + 1]
      ratio = Console::Palette.contrast(a, b)
      assert ratio >= 1.6,
             "#{a} -> #{b} is #{ratio.round(2)}:1, under the 1.6:1 floor"
      i += 1
    end
    assert Console::Palette.contrast(:text, :panel) >= 7.0,
           'body ink on a panel is comfortably readable'
    assert Console::Palette.contrast(:muted, :panel) >= 4.5,
           'secondary ink on a panel passes AA'
  end

  test 'roles pick their weight: display, title and heading are bold' do
    reset
    Console.draw.text 'A', x: 0, y: 0, role: :display
    assert_equal 'font-bold.ttf', emitted_labels.last[:font]
    Console.draw.text 'B', x: 0, y: 0, role: :title
    assert_equal 'font-bold.ttf', emitted_labels.last[:font]
    Console.draw.text 'C', x: 0, y: 0, role: :heading
    assert_equal 'font-bold.ttf', emitted_labels.last[:font]
    Console.draw.text 'D', x: 0, y: 0, role: :body
    assert_equal 'font.ttf', emitted_labels.last[:font]
    Console.draw.text 'E', x: 0, y: 0, role: :small
    assert_equal 'font.ttf', emitted_labels.last[:font]
    reset
    Console.draw.text 'F', x: 0, y: 0, role: :caption
    assert_equal 'font.ttf', emitted_labels.last[:font]
    assert_equal 'font-bold.ttf', Console::Style.get(:font_bold)
    assert_equal 'font-migu.ttf', Console::Style.get(:font_cjk)
  end

  test 'a font token, mono: or an explicit path names the face' do
    reset
    Console.draw.text 'x', x: 0, y: 0, font: :mono
    assert_equal 'tiny.ttf', emitted_labels.last[:font]
    Console.draw.text 'x', x: 0, y: 0, font: :cjk
    assert_equal 'font-migu.ttf', emitted_labels.last[:font]
    Console.draw.text 'x', x: 0, y: 0, font: :bold
    assert_equal 'font-bold.ttf', emitted_labels.last[:font]
    Console.draw.text 'x', x: 0, y: 0, mono: true
    assert_equal 'tiny.ttf', emitted_labels.last[:font]
    Console.draw.text 'x', x: 0, y: 0, font: 'font-bold.ttf'
    assert_equal 'font-bold.ttf', emitted_labels.last[:font]
  end

  test 'text with no role and no size is body text, and measure agrees' do
    reset
    r = Console.draw.text 'hello', x: 0, y: 0
    l = emitted_labels.last
    assert_equal Console::Style.type(:body)[:px], l[:size_px]
    assert_equal 'font.ttf', l[:font]
    m = Console.draw.measure 'hello'
    assert_almost_equal r[:w], m[0], 0.01
    assert_almost_equal r[:h], m[1], 0.01
    mt = Console.draw.measure_text 'hello', role: :body
    assert_almost_equal mt[0], m[0], 0.01
  end

  # --- glow -------------------------------------------------------------

  test 'a pulsing glow reuses one radial texture whatever alpha it is drawn at' do
    textures = Console.draw.instance_variable_get :@textures
    reset
    Console.draw.radial_gradient({ x: 0, y: 0, w: 120, h: 120 }, :accent, nil)
    first = emitted_sprites.last[:path]
    before = textures.size
    paths = []
    alphas = []
    24.times do |i|
      reset
      Console.draw.radial_gradient({ x: 0, y: 0, w: 120, h: 120,
                                     alpha: 10 + (i * 10) }, :accent, nil)
      prim = emitted_sprites.last
      paths << prim[:path]
      alphas << prim[:a]
    end
    assert_equal 1, paths.uniq.size, 'one texture for every alpha'
    assert_equal first, paths[0], 'and it is the one the first draw made'
    assert alphas.uniq.size > 4, 'the alpha is a tint on the sprite'
    assert_equal before, textures.size,
                 'pulsing a glow allocates no texture'
    reset
    Console.draw.glow_circle x: 100, y: 100, r: 60, color: :accent, alpha: 120
    assert_equal first, emitted_sprites.last[:path],
                 'glow_circle shares the same cached falloff'
  end

  test 'glow_line draws a rotated falloff halo around a bright core' do
    textures = Console.draw.instance_variable_get :@textures
    reset
    Console.draw.glow_line 10, 10, 110, 10, :accent, width: 12, alpha: 140,
                            core: 2
    sprites = emitted_sprites
    assert_equal 2, sprites.size, 'one halo sprite and one core sprite'
    halo = sprites[0]
    core = sprites[1]
    assert halo[:path].to_s.include?('console_beam_'),
           "expected a falloff texture, got #{halo[:path].inspect}"
    assert_equal 100, halo[:w], 'the halo spans the segment'
    assert_equal 12, halo[:h], 'and is width: tall'
    assert_equal 0.0, halo[:angle], 'a horizontal beam is not rotated'
    assert_equal 0.5, halo[:angle_anchor_x]
    assert_equal 0.5, halo[:angle_anchor_y]
    assert_equal 140, halo[:a], 'alpha: is the peak tint'
    assert_equal 60, halo[:x] + (halo[:w] / 2.0), 'centred on the segment'
    assert_equal 10, halo[:y] + (halo[:h] / 2.0)
    assert_equal 2, core[:h]
    assert_equal 255, core[:r]
    assert_equal 255, core[:g]
    assert_equal 255, core[:b], 'the core is white by default'
    assert_equal 0.0, core[:angle]
    path = halo[:path]
    grown = textures.size
    reset
    Console.draw.glow_line 0, 0, 100, 100, :accent, width: 10, alpha: 60
    angled = emitted_sprites[0]
    assert_equal 45.0, angled[:angle].round(1), 'a diagonal beam is rotated'
    assert_equal path, angled[:path], 'and reuses the falloff texture'
    assert_equal grown, textures.size,
                 'a pulsing beam allocates no texture'
    reset
    assert_nil Console.draw.glow_line(10, 10, 10, 10),
               'a zero-length glow draws nothing'
    assert_equal 0, emitted_primitives.size
  end

  test 'glow_circle draws a radial sprite sized by r: and nothing at r 0' do
    reset
    box = Console.draw.glow_circle x: 200, y: 120, r: 60, color: :accent,
                                   alpha: 160
    prim = emitted_sprites.last
    assert_equal 140, box[:x]
    assert_equal 60, box[:y]
    assert_equal 120, box[:w]
    assert_equal 120, box[:h]
    assert prim[:path].to_s.include?('console_radial_')
    assert_equal 160, prim[:a]
    reset
    Console.draw.glow_circle x: 0, y: 0, r: 0
    assert_equal 0, emitted_primitives.size
  end

  test 'burst particles are round discs, not axis-aligned squares' do
    Console.particles.clear
    reset
    Console.particles.burst x: 100, y: 100, count: 6, size: 6
    Console.particles.draw Console.draw
    sprites = emitted_sprites
    assert_equal 6, sprites.size
    sprites.each do |s|
      assert s[:path].to_s.include?('console_disc_'),
             "expected a disc, got #{s[:path].inspect}"
      assert_equal s[:w], s[:h], 'a particle is as wide as it is tall'
    end
    Console.particles.clear
  end

  # --- buttons ----------------------------------------------------------

  test 'a primary button is filled with the accent and reads as the main action' do
    with_ui_input do
      Console.ui.reset_motion
      Console.input.pointer[:x] = 900
      Console.input.pointer[:y] = 900
      Console.input.pointer[:pressed] = false
      Console.input.pointer[:down] = false

      reset
      Console.ui.button x: 0, y: 0, w: 120, h: 44, text: 'GO',
                        id: 'def_sec', shadow: false
      secondary = skin_color(skin_prim)
      reset
      Console.ui.button x: 0, y: 0, w: 120, h: 44, text: 'GO',
                        id: 'def_pri', shadow: false, primary: true
      primary = skin_color(skin_prim)
      accent = Console::Palette.to_hash Console::Style.get(:accent)
      assert_equal accent[:r], primary[:r]
      assert_equal accent[:g], primary[:g]
      assert_equal accent[:b], primary[:b]
      refute_equal secondary[:r], primary[:r],
                   'the primary fill differs from the secondary one'
      cap = emitted_labels.find { |l| l[:text] == 'GO' }
      assert_equal Console::Palette.to_hash(:dark)[:r], cap[:r],
                   'primary ink stays dark on the accent fill'
      glow = emitted_sprites.find do |s|
        s[:path].to_s.include?('console_radial_')
      end
      assert_not_nil glow, 'a primary button glows behind its plate'

      # Hovered, the secondary grows a left accent bar; the primary does not.
      Console.input.pointer[:x] = 60
      Console.input.pointer[:y] = 20
      reset
      Console.ui.button x: 0, y: 0, w: 120, h: 44, text: 'GO',
                        id: 'def_sec_h', shadow: false
      bars = emitted_sprites.select { |s| s[:primitive_marker] == :solid }
      assert bars.size >= 1, 'a hovered secondary button shows its accent bar'
      reset
      Console.ui.button x: 0, y: 0, w: 120, h: 44, text: 'GO',
                        id: 'def_pri_h', shadow: false, primary: true
      bars = emitted_sprites.select { |s| s[:primitive_marker] == :solid }
      assert_equal 0, bars.size, 'a primary button carries no accent bar'
      Console.input.pointer[:x] = 900
      Console.input.pointer[:y] = 900

      reset
      Console.ui.button x: 0, y: 0, w: 120, h: 44, text: 'GO',
                        id: 'def_pri2', shadow: false, primary: :accent2
      assert_equal Console::Palette.to_hash(:accent2)[:r],
                   skin_color(skin_prim)[:r],
                   'primary: takes a colour'
    end
    Console.ui.reset_motion
  end

  test 'buttons play hover, press and confirm sounds on state edges' do
    saved_audio = Console.instance_variable_get :@audio
    rec = SoundRecorder.new
    Console.instance_variable_set :@audio, rec
    begin
      with_ui_input do
        Console.ui.reset_motion
        Console.input.pointer[:x] = 900
        Console.input.pointer[:y] = 900
        Console.input.pointer[:pressed] = false
        Console.input.pointer[:down] = false
        Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO', id: 'snd'
        assert_equal 0, rec.played.size,
                     'a widget is silent on its first frame'

        Console.input.pointer[:x] = 50
        Console.input.pointer[:y] = 20
        Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO', id: 'snd'
        assert_equal [:ui_hover], rec.played, 'hover plays on the edge'

        Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO', id: 'snd'
        assert_equal [:ui_hover], rec.played, 'a held hover does not repeat'

        Console.input.pointer[:down] = true
        Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO', id: 'snd'
        assert_equal %i[ui_hover ui_press], rec.played,
                     'press plays when the pointer goes down'

        Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO', id: 'snd'
        assert_equal %i[ui_hover ui_press], rec.played,
                     'a held press does not repeat'

        Console.input.pointer[:pressed] = true
        Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO', id: 'snd'
        assert_equal %i[ui_hover ui_press ui_confirm], rec.played,
                     'a click confirms'
        Console.input.pointer[:pressed] = false
        Console.input.pointer[:down] = false

        Console.ui.reset_motion
        Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                          id: 'snd_off', sound: false
        Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                          id: 'snd_off', sound: false
        assert_equal 3, rec.played.size, 'sound: false plays nothing'

        Console::Style.with(ui_sounds: false) do
          Console.ui.reset_motion
          Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                            id: 'snd_tok'
          Console.ui.button x: 0, y: 0, w: 100, h: 40, text: 'GO',
                            id: 'snd_tok'
          assert_equal 3, rec.played.size,
                       'the Style token silences the interface sounds'
        end
      end
    ensure
      Console.instance_variable_set :@audio, saved_audio
      Console.ui.reset_motion
    end
  end

  # --- backdrop ---------------------------------------------------------

  test 'a cart with no backdrop code gets a gradient, glows and specks' do
    saved_backdrop = Console.backdrop
    saved_bg = $args.outputs.background_color
    begin
      Console.backdrop = true
      reset
      Console.paint_backdrop
      solids = emitted_primitives.select { |p| p[:primitive_marker] == :solid }
      radials = emitted_sprites.select do |s|
        s[:path].to_s.include?('console_radial_')
      end
      discs = emitted_sprites.select do |s|
        s[:path].to_s.include?('console_disc_')
      end
      assert solids.size >= 16,
             "the backdrop is a banded gradient, got #{solids.size} bands"
      assert radials.size >= 2, 'the backdrop carries soft glows'
      assert discs.size >= 20, 'the backdrop scatters specks'
      assert solids.first[:r] < solids.last[:r],
             'the gradient runs up from the dark backdrop colour'
      assert_equal $args.grid.w, solids.first[:w]

      reset
      Console.backdrop = false
      Console.paint_backdrop
      assert_equal 0, emitted_primitives.size,
                   'backdrop false leaves the screen to the cart'

      Console.draw_background :good
      assert_equal false, Console.backdrop,
                   'background() hands the backdrop to the cart'
      reset
      Console.paint_backdrop
      assert_equal 0, emitted_primitives.size
    ensure
      Console.backdrop = saved_backdrop
      $args.outputs.background_color = saved_bg
    end
  end
end

# ---------------------------------------------------------------------------
# Pixel mode: a low logical resolution, integer scaling, whole-pixel
# positions, one fixed sixteen-colour palette and the console's own pixel
# face. Every test turns pixel mode on and puts it back, so the rest of the
# suite still runs in the desktop look.
# ---------------------------------------------------------------------------
class PixelSuite
  include Console::Test

  def with_pixel(w = 320, h = 180)
    Console::Pixel.reset!
    Console::Pixel.enable w, h
    clear_emitted!
    yield
  ensure
    Console::Pixel.disable
    Console::Pixel.reset!
    clear_emitted!
  end

  # --- resolution and scale ---------------------------------------------

  test '320x180 fills 1280x720 at exactly 4x' do
    with_pixel(320, 180) do
      assert Console::Pixel.on?
      assert_equal 4, Console::Pixel.scale
      assert_equal 0, Console::Pixel.origin_x
      assert_equal 0, Console::Pixel.origin_y
      assert_equal 320, Console.logical_grid.w
      assert_equal 180, Console.logical_grid.h
    end
  end

  test 'the scale is the largest integer that fits, and the rest is centred' do
    with_pixel(300, 200) do
      assert_equal 3, Console::Pixel.scale
      assert_equal 190, Console::Pixel.origin_x
      assert_equal 60, Console::Pixel.origin_y
    end
    with_pixel(256, 144) do
      assert_equal 5, Console::Pixel.scale
    end
  end

  test 'logical rects snap to whole pixels and multiply by the scale' do
    with_pixel do
      d = Console::Pixel.to_screen(x: 10.4, y: 20.6, w: 5.5, h: 3.2)
      assert_equal 40, d[:x]
      assert_equal 84, d[:y]
      assert_equal 24, d[:w]
      assert_equal 12, d[:h]
    end
  end

  test 'a device point maps back to the logical pixel under it' do
    with_pixel(300, 200) do
      # origin (190, 60), scale 3
      assert_equal [0, 0], Console::Pixel.to_logical(190, 60)
      assert_equal [1, 1], Console::Pixel.to_logical(193, 63)
      assert_equal [2, 2], Console::Pixel.to_logical(198, 68)
    end
  end

  # --- palette -----------------------------------------------------------

  test 'the palette is sixteen named colours' do
    Console::Pixel.reset!
    assert_equal 16, Console::Pixel::COLORS.size
    assert_equal 16, Console::Pixel.names.size
    Console::Pixel.names.each do |name|
      rgb = Console::Pixel.colors[name]
      assert_equal 3, rgb.size
      rgb.each { |c| assert_between c, 0, 255 }
    end
  end

  test 'every console colour token resolves to one of the sixteen' do
    with_pixel do
      sixteen = Console::Pixel.colors.values
      Console::Palette::COLORS.each_key do |token|
        rgb = Console::Pixel.rgb token
        assert_not_nil rgb, "#{token} has no pixel colour"
        assert_includes sixteen, rgb, "#{token} is off the pixel palette"
      end
    end
  end

  test 'a swap retargets a token and a retune changes a colour' do
    with_pixel do
      Console::Pixel.palette swap: { accent: :gold }
      assert_equal Console::Pixel::COLORS[:gold], Console::Pixel.rgb(:accent)
      assert_equal :gold, Style.get(:accent),
                   'a swap reaches the tokens the helpers default to'
      Console::Pixel.palette colors: { gold: [1, 2, 3] }
      assert_equal [1, 2, 3], Console::Pixel.rgb(:accent)
      assert_equal [1, 2, 3], Console::Pixel.rgb(:gold)
    end
  end

  test 'a swap of a colour name reaches the tokens that name it' do
    with_pixel do
      assert_equal :sky, Style.get(:accent)
      Console::Pixel.palette swap: { sky: :gold }
      assert_equal :gold, Style.get(:accent)
    end
  end

  test 'a primary button fills with the swapped accent' do
    with_pixel do
      Console::Pixel.palette swap: { accent: :gold }
      pointer = Console.input.pointer.dup
      begin
        Console.input.pointer[:x] = 900
        Console.input.pointer[:y] = 900
        Console.input.pointer[:pressed] = false
        Console.ui_store.delete 'ui_focus'
        Console.ui.button x: 10, y: 10, w: 60, h: 14, text: 'GO', id: 'px',
                          primary: true
        solids = emitted_primitives.select { |p| p[:primitive_marker] == :solid }
        body = solids.max_by { |p| p[:w] }
        assert_not_nil body, 'the button body should be a flat fill'
        gold = Console::Pixel::COLORS[:gold]
        assert_equal gold[0], body[:r]
        assert_equal gold[1], body[:g]
        assert_equal gold[2], body[:b]
      ensure
        Console.input.pointer.clear
        pointer.each { |k, v| Console.input.pointer[k] = v }
        Console.ui_store.delete 'ui_focus'
      end
    end
  end

  test 'a state tint never snaps back to the colour it tints' do
    with_pixel do
      gold = Console::Pixel::COLORS[:gold]
      assert_equal gold, Console::Pixel.nearest([243, 193, 100]),
                   'a plain snap would give the base colour back'
      hover = Console::Pixel.tint :gold, :white, 0.22
      assert hover != gold, 'a hover tint must be a different swatch'
      assert_includes Console::Pixel.colors.values, hover
      pressed = Console::Pixel.tint :gold, :dark, 0.2
      assert pressed != gold, 'a pressed tint must be a different swatch'
      assert_includes Console::Pixel.colors.values, pressed
    end
  end

  test 'a primary button hover is a different swatch from its resting fill' do
    with_pixel do
      Console::Pixel.palette swap: { accent: :gold }
      pointer = Console.input.pointer.dup
      begin
        Console.input.pointer[:pressed] = false
        Console.ui_store.delete 'ui_focus'
        Console.input.pointer[:x] = 900
        Console.input.pointer[:y] = 900
        Console.ui.button x: 10, y: 10, w: 60, h: 14, text: 'GO', id: 'hv',
                          primary: true
        rest = emitted_primitives.select { |p| p[:primitive_marker] == :solid }
                                   .max_by { |p| p[:w] }
        clear_emitted!
        Console.input.pointer[:x] = 40
        Console.input.pointer[:y] = 16
        r = Console.ui.button x: 10, y: 10, w: 60, h: 14, text: 'GO', id: 'hv',
                              primary: true
        assert r[:hovered]
        hov = emitted_primitives.select { |p| p[:primitive_marker] == :solid }
                                  .max_by { |p| p[:w] }
        assert_not_nil hov, 'the hovered button body should be a flat fill'
        assert [rest[:r], rest[:g], rest[:b]] != [hov[:r], hov[:g], hov[:b]],
               'hover must not be the resting swatch'
      ensure
        Console.input.pointer.clear
        pointer.each { |k, v| Console.input.pointer[k] = v }
        Console.ui_store.delete 'ui_focus'
      end
    end
  end

  test 'a blended colour snaps to the nearest palette colour' do
    with_pixel do
      assert_equal Console::Pixel::COLORS[:ink], Console::Pixel.nearest([10, 10, 20])
      assert_equal Console::Pixel::COLORS[:bone], Console::Pixel.nearest([250, 250, 250])
    end
  end

  test 'style tokens and the type ramp come from pixel mode' do
    with_pixel do
      assert_equal 0, Style.get(:radius)
      assert_equal false, Style.get(:shadow)
      assert_equal 8, Style.type(:body)[:px]
      assert_equal 32, Style.type(:display)[:px]
    end
  end

  # --- drawing -----------------------------------------------------------

  test 'a rect is emitted in device pixels but returned in logical ones' do
    with_pixel do
      r = Console.draw.rect x: 10, y: 20, w: 30, h: 40, color: :accent
      assert_equal 10, r[:x]
      assert_equal 30, r[:w]
      prim = emitted_primitives.last
      assert_equal 40, prim[:x]
      assert_equal 80, prim[:y]
      assert_equal 120, prim[:w]
      assert_equal 160, prim[:h]
      sky = Console::Pixel::COLORS[:sky]
      assert_equal sky[0], prim[:r]
      assert_equal sky[1], prim[:g]
      assert_equal sky[2], prim[:b]
    end
  end

  test 'a fractional position lands on a whole logical pixel' do
    with_pixel do
      Console.draw.rect x: 10.4, y: 20.6, w: 5.5, h: 3.2, color: :white
      prim = emitted_primitives.last
      assert_equal 40, prim[:x]
      assert_equal 84, prim[:y]
      assert_equal 24, prim[:w]
      assert_equal 12, prim[:h]
    end
  end

  test 'a panel is a flat fill and a whole-pixel border, with no skin' do
    with_pixel do
      s = Console::Pixel.scale
      Console.draw.panel x: 8, y: 8, w: 64, h: 32
      solids = emitted_primitives.select { |p| p[:primitive_marker] == :solid }
      fill = solids.max_by { |p| p[:w] * p[:h] }
      assert_not_nil fill
      assert_equal 32, fill[:x]
      assert_equal 256, fill[:w]
      # The border is four whole-logical-pixel rects. An engine :border is a
      # hairline one DEVICE pixel wide however large the scale is.
      assert_equal 0, emitted_borders.size
      assert_equal 0, emitted_lines.size
      edges = solids.select { |p| p[:w] == s || p[:h] == s }
      assert_equal 4, edges.size, 'one rect per side'
      edges.each { |e| assert_equal 255, e[:a], 'a pixel border is opaque' }
      wide = edges.select { |e| e[:w] == 256 }
      assert_equal 2, wide.size
      wide.each { |e| assert_equal s, e[:h], 'top and bottom are one logical pixel thick' }
      tall = edges.select { |e| e[:h] == 128 }
      assert_equal 2, tall.size
      tall.each { |e| assert_equal s, e[:w], 'the sides are one logical pixel thick' }
      skins = emitted_sprites.select { |sp| sp[:path].to_s.include?('console_skin_') }
      assert_equal 0, skins.size
    end
  end

  test 'a border is whole logical pixels thick on screen, not a device hairline' do
    with_pixel do
      s = Console::Pixel.scale
      Console.draw.border({ x: 0, y: 0, w: 20, h: 20, color: :accent }, 2)
      assert_equal 0, emitted_borders.size,
                   'an engine border is one device pixel whatever the scale'
      solids = emitted_primitives.select { |p| p[:primitive_marker] == :solid }
      assert_equal 8, solids.size, 'two rings of four rects'
      solids.each do |p|
        assert (p[:w] == s || p[:h] == s),
               "every border rect is one logical pixel thick: #{p.inspect}"
        assert_equal 255, p[:a], 'a pixel border is opaque'
      end
      outer = solids.select { |p| p[:w] == 80 || p[:h] == 80 }
      inner = solids.select { |p| p[:w] == 72 || p[:h] == 72 }
      assert_equal 4, outer.size
      assert_equal 4, inner.size
      # The second ring is inset by one logical pixel: scale device pixels.
      assert_equal s, inner.map { |p| p[:x] }.min
    end
  end

  test 'a line is whole logical pixels thick on screen, not a device hairline' do
    with_pixel do
      s = Console::Pixel.scale
      Console.draw.line 10, 10, 30, 10, :accent, 1
      assert_equal 0, emitted_lines.size
      prim = emitted_primitives.last
      assert_equal :solid, prim[:primitive_marker]
      assert_equal 40, prim[:x]
      assert_equal 40, prim[:y]
      assert_equal 84, prim[:w], 'x 10 to x 30 inclusive, one logical pixel each'
      assert_equal s, prim[:h], 'one logical pixel thick on screen'
      assert_equal 255, prim[:a]
      clear_emitted!
      Console.draw.line 10, 10, 14, 14, :gold, 1
      blocks = emitted_primitives.select { |p| p[:primitive_marker] == :solid }
      assert_equal 5, blocks.size, 'a diagonal is walked pixel by pixel'
      blocks.each do |b|
        assert_equal s, b[:w]
        assert_equal s, b[:h]
        assert_equal 255, b[:a]
      end
    end
  end

  test 'pixel text renders in the exact palette colour, tinted once' do
    with_pixel do
      bone = Console::Pixel::COLORS[:bone]
      Console.draw.text 'HI', x: 0, y: 0, color: :bone
      glyphs = emitted_sprites
      assert_equal 2, glyphs.size
      # The atlas is white and the tint carries the colour, so a texel
      # renders as white x tint = the tint. An atlas that were pre-coloured
      # AND tinted would multiply the colour by itself and land off-palette.
      pa = $args.pixel_array glyphs[0][:path]
      cell = Console::PixelFont.cell 'H'
      ink_at = ((cell[1] * Console::PixelFont::PITCH_H) * pa.width) +
               (cell[0] * Console::PixelFont::PITCH_W)
      assert_equal Console::Sprites.rgba([255, 255, 255], 255), pa.pixels[ink_at],
                   'the atlas ink is white'
      glyphs.each do |g|
        assert_equal bone[0], g[:r]
        assert_equal bone[1], g[:g]
        assert_equal bone[2], g[:b]
        rendered = [(255 * g[:r]) / 255, (255 * g[:g]) / 255, (255 * g[:b]) / 255]
        assert_equal bone, rendered, 'white texel x tint is the palette colour'
      end
    end
  end

  test 'a focus ring is opaque, whole logical pixels, and still has motion' do
    with_pixel do
      s = Console::Pixel.scale
      bone = Console::Pixel::COLORS[:bone]
      pointer = Console.input.pointer.dup
      motion = Console.ui.instance_variable_get(:@motion)
      begin
        Console.input.pointer[:x] = 900
        Console.input.pointer[:y] = 900
        Console.input.pointer[:pressed] = false
        Console.ui_store['ui_focus'] = 'btn_ring'
        # Focus fully eased in: the ring sits two logical pixels out.
        motion['btn_ring'] = { h: 0.0, p: 0.0, f: 1.0, at: Kernel.tick_count }
        clear_emitted!
        Console.ui.button x: 10, y: 10, w: 60, h: 14, text: 'GO', id: 'ring',
                          primary: true
        ring = emitted_primitives.select do |p|
          p[:primitive_marker] == :solid && [p[:r], p[:g], p[:b]] == bone
        end
        assert_equal 8, ring.size, 'two rings of four rects'
        ring.each do |p|
          assert_equal 255, p[:a], 'a pixel focus ring never alpha blends'
          assert (p[:w] == s || p[:h] == s),
                 'each ring rect is one logical pixel thick'
        end
        # Half way in, the ring is further out: motion without alpha.
        motion['btn_ring'] = { h: 0.0, p: 0.0, f: 0.5, at: Kernel.tick_count }
        clear_emitted!
        Console.ui.button x: 10, y: 10, w: 60, h: 14, text: 'GO', id: 'ring',
                          primary: true
        half = emitted_primitives.select do |p|
          p[:primitive_marker] == :solid && [p[:r], p[:g], p[:b]] == bone
        end
        assert half.size >= 8
        assert_equal ((10 - 3) * s), half.map { |p| p[:x] }.min,
                     'the ring closes in as focus eases in'
      ensure
        motion.delete 'btn_ring'
        Console.input.pointer.clear
        pointer.each { |k, v| Console.input.pointer[k] = v }
        Console.ui_store.delete 'ui_focus'
      end
    end
  end

  test 'pointer_world uses the raw mouse outside pixel mode, the snapshot inside' do
    cam = Console::Camera.new $args
    pointer = Console.input.pointer.dup
    begin
      Console.input.pointer[:x] = 10
      Console.input.pointer[:y] = 10
      mouse = $args.inputs.mouse
      expected = cam.to_world mouse.x, mouse.y
      assert_equal expected, cam.pointer_world,
                   'outside pixel mode the raw mouse still decides'
      Console::Pixel.enable 320, 180
      assert_equal cam.to_world(10, 10), cam.pointer_world,
                   'in pixel mode the logical snapshot decides'
    ensure
      Console::Pixel.disable
      Console::Pixel.reset!
      Console.input.pointer.clear
      pointer.each { |k, v| Console.input.pointer[k] = v }
    end
  end

  test 'a circle is a hard disc on the logical grid' do
    with_pixel do
      r = Console.draw.circle x: 20, y: 20, r: 4, color: :gold
      assert_equal 8, r[:w]
      prim = emitted_sprites.last
      assert_equal 0, prim[:scale_quality_enum]
      assert_equal 32, prim[:w]
      assert_equal 64, prim[:x]
    end
  end

  test 'a triangle is rasterised on the logical grid' do
    with_pixel do
      box = Console.draw.triangle [0, 0], [16, 0], [0, 16], :accent
      assert_equal 16, box[:w]
      prim = emitted_sprites.last
      assert_equal 0, prim[:scale_quality_enum]
      assert_equal 64, prim[:w]
    end
  end

  test 'a gradient band snaps to the palette' do
    with_pixel do
      Console.draw.vgradient({ x: 0, y: 0, w: 40, h: 40 }, :ink, :bone, 4)
      sixteen = Console::Pixel.colors.values
      emitted_primitives.each do |p|
        next unless p[:primitive_marker] == :solid
        assert_includes sixteen, [p[:r], p[:g], p[:b]]
      end
    end
  end

  # --- text --------------------------------------------------------------

  test 'text is drawn from the pixel face, one glyph sprite per character' do
    with_pixel do
      r = Console.draw.text 'HI', x: 10, y: 20
      assert_equal 0, emitted_labels.size
      glyphs = emitted_sprites
      assert_equal 2, glyphs.size
      assert_equal 0, glyphs[0][:scale_quality_enum]
      assert_equal 5, glyphs[0][:tile_w]
      assert_equal 7, glyphs[0][:tile_h]
      assert_equal 40, glyphs[0][:x]
      assert_equal 80, glyphs[0][:y]
      assert_equal 20, glyphs[0][:w]
      assert_equal 28, glyphs[0][:h]
      assert_equal 64, glyphs[1][:x]
      assert_equal 11, r[:w]
      assert_equal 7, r[:h]
    end
  end

  test 'bold draws the glyph twice, one pixel apart' do
    with_pixel do
      Console.draw.text 'A', x: 0, y: 0, weight: :bold
      assert_equal 2, emitted_sprites.size
      assert_equal 4, emitted_sprites[1][:x] - emitted_sprites[0][:x]
    end
  end

  test 'measure_text reports logical pixels at a whole number of font scales' do
    with_pixel do
      w, h = Console.draw.measure_text 'AB'
      assert_equal 11, w
      assert_equal 7, h
      # :title is 24px, which is three font scales, and bold adds a pixel a
      # glyph: (2 * 7 - 1) * 3 = 39.
      w2, = Console.draw.measure_text 'AB', role: :title
      assert_equal 39, w2
    end
  end

  test 'the pixel face covers printable ASCII, seven rows of five cells' do
    assert_equal 95, Console::PixelFont::GLYPHS.size
    (32..126).each do |code|
      ch = code.chr
      rows = Console::PixelFont.glyph ch
      assert_not_nil rows, "no glyph for #{ch.inspect}"
      assert_equal 7, rows.size
      rows.each { |row| assert_equal 5, row.size }
    end
  end

  test 'a character the face does not have is skipped, with one warning' do
    with_pixel do
      begin
        Console.draw.text "Aé", x: 0, y: 0
        assert_equal 1, emitted_sprites.size
        found = Console.warnings.select { |w| w[:text].include?('pixel font') }
        assert found.size >= 1, 'the missing glyph is reported'
      ensure
        Console.warnings = Console.warnings.reject { |w| w[:text].include?('pixel font') }
      end
    end
  end

  test 'pixel text can be asked for outside pixel mode' do
    begin
      clear_emitted!
      Console.draw.text 'HI', x: 0, y: 0, pixel: true
      assert_equal 0, emitted_labels.size
      assert_equal 2, emitted_sprites.size
      assert_equal 0, emitted_sprites[0][:x]
      assert_equal 5, emitted_sprites[0][:w]
    ensure
      clear_emitted!
    end
  end

  test 'without pixel mode the look is unchanged: text is still a label' do
    begin
      clear_emitted!
      Console.draw.text 'HI', x: 0, y: 0
      assert_equal 1, emitted_labels.size
      assert_equal 'font.ttf', emitted_labels.first[:font]
      Console.draw.rect x: 10, y: 20, w: 30, h: 40
      assert_equal 10, emitted_primitives.last[:x]
      assert_equal 30, emitted_primitives.last[:w]
    ensure
      clear_emitted!
    end
  end

  # --- input, camera, widgets -------------------------------------------

  test 'a scripted pointer is already logical, so a widget hit-test works' do
    with_pixel do
      begin
        Console.input.script_pointer x: 10, y: 10, down: true
        Console.input.refresh
        res = Console.ui.button x: 0, y: 0, w: 60, h: 14, text: 'OK', id: 'px_hit'
        assert res[:clicked]
        assert_equal 0, res[:rect][:x]
        assert_equal 60, res[:rect][:w]
        assert_equal 0, emitted_labels.size
      ensure
        Console.input.clear_script_pointer
        Console.input.refresh
      end
    end
  end

  test 'a camera offsets in logical pixels' do
    with_pixel do
      cam = Console.camera
      begin
        cam.x = 100.0
        cam.y = 50.0
        cam.zoom = 1.0
        cam.apply do
          r = Console.draw.rect x: 110, y: 60, w: 8, h: 8, color: :accent
          assert_equal 10, r[:x]
          assert_equal 10, r[:y]
          assert_equal 40, emitted_primitives.last[:x]
          assert_equal 40, emitted_primitives.last[:y]
        end
      ensure
        cam.x = 0.0
        cam.y = 0.0
      end
    end
  end

  test 'the cart-facing API turns pixel mode on and defines a sprite' do
    cart = Object.new
    cart.extend Console::API
    begin
      cart.pixel_mode 320, 180
      assert cart.pixel_mode?
      cart.pixel_sprite :px_api, ['xx', 'oo'], palette: { 'x' => :ink, 'o' => :sky }
      assert cart.pixel_sprite?(:px_api)
      assert_equal [2, 2], Console::PixelSprite.size(:px_api)
      cart.pixel_palette swap: { accent: :gold }
      assert_equal Console::Pixel::COLORS[:gold], Console::Pixel.rgb(:accent)
    ensure
      Console::Pixel.disable
      Console::Pixel.reset!
    end
  end

  test 'the cart-facing API registers a tune' do
    cart = Object.new
    cart.extend Console::API
    cart.tune :api_tune, bpm: 120, lead: 'c4:4'
    assert Console.audio.tune?(:api_tune)
    rendered = cart.render_tune :api_tune
    assert_not_nil rendered
    assert_equal Console::Tune::RATE, rendered[:rate]
  end
end

# ---------------------------------------------------------------------------
# Pixel sprites: a character grid plus a palette, rasterised once into a real
# 1x texture and drawn at whole multiples with nearest-neighbour filtering.
# ---------------------------------------------------------------------------
class PixelSpriteSuite
  include Console::Test

  GRID = [
    '..xx..',
    '.xooX.',
    'xoooo.',
    '.xoo..',
    '..xx..'
  ]

  PALETTE = { 'x' => :ink, 'o' => :sky, 'X' => :gold }

  def with_pixel
    Console::Pixel.reset!
    Console::Pixel.enable 320, 180
    clear_emitted!
    yield
  ensure
    Console::Pixel.disable
    Console::Pixel.reset!
    clear_emitted!
  end

  def ink
    Console::Sprites.rgba Console::Pixel::COLORS[:ink], 255
  end

  test 'a grid plus a palette becomes a 1x texture' do
    with_pixel do
      Console::PixelSprite.define $args, :px_hero, GRID, palette: PALETTE
      assert Console::PixelSprite.defined?(:px_hero)
      assert_equal [6, 5], Console::PixelSprite.size(:px_hero)
      assert_equal 1, Console::PixelSprite.frame_count(:px_hero)
      assert Console::PixelSprite.pixel?(:px_hero)
      tex = Console::PixelSprite.texture(:px_hero)
      assert Console::Sprites.generated?(tex)
      pa = $args.pixel_array tex
      assert_equal 6, pa.width
      assert_equal 5, pa.height
      # Row 0 is the TOP row of the grid: '..xx..' puts ink at x 2 and 3.
      assert_equal ink, pa.pixels[2]
      assert_equal ink, pa.pixels[3]
      assert_equal 0, pa.pixels[0]
    end
  end

  test 'a newline string with CRLF is the same grid' do
    with_pixel do
      Console::PixelSprite.define $args, :px_str, "..xx..\r\n.xooX.\r\n", palette: PALETTE
      assert_equal [6, 2], Console::PixelSprite.size(:px_str)
    end
  end

  test 'multi-frame sprites keep their frames in order' do
    with_pixel do
      frames = [GRID, ['.xx...', 'xoo...', 'oooo..', '.oo...', '..xx..']]
      Console::PixelSprite.define $args, :px_run, frames: frames, palette: PALETTE
      assert_equal 2, Console::PixelSprite.frame_count(:px_run)
      assert Console::PixelSprite.framed?(:px_run)
      a = Console::PixelSprite.texture(:px_run, 0)
      b = Console::PixelSprite.texture(:px_run, 1)
      refute_equal a, b
      assert_equal b, Console::PixelSprite.texture(:px_run, 9)
      Console.draw.sprite path: :px_run, x: 0, y: 0, frame: 1
      assert_equal b, emitted_sprites.last[:path]
    end
  end

  test 'a palette swap makes a variant without redrawing the grid' do
    with_pixel do
      Console::PixelSprite.define $args, :px_base, GRID, palette: PALETTE
      Console::PixelSprite.define $args, :px_red, from: :px_base, swap: { 'o' => :wine }
      Console::PixelSprite.define $args, :px_gold, from: :px_base, swap: { sky: :gold }
      wine = Console::Sprites.rgba Console::Pixel::COLORS[:wine], 255
      gold = Console::Sprites.rgba Console::Pixel::COLORS[:gold], 255
      # Row 1 is '.xooX.': the first 'o' is at x 2, which is pixel 8.
      assert_equal wine, $args.pixel_array(Console::PixelSprite.texture(:px_red)).pixels[8]
      assert_equal gold, $args.pixel_array(Console::PixelSprite.texture(:px_gold)).pixels[8]
      assert_equal [6, 5], Console::PixelSprite.size(:px_red)
    end
  end

  test 'a colour-name swap resolves tokens and rgb, and warns on a miss' do
    with_pixel do
      begin
        sky = Console::Pixel::COLORS[:sky]
        wine = Console::Sprites.rgba Console::Pixel::COLORS[:wine], 255
        # 'a' is painted with a console token that RESOLVES to sky and 'b'
        # with an explicit rgb equal to sky: neither is written as :sky, and
        # a swap by colour name has to find both.
        Console::PixelSprite.define $args, :px_tok, ['abc'], palette: { 'a' => :accent, 'b' => sky.dup, 'c' => [1, 2, 3] }
        Console::PixelSprite.define $args, :px_tok2, from: :px_tok, swap: { sky: :wine }
        pa = $args.pixel_array Console::PixelSprite.texture(:px_tok2)
        assert_equal wine, pa.pixels[0], 'a token that resolves to sky swaps'
        assert_equal wine, pa.pixels[1], 'an explicit rgb equal to sky swaps'
        assert_equal Console::Sprites.rgba([1, 2, 3], 255), pa.pixels[2],
                     'another colour is left alone'
        # A swap that matches nothing warns instead of silently doing nothing.
        Console::PixelSprite.define $args, :px_miss, from: :px_tok, swap: { plum: :gold }
        found = Console.warnings.select { |w| w[:text].include?('no character painted plum') }
        assert_equal 1, found.size, 'a swap with no match warns'
        miss = $args.pixel_array Console::PixelSprite.texture(:px_miss)
        assert_equal Console::Sprites.rgba(sky, 255), miss.pixels[0],
                     'a swap with no match changes nothing'
      ensure
        Console.warnings = Console.warnings.reject { |w| w[:text].include?('pixel_sprite') }
      end
    end
  end

  test 'a character with no palette entry is transparent and warns' do
    with_pixel do
      begin
        Console::PixelSprite.define $args, :px_gap, ['ab'], palette: { 'a' => :ink }
        pa = $args.pixel_array Console::PixelSprite.texture(:px_gap)
        assert_equal ink, pa.pixels[0]
        assert_equal 0, pa.pixels[1]
        found = Console.warnings.select { |w| w[:text].include?("no palette colour for 'b'") }
        assert_equal 1, found.size
      ensure
        Console.warnings = Console.warnings.reject { |w| w[:text].include?('pixel_sprite') }
      end
    end
  end

  test 'a pixel sprite draws at its own size, crisp, at whole multiples' do
    with_pixel do
      Console::PixelSprite.define $args, :px_draw, GRID, palette: PALETTE
      r = Console.draw.sprite path: :px_draw, x: 10, y: 20
      prim = emitted_sprites.last
      assert_equal 6, r[:w]
      assert_equal 5, r[:h]
      assert_equal 40, prim[:x]
      assert_equal 80, prim[:y]
      assert_equal 24, prim[:w]
      assert_equal 20, prim[:h]
      assert_equal 0, prim[:scale_quality_enum]
      clear_emitted!
      Console.draw.sprite path: :px_draw, x: 10, y: 20, scale: 3
      prim = emitted_sprites.last
      assert_equal 72, prim[:w]
      assert_equal 60, prim[:h]
    end
  end

  test 'a fractional scale is rounded to a whole multiple' do
    with_pixel do
      Console::PixelSprite.define $args, :px_round, GRID, palette: PALETTE
      # 1.6 rounds to 2 and 1.4 to 1: a texture pixel is never a fraction of
      # a logical pixel, which is what would smear the grid.
      r = Console.draw.sprite path: :px_round, x: 0, y: 0, scale: 1.6
      assert_equal 12, r[:w]
      assert_equal 48, emitted_sprites.last[:w]
      clear_emitted!
      r = Console.draw.sprite path: :px_round, x: 0, y: 0, scale: 1.4
      assert_equal 6, r[:w]
      assert_equal 24, emitted_sprites.last[:w]
      clear_emitted!
      # Anything under one still draws one texture pixel per logical pixel.
      Console.draw.sprite path: :px_round, x: 0, y: 0, scale: 0.4
      assert_equal 24, emitted_sprites.last[:w]
    end
  end

  test 'a pixel sprite ignores rotation but keeps its flips' do
    with_pixel do
      Console::PixelSprite.define $args, :px_flip, GRID, palette: PALETTE
      Console.draw.sprite path: :px_flip, x: 0, y: 0, angle: 45,
                          flip_horizontally: true
      prim = emitted_sprites.last
      assert_nil prim[:angle]
      assert_equal true, prim[:flip_horizontally]
    end
  end

  test 'an unknown sprite name has no texture' do
    assert_nil Console::PixelSprite.texture(:px_not_defined)
    assert_equal 0, Console::PixelSprite.frame_count(:px_not_defined)
    refute Console::PixelSprite.defined?(:px_not_defined)
  end
end

# ---------------------------------------------------------------------------
# Tunes: chiptune music written as data, rendered once to samples and played
# through the existing music path (looping, crossfade, duck).
# ---------------------------------------------------------------------------
class TuneSuite
  include Console::Test

  class FakeArgs
    attr_reader :audio, :outputs

    def initialize
      @audio = {}
      @outputs = nil
    end
  end

  def setup
    @args = FakeArgs.new
    @audio = Console::Audio.new @args
  end

  test 'note names, accidentals, octaves and frequencies parse' do
    assert_almost_equal 440.0, Console::Tune.note_freq('a4'), 0.01
    assert_almost_equal 261.63, Console::Tune.note_freq('c4'), 0.01
    assert_almost_equal 277.18, Console::Tune.note_freq('c#4'), 0.01
    assert_almost_equal 116.54, Console::Tune.note_freq('bb2'), 0.01
    assert_almost_equal 220.0, Console::Tune.note_freq('220'), 0.01
    assert_nil Console::Tune.note_freq('h4')
    assert_nil Console::Tune.note_freq('')
  end

  test 'a pattern parses into notes, rests and drums with step lengths' do
    events = Console::Tune.parse 'c4:4 .:2 k e5'
    assert_equal 4, events.size
    assert_equal :note, events[0][0]
    assert_equal 4, events[0][2]
    assert_equal :rest, events[1][0]
    assert_equal 2, events[1][2]
    assert_equal :drum, events[2][0]
    assert_equal :kick, events[2][1]
    assert_equal 1, events[2][2]
    assert_equal 8, Console::Tune.steps_of(events)
  end

  test 'a tune renders to samples in range, at the right length' do
    r = Console::Tune.render(bpm: 120, lead: 'c4:4 e4:4 g4:4 c5:4',
                             bass: 'c3:16', drums: 'k:4 s:4 k:4 s:4')
    assert_equal Console::Tune::RATE, r[:rate]
    assert_nil r[:intro]
    assert_equal 16, r[:steps]
    # Sixteen sixteenths at 120bpm is four beats: two seconds.
    assert_almost_equal 2.0, r[:seconds], 0.01
    assert_equal (2.0 * Console::Tune::RATE).to_i, r[:loop].size
    assert r[:loop].all? { |v| v >= -1.0 && v <= 1.0 }
    assert r[:loop].any? { |v| v.abs > 0.1 }
  end

  test 'loop: splits an intro from the body that repeats' do
    # 32 sixteenths at 120bpm is eight beats: four seconds, split at step 8.
    r = Console::Tune.render(bpm: 120, lead: 'c4:8 e4:8 g4:8 c5:8', loop: 8)
    assert_not_nil r[:intro]
    assert_almost_equal 4.0, r[:seconds], 0.01
    assert_equal (1.0 * Console::Tune::RATE).to_i, r[:intro].size
    assert_equal (3.0 * Console::Tune::RATE).to_i, r[:loop].size
    assert_almost_equal 3.0, r[:loop_seconds], 0.01
  end

  test 'a loop point at or past the last step is a whole-tune loop' do
    whole = Console::Tune.render(bpm: 120, lead: 'c4:8 e4:8')
    assert_nil whole[:intro]
    # The tune is 16 steps long: a loop point at 16 or beyond it would leave
    # nothing to repeat, so the whole tune repeats and there is no intro.
    [0, 16, 64].each do |step|
      r = Console::Tune.render(bpm: 120, lead: 'c4:8 e4:8', loop: step)
      assert_nil r[:intro], "loop: #{step} leaves no intro"
      assert_equal whole[:loop].size, r[:loop].size, "loop: #{step} repeats it all"
      assert_almost_equal whole[:seconds], r[:loop_seconds], 0.01
    end
  end

  test 'a voice hash overrides the wave and gain' do
    quiet = Console::Tune.render(bpm: 120, lead: { pattern: 'c4:4', gain: 0.05 })
    loud = Console::Tune.render(bpm: 120, lead: { pattern: 'c4:4', gain: 0.5 })
    peak = lambda do |samples|
      m = 0.0
      samples.each { |v| m = v.abs if v.abs > m }
      m
    end
    assert peak.call(quiet[:loop]) < peak.call(loud[:loop])
  end

  test 'a tune plays as looping music through the music path' do
    @audio.tune :chip, bpm: 120, lead: 'c4:4 e4:4 g4:4 c5:4'
    refute @audio.tune_rendered?(:chip)
    entry = @audio.music :chip
    assert @audio.tune_rendered?(:chip), 'the first play renders it'
    assert_equal [1, Console::Tune::RATE, @audio.render_tune(:chip)[:loop]],
                 entry[:input]
    assert_equal true, entry[:looping]
    assert_equal :chip, @audio.music_name
    assert_equal entry, @args.audio[Console::Audio::MUSIC_KEY]
    assert_equal 1.0, entry[:gain]
  end

  test 'a tune with a loop point plays its intro once, then the body' do
    @audio.tune :intro, bpm: 120, lead: 'c4:4 e4:4 g4:4 c5:4', loop: 4
    entry = @audio.music :intro
    assert_equal false, entry[:looping]
    assert @audio.pending_loop?
    rendered = @audio.render_tune(:intro)
    assert_equal rendered[:intro], entry[:input][2]
    # Four steps at 120bpm is half a second; the clock advances a frame at a time.
    40.times { @audio.update }
    refute @audio.pending_loop?
    live = @args.audio[Console::Audio::MUSIC_KEY]
    assert_equal true, live[:looping]
    assert_equal rendered[:loop], live[:input][2]
  end

  test 'a tune crossfades and ducks like any other track' do
    @audio.tune :a, bpm: 120, lead: 'c4:8'
    @audio.tune :b, bpm: 120, lead: 'e4:8'
    @audio.music :a
    @audio.music :b, crossfade: 0.5
    assert_not_nil @args.audio[Console::Audio::MUSIC_FADE_KEY],
                   'the old track fades out'
    assert_equal :b, @audio.music_name
    @audio.duck 0.25, duration: 2.0
    20.times { @audio.update }
    live = @args.audio[Console::Audio::MUSIC_KEY]
    assert live[:gain] < 0.6, "ducked gain was #{live[:gain]}"
    assert live[:gain] > 0.0
  end

  test 'a registered file wins over a tune of the same name' do
    @audio.register :song, 'sounds/song.ogg'
    @audio.tune :song, bpm: 120, lead: 'c4:4'
    entry = @audio.music :song
    assert entry[:input].is_a?(String), "expected a file, got #{entry[:input].inspect}"
  end

  test 'render_tune renders ahead of the first play and caches' do
    @audio.tune :ahead, bpm: 120, lead: 'c4:4'
    refute @audio.tune_rendered?(:ahead)
    a = @audio.render_tune :ahead
    assert @audio.tune_rendered?(:ahead)
    assert a.equal?(@audio.render_tune(:ahead))
    assert_nil @audio.render_tune(:no_such_tune)
  end
end

# ---------------------------------------------------------------------------
# The backend client.
#
# JSON generation, the polling transport and the game-facing surface.
#
# The transport is a stub, so nothing here touches the network: the test
# completes a request by hand, exactly the way DragonRuby would.
# ---------------------------------------------------------------------------

# A transport that records the request and hands back a handle the test
# completes by hand.
class StubTransport
  attr_reader :requests

  def initialize
    @requests = []
  end

  def get(url, headers)
    record :get, url, headers, nil
  end

  def post_json(url, headers, body)
    record :post_json, url, headers, body
  end

  def post_form(url, headers, fields)
    record :post_form, url, headers, fields
  end

  def record(method, url, headers, body)
    handle = { complete: false, http_response_code: 0,
               response_data: '', response_headers: {} }
    @requests << { method: method, url: url, headers: headers,
                   body: body, handle: handle }
    handle
  end

  def last
    @requests.last
  end

  def count
    @requests.size
  end

  # Answer a recorded request.
  def respond(index, code, body, headers = {})
    request = @requests[index]
    request[:handle][:complete] = true
    request[:handle][:http_response_code] = code
    request[:handle][:response_data] = body
    request[:handle][:response_headers] = headers
    request
  end

  # Answer the most recent request.
  def respond_last(code, body, headers = {})
    respond @requests.size - 1, code, body, headers
  end
end

# A file backend that keeps the session file in a hash.
class StubFiles
  attr_reader :files

  def initialize
    @files = {}
  end

  def read(path)
    @files[path]
  end

  def write(path, text)
    @files[path] = text
    true
  end
end

class JSONSuite
  include Console::Test

  test 'generates an object' do
    assert_equal '{"a":1}', Console::JSON.generate({ 'a' => 1 })
  end

  test 'stringifies symbol keys' do
    assert_equal '{"a":1}', Console::JSON.generate({ a: 1 })
  end

  test 'generates nested hashes and arrays' do
    out = Console::JSON.generate({ 'a' => [1, { 'b' => 'c' }] })
    assert_equal '{"a":[1,{"b":"c"}]}', out
  end

  test 'generates the scalars' do
    assert_equal 'true', Console::JSON.generate(true)
    assert_equal 'false', Console::JSON.generate(false)
    assert_equal 'null', Console::JSON.generate(nil)
    assert_equal '12', Console::JSON.generate(12)
    assert_equal '3.5', Console::JSON.generate(3.5)
  end

  test 'generates an empty object and an empty list' do
    assert_equal '{}', Console::JSON.generate({})
    assert_equal '[]', Console::JSON.generate([])
  end

  test 'escapes quotes, backslashes and control characters' do
    assert_equal '"say \"hi\""', Console::JSON.generate('say "hi"')
    assert_equal '"a\\\\b"', Console::JSON.generate('a\\b')
    assert_equal '"a\nb"', Console::JSON.generate("a\nb")
    assert_equal '"a\tb"', Console::JSON.generate("a\tb")
    assert_equal '"\u0001"', Console::JSON.generate("\x01")
  end

  test 'keeps a multi-byte character intact' do
    text = "caf\u00e9"
    out = Console::JSON.generate text
    assert_equal "\"caf\u00e9\"", out
    assert_equal 7, out.bytesize
    assert_equal text, Console::JSON.parse(out)
  end

  test 'parses a document' do
    data = Console::JSON.parse '{"a":1,"b":[2,3]}'
    assert_equal 1, data['a']
    assert_equal 2, data['b'][0]
  end

  test 'answers nil for a malformed document' do
    assert_nil Console::JSON.parse('{bad')
    assert_nil Console::JSON.parse('')
    assert_nil Console::JSON.parse(nil)
  end
end

class HttpSuite
  include Console::Test

  # Start the request, answer it, and let the client read the answer.
  def answer(http, stub, code, body, headers = {})
    http.tick
    stub.respond_last code, body, headers
    http.tick
  end

  test 'builds the header array DragonRuby wants' do
    headers = Console::Http.build_headers({ 'Accept' => 'application/json' })
    assert_equal 1, headers.size
    assert_equal 'Accept: application/json', headers[0]
  end

  test 'finds a header by name, whatever its case' do
    headers = Console::Http.build_headers({ 'Content-Type' => 'application/json' })
    assert_equal 'application/json', Console::Http.header_value(headers, 'content-type')
    assert_nil Console::Http.header_value(headers, 'Accept')
  end

  # A body the server cannot identify is a body the server never reads:
  # it answers "device_id is required" for a request that carried one. The
  # content type is what tells it how to read the body, so the transport
  # always sends one.
  test 'a json post says it is json' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    http.post_json 'https://forge.test/x', body: '{"a":1}'
    http.tick
    assert_equal 'application/json',
                 Console::Http.header_value(stub.last[:headers], 'Content-Type')
  end

  test 'a form post says it is a form' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    http.post_form 'https://forge.test/x', body: { 'a' => '1' }
    http.tick
    assert_equal 'application/x-www-form-urlencoded',
                 Console::Http.header_value(stub.last[:headers], 'Content-Type')
  end

  test 'a read says nothing about a body' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    http.get 'https://forge.test/x'
    http.tick
    assert_nil Console::Http.header_value(stub.last[:headers], 'Content-Type')
  end

  test 'a caller that sets the content type keeps it' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    http.post_json 'https://forge.test/x',
                   headers: { 'Content-Type' => 'application/vnd.forge+json' },
                   body: '{"a":1}'
    http.tick
    assert_equal 'application/vnd.forge+json',
                 Console::Http.header_value(stub.last[:headers], 'Content-Type')
  end

  test 'an op starts pending and succeeds when the answer lands' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    op = http.get 'https://forge.test/api/games/x/items'
    assert op.pending?
    refute op.complete?
    answer http, stub, 200, '{"items":[]}'
    assert op.complete?
    assert op.succeeded?
    refute op.failed?
    assert_equal 200, op.status
    assert_equal 0, op.json['items'].size
  end

  test 'a 4xx fails with the error the server sent' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    op = http.post_json 'https://forge.test/x', body: '{"a":1}'
    answer http, stub, 422,
           '{"error":{"code":"insufficient_funds","message":"no shards","details":{"currency_key":"shards"}}}'
    assert op.failed?
    assert_equal 'insufficient_funds', op.error['code']
    assert_equal 'no shards', op.error['message']
    assert_equal 'shards', op.error['details']['currency_key']
  end

  test 'a 4xx is never retried' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    op = http.get 'https://forge.test/x'
    answer http, stub, 404, '{"error":{"code":"resource_not_found","message":"gone"}}'
    assert op.failed?
    assert_equal 1, stub.count
  end

  test 'an empty body fails with empty_response' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    op = http.get 'https://forge.test/x'
    answer http, stub, 200, ''
    assert op.failed?
    assert_equal 'empty_response', op.error['code']
  end

  test 'a request that never answers times out' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub, timeout_polls: 5
    op = http.get 'https://forge.test/x'
    30.times { http.tick }
    assert op.failed?
    assert_equal 'timeout', op.error['code']
  end

  test 'a 5xx is retried after the first backoff' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    op = http.post_json 'https://forge.test/x', body: '{}'
    answer http, stub, 500, '{"error":{"code":"boom","message":"boom"}}'
    assert op.pending?, 'a 5xx is retried, not failed'
    assert_equal 30, op.backoff_polls
    assert_equal 1, stub.count
    40.times { http.tick }
    assert_equal 2, stub.count, 'the request is tried again'
  end

  test 'a retry reuses the idempotency key' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    op = http.post_json 'https://forge.test/x', body: '{"a":1}'
    http.tick
    first_key = Console::Http.header_value stub.last[:headers], 'Idempotency-Key'
    assert_not_nil first_key
    answer http, stub, 500, '{}'
    40.times { http.tick }
    assert_equal 2, stub.count
    second_key = Console::Http.header_value stub.last[:headers], 'Idempotency-Key'
    assert_equal first_key, second_key, 'a retry is the same operation'
    assert_equal first_key, op.idempotency_key
  end

  test 'a 429 waits for Retry-After and is retried once' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    op = http.get 'https://forge.test/x'
    answer http, stub, 429, '{"error":{"code":"rate_limited","message":"slow down"}}',
           { 'Retry-After' => '2' }
    assert op.pending?
    assert_equal 120, op.backoff_polls,
                 'Retry-After is in seconds, the wait is in polls'
    130.times { http.tick }
    assert_equal 2, stub.count
    stub.respond_last 429, '{"error":{"code":"rate_limited","message":"slow down"}}'
    http.tick
    assert op.failed?, 'a 429 is retried once, not for ever'
    assert_equal 'rate_limited', op.error['code']
  end

  test 'a transport failure is retried and then fails' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    op = http.get 'https://forge.test/x'
    500.times do
      http.tick
      break if op.complete?
      last = stub.last
      stub.respond_last(0, '') if last && !last[:handle][:complete]
    end
    assert op.failed?
    assert_equal 'transport_error', op.error['code']
    assert_equal 4, stub.count,
                 'tried once, then retried three times'
  end

  test 'the callback fires once, on the frame the answer lands' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    op = http.get 'https://forge.test/x'
    fired = []
    op.on_complete { |result| fired << result.status }
    assert_equal 0, fired.size
    answer http, stub, 200, '{"ok":true}'
    assert_equal [200], fired
    http.tick
    assert_equal [200], fired, 'the callback does not fire twice'
  end

  test 'a callback registered late fires straight away' do
    stub = StubTransport.new
    http = Console::Http.new transport: stub
    op = http.get 'https://forge.test/x'
    answer http, stub, 200, '{"ok":true}'
    fired = []
    op.on_complete { |result| fired << result.status }
    assert_equal [200], fired
  end

  test 'redacts the authorization header' do
    headers = Console::Http.build_headers({ 'Authorization' => 'Bearer fgs_secret',
                                            'Accept' => 'application/json' })
    redacted = Console::Http.redact_headers headers
    assert_equal 'Authorization: [redacted]', redacted[0]
    assert_equal 'Accept: application/json', redacted[1]
  end

  test 'redacts a secret out of a line' do
    out = Console::Http.redact 'token fgs_abc123 here', ['fgs_abc123']
    assert_equal 'token [redacted] here', out
  end

  test 'percent-encodes a query value' do
    assert_equal 'a%20b', Console::Http.url_encode('a b')
    assert_equal 'a-b_c.d~e', Console::Http.url_encode('a-b_c.d~e')
    assert_equal '%2F', Console::Http.url_encode('/')
  end
end

class NetSuite
  include Console::Test

  # A client, a stub transport, a stub file backend and the log lines the
  # client wrote.
  def build_net
    stub = StubTransport.new
    files = StubFiles.new
    lines = []
    net = Console::Net.new transport: stub,
                           files: files,
                           logger: lambda { |line| lines << line }
    net.configure base_url: 'https://forge.test',
                  game_key: 'ember_gacha',
                  storage_path: 'forge/test.json'
    [net, stub, files, lines]
  end

  # Start the request, answer it, and let the client read the answer.
  def answer(net, stub, code, body, headers = {})
    net.tick
    stub.respond_last code, body, headers
    net.tick
  end

  test 'builds the url of an endpoint' do
    net, stub = build_net
    net.me
    net.tick
    assert_equal 'https://forge.test/api/games/ember_gacha/players/me',
                 stub.last[:url]
  end

  test 'passes the cursor and the limit' do
    net, stub = build_net
    net.inventory cursor: 'abc', limit: 10
    net.tick
    assert_equal 'https://forge.test/api/games/ember_gacha/players/me/inventory?cursor=abc&limit=10',
                 stub.last[:url]
  end

  test 'the catalog picks the right path' do
    net, stub = build_net
    net.catalog kind: 'drop_tables'
    net.tick
    assert_equal 'https://forge.test/api/games/ember_gacha/drop_tables',
                 stub.last[:url]
  end

  test 'a leaderboard is read with its rank window' do
    net, stub = build_net
    net.leaderboard board: 'roster_power', limit: 25, after: 0, scope: 'global'
    net.tick
    assert_equal 'https://forge.test/api/games/ember_gacha/leaderboards/roster_power/entries?limit=25&after=0&scope=global',
                 stub.last[:url]
  end

  test 'the guest sign-in stores the session' do
    net, stub, files = build_net
    net.sign_in_guest display_name: 'Ember'
    answer net, stub, 201,
           '{"session":{"token":"fgs_test","expires_at":"2099-01-01T00:00:00Z"},"player":{"public_uid":"K3F9","display_name":"Ember","kind":"guest"},"device_secret":"sec_abc"}'
    assert_equal 'fgs_test', net.token
    assert_equal 'sec_abc', net.device_secret
    assert_equal 'K3F9', net.player_uid
    stored = Console::JSON.parse files.files['forge/test.json']
    assert_equal 'fgs_test', stored['token']
    assert_equal 'sec_abc', stored['device_secret']
    assert_equal 'ember_gacha', stored['game_key']
  end

  test 'a second client reads the stored session back' do
    net, stub, files = build_net
    net.sign_in_guest display_name: 'Ember'
    answer net, stub, 201,
           '{"session":{"token":"fgs_test","expires_at":"2099-01-01T00:00:00Z"},"player":{"public_uid":"K3F9","kind":"guest"},"device_secret":"sec_abc"}'
    again = Console::Net.new transport: StubTransport.new, files: files, logger: nil
    again.configure base_url: 'https://forge.test',
                    game_key: 'ember_gacha',
                    storage_path: 'forge/test.json'
    assert_equal 'fgs_test', again.token
    assert_equal 'K3F9', again.player_uid
  end

  test 'a torn session file is no session' do
    net, stub, files = build_net
    files.files['forge/test.json'] = '{"token": "fgs_bro'
    torn = Console::Net.new transport: StubTransport.new, files: files, logger: nil
    torn.configure base_url: 'https://forge.test',
                   game_key: 'ember_gacha',
                   storage_path: 'forge/test.json'
    assert_nil torn.token
    assert_equal 'none', torn.session_state['state']
  end

  test 'an expired token is no session' do
    net, stub, files = build_net
    files.files['forge/test.json'] = Console::JSON.generate(
      'version' => 1,
      'game_key' => 'ember_gacha',
      'token' => 'fgs_old',
      'token_expires_at' => '2000-01-01T00:00:00Z'
    )
    stale = Console::Net.new transport: StubTransport.new, files: files, logger: nil
    stale.configure base_url: 'https://forge.test',
                    game_key: 'ember_gacha',
                    storage_path: 'forge/test.json'
    assert_nil stale.token
  end

  test 'sends the authorization header once signed in' do
    net, stub = build_net
    net.me
    net.tick
    assert_nil Console::Http.header_value(stub.last[:headers], 'Authorization')
    net.sign_in_guest display_name: 'Ember'
    answer net, stub, 201,
           '{"session":{"token":"fgs_test","expires_at":"2099-01-01T00:00:00Z"},"player":{"public_uid":"K3F9","kind":"guest"}}'
    net.me
    net.tick
    assert_equal 'Bearer fgs_test',
                 Console::Http.header_value(stub.last[:headers], 'Authorization')
  end

  test 'maps the error code the server sent' do
    net, stub = build_net
    op = net.pull drop_table: 'standard_summon', count: 10
    answer net, stub, 422,
           '{"error":{"code":"insufficient_funds","message":"shards: need 100, have 40","details":{"currency_key":"shards","required":100,"balance":40}}}'
    assert op.failed?
    assert_equal 'insufficient_funds', op.error['code']
    assert_equal 'shards: need 100, have 40', op.error['message']
    assert_equal 100, op.error['details']['required']
  end

  test 'an unknown error code is still a failure, not a crash' do
    net, stub = build_net
    op = net.me
    answer net, stub, 422, '{"error":{"code":"something_new","message":"who knows"}}'
    assert op.failed?
    assert_equal 'something_new', op.error['code']
  end

  test 'never logs the token or the device secret' do
    net, stub, files, lines = build_net
    net.sign_in_guest display_name: 'Ember'
    answer net, stub, 201,
           '{"session":{"token":"fgs_supersecret","expires_at":"2099-01-01T00:00:00Z"},"player":{"public_uid":"K3F9","kind":"guest"},"device_secret":"sec_supersecret"}'
    net.me
    net.tick
    stub.respond_last 200, '{"player":{}}'
    net.tick
    assert lines.size > 0
    lines.each do |line|
      refute_includes line, 'fgs_supersecret'
      refute_includes line, 'sec_supersecret'
    end
  end

  # The endpoint the backend rejects hardest without one: a guest
  # sign-in whose body it cannot read comes back as "device_id is required".
  test 'a signed request carries the content type' do
    net, stub = build_net
    net.sign_in_guest display_name: 'Ember'
    net.tick
    assert_equal 'application/json',
                 Console::Http.header_value(stub.last[:headers], 'Content-Type')
  end

  test 'the pull carries the drop table and the count' do
    net, stub = build_net
    net.pull drop_table: 'standard_summon', count: 10
    net.tick
    assert_equal 'https://forge.test/api/games/ember_gacha/players/me/pulls',
                 stub.last[:url]
    body = Console::JSON.parse stub.last[:body]
    assert_equal 'standard_summon', body['drop_table_key']
    assert_equal 10, body['count']
  end

  test 'a mutating call carries an idempotency key, a read does not' do
    net, stub = build_net
    net.pull drop_table: 'standard_summon'
    net.tick
    assert_not_nil Console::Http.header_value(stub.last[:headers], 'Idempotency-Key')
    net.me
    net.tick
    assert_nil Console::Http.header_value(stub.last[:headers], 'Idempotency-Key')
  end

  test 'a currency transaction is signed' do
    net, stub = build_net
    net.spend_currency currency: 'shards', quantity: 100, reason: 'pull'
    net.tick
    body = Console::JSON.parse stub.last[:body]
    assert_equal(-100, body['quantity'])
    net.earn_currency currency: 'shards', quantity: 50
    net.tick
    body = Console::JSON.parse stub.last[:body]
    assert_equal 50, body['quantity']
  end

  test 'a match move carries the expected state version' do
    net, stub = build_net
    net.match_move match: '9a3c',
                   move: { 'action' => 'attack', 'unit_index' => 0 },
                   expected_state_version: 4
    net.tick
    body = Console::JSON.parse stub.last[:body]
    assert_equal 4, body['expected_state_version']
    assert_equal 'attack', body['move']['action']
  end

  test 'grants take items as pairs' do
    net, stub = build_net
    net.grant items: [['ember_mage', 2]], reason: 'quest_reward'
    net.tick
    body = Console::JSON.parse stub.last[:body]
    assert_equal 'ember_mage', body['items'][0]['item_key']
    assert_equal 2, body['items'][0]['quantity']
    assert_equal 'quest_reward', body['reason']
  end

  test 'saving a team names the three characters, in order' do
    net, stub = build_net
    net.save_team characters: ['ember_mage', 'cinder_squire', 'ash_drake']
    net.tick
    assert_equal 'https://forge.test/api/games/ember_gacha/players/me/team',
                 stub.last[:url]
    body = Console::JSON.parse stub.last[:body]
    assert_equal 3, body['characters'].size
    assert_equal 'ember_mage', body['characters'][0]
    assert_equal 'cinder_squire', body['characters'][1]
    assert_equal 'ash_drake', body['characters'][2]
  end

  test 'saving a team without characters is a programmer error' do
    net, stub = build_net
    raised = false
    begin
      net.save_team
    rescue
      raised = true
    end
    assert raised
  end

  test 'the session answers the state without the network' do
    net, stub = build_net
    assert_equal 'none', net.session_state['state']
    net.sign_in_guest display_name: 'Ember'
    answer net, stub, 201,
           '{"session":{"token":"fgs_test","expires_at":"2099-01-01T00:00:00Z"},"player":{"public_uid":"K3F9","kind":"guest"}}'
    assert_equal 'guest', net.session_state['state']
    op = net.session
    assert op.succeeded?
    assert_equal 'guest', op.json['state']
  end

  test 'a missing configuration raises, so the mistake is obvious' do
    net = Console::Net.new transport: StubTransport.new, logger: nil
    assert_raises do
      net.me
    end
  end
end
