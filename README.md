# The Cartridge Console

A fantasy console for [DragonRuby](https://dragonruby.org): a small, opinionated
library that turns a **cart** — one directory — into a running game.

```ruby
# carts/space/app/main.rb
TITLE = 'space rocks'

class Space
  def setup
    @ship = spawn :ship, kind: :hero, x: 640, y: 480, w: 24, h: 24
    animate @ship, :idle, fps: 8
  end

  def update
    each_entity do |e|
      move e, vx: input.axis_x * 4, vy: input.axis_y * 4
    end
  end

  def render
    draw_entity @ship
  end
end
```

```sh
./bin/run --cart space
```

That is the whole idea. No pixel editor, no sound chip editor — just a small API
surface and a lot of helpers, so you can get to a playable MVP before you have
art, and keep going when you do.

Verified against **DragonRuby 7.21**.

---

## Getting started

The console is an ordinary DragonRuby game directory.

```sh
cd console

./bin/run                  # boot the default cart
./bin/run samples/hello    # boot a cart by path
./bin/run hello            # ...or by name (shorthand for the gallery)
./bin/run --cart hello     # the explicit switch form
./bin/run --list           # what carts exist in the gallery
./bin/run --hud            # start with the debug overlay on

./bin/run-test             # run the self test (exits non-zero on failure)
./bin/smoke                # boot every cart headlessly and report failures
./bin/look hello           # screenshot every scene, then print the style checklist
```

A cart is a **path to a cart directory**, and the gallery is read from two
places: `carts/`, which is yours, and `samples/`, which ships with the console.
Any directory inside the console works — `games/space`, `demos/space`,
`carts/space` — and a bare name is shorthand for the gallery:

```sh
./bin/run games/space          # a cart that does not live in carts/
```

`carts/` is looked at first, so a cart of yours shadows a sample of the same
name. Scaffold a new cart from the template:

```sh
./bin/new-cart mygame
```

It also runs `git init` inside the cart with an initial commit — `carts/` is
yours to version separately, so each cart starts life as its own repository.
Pass `--no-git` to skip that.

...or copy a sample to start from it rather than editing it where it lives:

```sh
cp -R samples/hello carts/hello
```

> **`carts/` is yours.** This repository ignores everything under it except a
> `.keep/` folder, so the carts you write are never part of the console's
> history — source-control them separately, in a repository of your own. See
> `carts/.keep/README.md`.

The cart's name is the last segment of that path, and it is also the module the
cart has to define, so `games/space/app/main.rb` defines `Space`.

> A cart has to sit **inside** the console. DragonRuby resolves every file
> against the game directory and refuses to stat a path that escapes it, so
> `../elsewhere` and an absolute path both fail. The console says so rather than
> implying a typo.

Selection order is the cart argument, then `--cart`, then `$CART`, then the
default. A *published* build instead pins one cart, which outranks all of them —
see [Publishing a single cart](#publishing-a-single-cart). To debug one scene of a
game without playing through the front door:

```sh
./bin/run samples/arcade --scene play
```

### Switches

| Switch | Effect |
|---|---|
| `--cart <name\|path>` | which cart to boot |
| `--list` | print the gallery's carts and exit |
| `--selftest` | run the self test, print a report, exit |
| `--scene <name>` | jump straight into a named scene |
| `--hud` | start with the debug overlay on |
| `--ticks <n>` | quit after n frames (headless smoke runs) |
| `--shot <path>` | write a PNG of the last frames, then quit (relative to the console directory; an absolute path aborts boot with an error) |
| `--look <dir>` | screenshot every scene into `<dir>`, then quit (`bin/look`) |
| `--look-dwell <n>` | frames each scene gets to settle before capture (45) |
| `--look-script <file>` | run a scripted capture sequence instead of one shot per scene (`bin/look --script`) |

`--list` covers the gallery — `carts/` and `samples/`; a cart kept elsewhere is
still reachable by path, it just is not what the listing shows.

### Look scripts

`./bin/look <cart>` runs `<cart>/look.script` automatically when the cart has
one; `--script <file>` (alias `--look-script`) runs another file. The script is
one command per frame — `wait N`, `capture NAME`, `pointer X Y` (screen
coordinates, bottom-left origin), `down`, `up`,
`action NAME down|up|press|release`,
`scene`/`goto NAME [transition TYPE] [duration N] [distance N]`,
`push NAME [transparent] [dim N]`, `pop`, `transition TYPE [duration N]` and
`quit`. It drives the same scripted input, scene controller and transition
state a player would, so a single run can capture resting/hover/focus/pressed
button states, mid-transition frames and effects. An unknown command warns and
is skipped; a missing explicit script warns and ends the run without captures,
which makes `bin/look` exit non-zero.

On a headless machine, wrap the console in `xvfb-run -a`.

---

## Forge: installing and publishing

Forge is a site where carts run: upload a cart directory and it plays
in the browser, against a copy of this library. Two scripts close the loop in
this direction.

**Installing the console.** The site serves the console it runs as a plain ZIP,
with no login, because it already hands every byte of it to any browser playing a
cart:

```sh
# a fresh console
curl -O http://localhost:3000/console/library.zip
unzip library.zip -d console

# ...or refresh this one
./bin/update-library --site=http://localhost:3000
```

The download is the whole console -- this `app/`, this `bin/`, the starter art,
the metadata, the sample carts, and a `carts/` directory to put a cart in -- not
just the library, so it unpacks into a console that boots. It compares versions
and does nothing unless the site is serving something newer than the
`MAJOR/MINOR/PATCH` in `app/console/version.rb`. Everything is unpacked to a
scratch directory and verified before it is moved into place, so a truncated
download cannot leave this console with half a library.

The ZIP carries Unix modes, so `unzip` gives you runnable scripts. A tool that
ignores them (`python3 -m zipfile`) will not, and `chmod +x bin/*` once fixes
that.

**Publishing a cart.** With the library downloaded from the site signed in, the
same download carries a file called `forge.json`:

```json
{ "api_key": "...", "publish_url": "https://.../api/carts", "site_url": "https://..." }
```

A console unpacked before the site was renamed carries `dragonstation.json`
instead. The scripts still read it, and say on stderr that they are doing so:
rename it to `forge.json`, or download a fresh bundle from the site.

That file is this console's credential, and `./bin/publish-site` spends it:

```sh
./bin/publish-site --list            # what could be sent
./bin/publish-site arcade            # send samples/arcade
./bin/publish-site arcade --dry-run  # build it and check the key, send nothing
```

The cart arrives on the site as a **draft** under your account. Nothing goes
public because a script ran — you play it there, then publish it from its page.
Everything the site's upload form refuses, this refuses too, and says why:
traversal, symlinks, expansion bombs, and art a cart names but does not own.
A cart's `.git` is never part of the upload — a cart may be its own repository,
and its history stays home.

### Releasing a new console version

Administrators only. The same install the site's upload screen performs, driven
from here:

```sh
./bin/publish-console --dry-run   # build the archive, send nothing
./bin/publish-console             # install console 0.2.0 as a new version
```

Bump `MAJOR`/`MINOR`/`PATCH` in `app/console/version.rb` first. The site reads
the version from that same file and refuses one it already has, because a
cartridge pinned to 0.1.0 has to keep running against 0.1.0 forever.

#### The first version on a site

A site with nothing installed cannot run this script, and that is a real
deadlock rather than a missing step. `forge.json` arrives only inside
the console bundle the site serves, and the site serves a bundle only once it
has a console version to build one from — so the tool that installs the first
version is the one tool that cannot reach the site yet.

`--pack-only` breaks it. It builds the same archive and needs no key at all:

```sh
./bin/publish-console --pack-only   # leaves the ZIP in builds/, sends nothing
```

Upload that ZIP at `/admin/console_versions/new`, make the version the default,
and downloads start working — after which `forge.json` arrives in your
next bundle and `./bin/publish-console` behaves normally.

**A version is a console, not a checkout.** The archive carries the library,
the entry point, every script, the starter art, the sample carts and a `carts/`
directory with a README in it -- and none of this machine: no `.git`, no
`builds/`, no `shots/`, no `errors/last.txt`, no carts of your own, and not the
publishing key sitting in this directory. The script refuses to send an archive
that contains the key.

The file itself is only in an administrator's download from the site. The
server checks the key on every request anyway, so this is a convenience rather
than a permission.

Two things worth knowing before you rely on it:

- **`forge.json` is gitignored.** It holds a live key. Do not commit it — and
  neither the deprecated `dragonstation.json`, which holds a live key too.
- **A key is replaced every time you download your bundle.** A console unpacked
  a while ago can hold one the site has retired; `./bin/publish-site` then answers
  with the fix rather than a bare error. Download the bundle again and unpack it
  over this directory.

---

## On Windows

Every shell script has a batch equivalent beside it, doing the same thing:

| Shell | Windows |
|---|---|
| `./bin/run [cart]` | `bin\run.bat [cart]` |
| `./bin/run-test` | `bin\run-test.bat` |
| `./bin/smoke [n]` | `bin\smoke.bat [n]` |
| `./bin/new-cart <name>` | `bin\new-cart.bat <name>` |
| `./bin/publish-cart` | `bin\publish-cart.bat` |
| `./bin/update-library` | `bin\update-library.bat` |
| `./bin/publish-site` | `bin\publish-site.bat` |
| `./bin/publish-console` | `bin\publish-console.bat` |

```bat
run.bat                             boot the default cart
run.bat samples\hello               boot a cart by path
run.bat hello                       ...or by name
run.bat --cart samples\arcade       the explicit switch form
run.bat --list                      list the gallery

run-test.bat                        the self test, non-zero on failure
smoke.bat                           boot every cart headlessly
smoke.bat 600                       ...for 600 frames each

new-cart.bat mygame                 scaffold a new cart

publish-cart.bat --list             list publishable carts
publish-cart.bat arcade             package arcade for windows-amd64
publish-cart.bat arcade --dry-run   stage + verify, package nothing
publish-cart.bat arcade --publish   package arcade and upload it to itch.io
```

They expect the DragonRuby binaries in the parent directory, as on every other
platform, and `publish-cart.bat` defaults `--platforms` to `windows-amd64`.

The library, the cart contract and the runtime are entirely platform-neutral —
only these four scripts differ. Two differences worth knowing:

- **`publish-cart.bat` checks assets by booting.** `./bin/publish-cart` greps the
  cart's source for quoted asset paths. Parsing quotes in batch is fragile
  enough that it would either skip the check or abort a good build, so the batch
  version boots the staged directory for 60 frames and looks for the console's
  own missing-asset warnings. That is stricter — it catches exactly the assets
  the cart fails to load — but it only sees assets used at runtime, and it opens
  a window. If the staged build cannot run at all, it says so loudly rather than
  passing quietly.
- **Carts must have CRLF endings.** A batch file with LF endings mangles labels
  and parenthesised blocks in ways that look like logic bugs.
  [`.gitattributes`](.gitattributes) pins `*.bat` to CRLF and the shell scripts
  to LF.

> **The batch files were written by hand and reviewed, not executed.** They were
> checked statically — labels, calls and control flow — on a machine that cannot
> run `cmd.exe`. `publish-cart.bat` has since been run and fixed; the others
> should still be treated as a first run.
>
> Batch has a few sharp edges the shell scripts do not, and the differences
> are handled inside the `.bat` files so the commands behave the same on both:
> arguments are split on `=` and `,` before a batch file ever sees them
> (`--platforms=html5,linux-amd64` arrives as three arguments), `goto :eof`
> does not carry an exit status, and `cmd`'s `copy` cannot follow a forward
> slash in the source path.

---

## Publishing a single cart

`dragonruby-publish` packages a whole game directory, and this directory holds
*every* cart under `carts/` and `samples/`. Pointed at the console, it would ship
the selftest, the widgets gallery and the arcade cart all inside one build.

So publish through `./bin/publish-cart`, which stages a throwaway directory first:

```sh
./bin/publish-cart --list                  # carts, with the titles that will publish
./bin/publish-cart arcade                  # package arcade for linux-amd64
./bin/publish-cart arcade --dry-run        # stage + verify, package nothing
./bin/publish-cart arcade --platforms=html5,linux-amd64
```

It stages `builds/cart-staging/<cart>/` containing the console library, the
cart directory (code *and* the sprites, sounds, maps and data it owns),
metadata derived from the cart's `TITLE`, and an entry point that **pins** the
cart — then packages that directory. A cart's `.git` never reaches the staging
directory. Artifacts land in `../builds/`.

### Metadata

`metadata/game_metadata.txt` is the one file a cart genuinely cannot own: the
engine reads it from the **game root** (the path is hardcoded in DragonRuby), so
every cart shares it while you develop. Running `--cart arcade` in a checkout
therefore still identifies as `Console` — that is DragonRuby, not the console.

Publishing resolves it per cart. A cart that ships its own
`metadata/game_metadata.txt` uses that verbatim — its own identity,
its own icon, and its own engine settings. Otherwise the console's file is
inherited and only `gameid` and `gametitle` are rewritten, from the cart name and
the cart's `TITLE`, so the published title and `--list` can never disagree.

The important part is what is *not* rewritten. DragonRuby loads the whole file
into `Cvars["game_metadata.*"]`: the first six lines are read positionally
(`devid`, `devtitle`, `gameid`, `gametitle`, `version`, `icon`), and every key
after them is read by name and decides real behaviour — `hd`, `highdpi`,
`scale_quality`, `orientation`, `aspect_mode`, `sprites_directory`. So the
staged file is the console's file with those fields edited in place, never a
freshly written six-line file. Writing one drops the rest, and the published
build quietly stops matching the checkout you tested: a `highdpi=true` in the
console metadata used to build at lowdpi with nothing to say so.

The console sets `scale_quality=1` (linear filtering) so sprites and label
glyphs stay smooth when they are scaled or drawn below their source resolution;
the engine default `0` is nearest-neighbour. A pixel-art cart that wants hard
pixels overrides this per draw call with `scale_quality_enum: 0` (nearest) or
`3` (pixel-art scaling) on `draw.sprite` / `draw.raw` (for example
`draw.sprite path: :hero, x: 0, y: 0, scale_quality_enum: 3`), rather than
reverting the shared metadata.

A cart's `metadata/icon.png` also wins over the console's, which is how each cart
ends up with its own icon instead of the console's.

These environment variables override individual fields:

| Variable | Default |
|---|---|
| `CART_VERSION` | the metadata's `version` |
| `CART_GAMEID` | the cart name |
| `CART_GAMETITLE` | the cart's `TITLE` |
| `CART_DEVID` / `CART_DEVTITLE` | the metadata's `devid` / `devtitle` |

### Why only one cart

Two independent checks, because "trust the copy loop" is how the wrong game
gets published:

1. **A script-side guard** reads the staged directory back off disk and refuses
   to package unless it holds exactly one cart directory, it is the requested
   one, the generated `main.rb` pins it, and nothing in the tree requires
   another cart. It exits non-zero rather than shipping a contaminated build.

2. **A runtime pin.** `Console::CartLoader#pin` makes the choice unrecoverable
   at runtime: the pin outranks `--cart` and `$CART`, and a pinned cart that is
   missing aborts the boot instead of falling back to the default. A typo can
   never ship a different game than the one you built.

Staging is rebuilt from scratch on every run, so a deleted cart cannot linger
in a build.

### Why a cart has to own its assets

The staged build contains the cart directory and nothing else — no console-root
starter art to fall back on. That makes a borrowed asset a file that is simply
absent from the package, which is the kind of bug that only shows up on a
device. So `publish-cart` also reads the staged cart's referenced asset paths
back and refuses to package when one does not resolve inside it:

```
publish-cart: ABORT 'arcade' uses assets it does not own:
    sprites/hero/idle/0.png  (missing from .../cart-staging/arcade/carts/arcade)
    move them into carts/arcade/, or the build will not have them
```

`shared_assets` tells the same story from inside a running cart.

> `dragonruby-publish` resolves a relative game directory against the
> DragonRuby root it ships in, and fails to read metadata from an absolute one.
> The script handles this for you.

---

## Publishing to itch.io

`publish-cart` packages by default. Add `--publish` and the engine uploads the
result as well:

```sh
./bin/publish-cart trijam-395 --publish
```

That upload is DragonRuby's own, not a reimplementation. `dragonruby-publish`
keeps its itch.io butler up to date, reads the itch.io username and project
slug out of the staged metadata, tags the build with the version, and maps
each platform to its itch.io channel (`html5`, `windows-amd64`, `linux-amd64`,
`macos`, …). `publish-cart` only chooses whether to let it.

**The itch project slug is the cart's name.** `publish-cart` sets `gameid` to
the cart name, and the engine uses `gameid` as the project slug and `devid` as
the username — so a cart called `trijam-395` publishes to
`horizonshadow/triam-395`, and `devid` is already `horizonshadow` in the
console's metadata. Create the page on itch.io first (for a jam entry, create
it from the jam's own page so it links to the jam), with **Project URL** set to
the cart name.

To publish under a different slug or account, a cart can ship its own
`metadata/itchio_metadata.txt`, which the staged build carries verbatim:

```
itchio.publish=true
itchio.username=horizonshadow
itchio.gameid=trijam-395
```

If you would rather upload by hand, `publish-cart` on its own leaves the
builds in `../builds/`, which itch.io's web uploader will take. The html5
build is the one to upload as "This file will be played in the browser".

---

## Layout

```
console/
├── app/
│   ├── main.rb              entry point: requires the library, runs the loop
│   ├── console/             the library
│   │   ├── core.rb          the Console object + the cart-facing API
│   │   ├── cart_loader.rb   finds a cart, requires it, boots
│   │   ├── assets.rb        resolves a cart-relative path to a real one
│   │   ├── geom.rb          rect maths, top-down layout helpers
│   │   ├── draw.rb          rendering helpers
│   │   ├── input.rb         one action vocabulary
│   │   ├── sprites.rb       name -> texture, plus procedural generation
│   │   ├── animation.rb     frame animations and an animation state machine
│   │   ├── audio.rb         sfx and music
│   │   ├── camera.rb        world/screen transform
│   │   ├── tween.rb         tweens, easings, stagger, `after`, `every`
│   │   ├── particles.rb     bursts, shockwave rings and sparkles
│   │   ├── scene.rb         scene stack and transitions
│   │   ├── entity.rb        the entity store
│   │   ├── ui.rb            widgets
│   │   ├── palette.rb       named colors
│   │   ├── pixel.rb         pixel mode: logical grid, integer scale, palette
│   │   ├── pixel_sprite.rb  sprites from a character grid + palette
│   │   ├── pixel_font.rb    the console's own 5x7 pixel face
│   │   ├── tune.rb          chiptune patterns rendered to samples
│   │   ├── style.rb         visual tokens, type scale, themes (Console::Style)
│   │   ├── str.rb           string helpers (mruby has no Regexp)
│   │   ├── map.rb           LDTK level loading
│   │   ├── body.rb          kinematic platformer body
│   │   ├── testing.rb       the self-test harness
│   │   ├── look.rb          scene captures and look.script (--look, bin/look)
│   │   └── version.rb       the console's version string
├── carts/                   your gallery: one directory per cart of yours
│   └── .keep/                the only part of it this repository tracks
│       └── README.md         what a cart is, and that the directory is yours
├── samples/                 the sample carts that ship with the console
│   └── space/
│       ├── app/main.rb       the cart, plus any code files beside it
│       ├── sprites/          its own art
│       ├── sounds/           its own sounds and music
│       ├── maps/             its own LDTK levels
│       └── data/             anything else it reads
├── sprites/                 console starter art: the fallback when a cart has
│                            no file of its own
├── bin/                     every script, and their .bat equivalents
│   ├── run                  boot a cart
│   ├── run-test             the self test
│   ├── smoke                boot every cart headlessly
│   ├── look                 capture every scene + print the style checklist
│   ├── new-cart             scaffold a new cart
│   ├── publish-cart         package exactly one cart for desktop
│   ├── publish-site         send a cart to a Forge site
│   ├── publish-console      release a new console version (admin)
│   └── update-library       refresh the library from one
├── shots/                   screenshots written by --shot and bin/look
├── errors/                  the last crash's output, and what to do about it
├── metadata/game_metadata.txt
├── CART_STYLE.md            the visual rules a cart has to pass
├── font.ttf                 Roboto Regular: the default face (SIL OFL 1.1)
├── font-bold.ttf            Roboto Bold: display, title and heading roles
├── font-migu.ttf            Migu 1M: opt-in face for CJK carts (IPA licence)
├── tiny.ttf                 the mono face, for columns of numbers
├── OFL-roboto.txt           the Roboto licence text
├── IPA-migu.txt             the Migu 1M licence text
└── README.md
```

---

## The cart contract

A cart is a directory. Its entry file is `app/main.rb`, and it defines a class
(or a module) named after the directory. Implement whichever hooks you need —
they are all optional.

```ruby
# carts/mygame/app/main.rb
TITLE = 'my game'          # shown by --list

class Mygame
  # Optional: short names for assets. Anything under the cart's own sprites/
  # is already reachable by name without this.
  def self.assets
    { sprites: { hero: 'sprites/hero.png' },
      sounds:  { jump: 'sounds/jump.wav' },
      music:   { title: 'sounds/title.ogg' } }
  end

  def setup;  end          # once, at boot
  def update; end          # every frame (only when the cart defines no scenes)
  def render; end          # every frame, always last: use it for a HUD
end
```

### Declaring a sprite that is a tile in a sheet

A sprite declaration can also name **one tile inside a sheet**. The crop travels
with the name, so everything that draws `:hero` draws that tile — `draw_sprite`,
`draw.sprite`, and entities spawned with `sprite: :hero`:

```ruby
def self.assets
  { sprites: {
      # A grid: tiles are numbered left to right, top to bottom, and tile 0 is
      # the TOP-LEFT tile -- the way a tileset is drawn.
      hero: { sheet: 'sprites/hero.png', index: 3,
              tile_w: 16, tile_h: 16, cols: 8 },

      # Or an explicit rectangle in the sheet, if the sheet is not a grid.
      crate: { sheet: 'sprites/props.png',
               tile_x: 48, tile_y: 0, tile_w: 16, tile_h: 16 } } }
end
```

`auto_sprite` knows a declared tile is a tile:

- **the sheet exists** — the real art is used, cropped to the tile;
- **the sheet is missing** — a placeholder the size of the *tile* is generated,
  so the cart still runs, and the art is still one tile big when it arrives.

```ruby
def setup
  auto_sprite :hero          # the tile, cropped, or a tile-sized placeholder
end
```

### Paths are cart-relative

Every path a cart writes is relative to **its own directory**:

```ruby
asset 'sprites/hero.png'   # => 'carts/mygame/sprites/hero.png'
asset 'data/level.json'    # => 'carts/mygame/data/level.json'
```

This needs no ceremony anywhere else either: `self.assets`, `sprite`,
`draw_sprite`, `animate ..., sheet:`, `load_map`, sounds and music all resolve
the same way, because the console rewrites a path when it hands it to
DragonRuby. So a cart never hardcodes its own name, and two carts can each have
a `sprites/hero.png` without seeing each other's.

There is exactly one fallback: a file that is not inside the cart is looked for
at the console root, which is how the console ships starter art for a brand-new
cart. Every borrow is logged at boot, and a cart can ask for the list:

```ruby
assets_root      # => 'carts/mygame'
shared_assets    # => ['sprites/dragon-0.png']  borrowed, should be moved in
```

A cart that owns its assets has none — and that is the state you want before
publishing, because `./bin/publish-cart` stages the cart directory alone, so
anything borrowed would simply be missing from the build.

### More than one file

The entry file is required first and the rest of `app/*.rb` follows, so a cart
can be split up with no wiring:

```
carts/space/app/main.rb       # the cart
carts/space/app/entities.rb   # required automatically
```

Sub-directories are the cart's own to require
(`require 'carts/space/app/boss/boss'`). Only the booted cart's files are ever
required, so a cart broken mid-edit cannot stop the console from starting.

`app/<name>.rb` is still accepted as an entry file name, so a cart written that
way keeps working — the loader prefers `app/main.rb` and falls back to it.

A cart with scenes uses them *instead of* `update`, and `render` still runs last:

```ruby
class Mygame
  def setup
    scene :title, TitleScene     # register
    scene :play, PlayScene
    goto :title                  # go
  end
end
```

Every method in `Console::API` is available as a bare call inside a cart and
inside its scenes. Scene classes get it automatically when registered.

---

## The API

### Scenes

```ruby
scene :play, PlayScene    # register a scene
goto :play                # replace the stack
push_scene :pause         # overlay, keep the scene underneath (paused)
pop_scene                 # back
unwind                    # back to the first scene
current_scene             # => :play
scene_data                # this scene's persistent Hash
scene_data(:play)         # another scene's Hash

on_enter(:play) { music :game }
on_leave(:play) { stop_music }
```

A scene may implement `enter`, `update`, `render` and `leave` (or be a Hash of
those hooks as lambdas). Scene changes are
committed at the end of the frame, so calling `goto` from inside `update` never
leaves the frame half-applied. `goto` and `unwind` run `leave` on every scene
they remove, including one paused under an overlay.

`push_scene` takes options for how the overlay sits over the scene beneath it:

```ruby
push_scene :pause, transparent: true, dim: 160     # paused, world shown dimmed
push_scene :toast, pause: false, transparent: true # world keeps playing under it
```

| option | default | meaning |
|---|---|---|
| `pause:` | `true` | freeze the scenes underneath and the console's timers, tweens, animations and bodies. `false` keeps them updating (and reading input) under the overlay |
| `transparent:` | `false` | render the scenes underneath first, so the overlay draws on top of them instead of on a blank screen |
| `dim:` | `0` | alpha (0-255) of a black wash between the scenes underneath and a transparent overlay |

Overlays stack: each scene is updated and drawn bottom to top, and
`current_scene` / `scene_data` resolve to the scene whose hook is running.

> The hook is `render`, **not** `draw`: `draw` is the console's rendering object
> (`draw.rect`, `draw.sprite`). A scene that defined `draw` would shadow it.

#### Scene transitions

A scene change can animate in declaratively, per scene definition, per call, or
as a controller default:

```ruby
scene :play, PlayScene, transition: :slide, duration: 12
goto :title, transition: :fade, duration: 10
transition :rise, duration: 16, distance: 160   # default for later changes
transition :none                                # clear the default
```

| type | motion |
|---|---|
| `:slide` | the incoming scene enters from the right (`distance:` defaults to the grid width) |
| `:fade` | a black wash fades off the incoming scene |
| `:rise` | the incoming scene enters from below (`distance:` defaults to 120) |

Resolution order is the call option, then the scene definition, then the
controller default. `duration:` is in ticks (default 14), `ease:` defaults to
`:out_cubic`, and `transition: false` or `:none` turns it off. The transition
is applied to the newly drawn top scene after its render — its primitives are
shifted for slide/rise, or a fade scrim is appended — so it works on any cart
without changing draw code. `push_scene` and `pop_scene` accept the same
options. Read the live state with `transition_active?`, `transition_type`,
`transition_progress` (0.0..1.0) and `transition_state`; an unknown transition
warns and is ignored.

### Drawing

```ruby
draw.rect   x: 0, y: 0, w: 100, h: 50, color: :accent
draw.border x: 0, y: 0, w: 100, h: 50, color: :muted
draw.panel  x: 0, y: 0, w: 100, h: 50, title: 'STATS'
draw.panel  x: 24, y: 24, w: 320, h: 200, radius: 6, elevation: :mid
draw.panel  x: 24, y: 24, w: 320, h: 200, radius: 6, outline: true
draw.text   'hello', x: 0, y: 0, role: :body, color: :text
draw.text   'centred', x: 640, y: 360, role: :title, align: :center
draw.text   'LIT', x: 100, y: 80, role: :heading, scale: 1.35
draw.sprite path: :hero, x: 0, y: 0, w: 32, h: 32
draw.sprite path: :tex, x: 0, y: 0, x2: 32, y2: 0, x3: 0, y3: 32
draw.line   0, 0, 100, 100, :white, 2
draw.grid   x: 0, y: 0, w: 200, h: 100, cols: 8, rows: 4
draw.bar    { x: 0, y: 0, w: 100, h: 10 }, 5, 10
draw.tracked 'STATUS', x: 24, y: 700, size_px: 14, spacing: 3
draw.triangle [0, 0], [40, 0], [0, 40], :accent
draw.polygon  [[0, 0], [40, 0], [20, 30]], :accent
draw.circle x: 200, y: 120, r: 24, color: :accent
draw.ellipse x: 200, y: 120, rx: 40, ry: 18, color: :warn, alpha: 180
draw.ring   x: 200, y: 120, r: 48, thickness: 3, color: :accent
draw.radial_gradient { x: 40, y: 40, w: 160, h: 160 }, :accent, nil
draw.glow_line 0, 0, 200, 120, :accent, width: 14, alpha: 120
draw.glow_circle x: 200, y: 120, r: 60, color: :accent, alpha: 160
draw.backdrop                       # the console's own gradient, glows, specks
draw.vgradient { x: 0, y: 0, w: 200, h: 100 }, :panel, :panel_d
draw.hgradient { x: 0, y: 0, w: 200, h: 100 }, :black, :panel
```

**Painter's order.** Every draw call appends to one ordered list
(`outputs.primitives`) with a `primitive_marker`, so the last thing drawn is on
top. A `draw.panel` covers lines, borders and text drawn before it, and a scrim
(`ui.scrim`, or a `draw.rect` with `alpha:`) dims everything beneath it. Calls
keep one visual order instead of being split into separate category buckets.

**Shapes without asset files.** `draw.triangle` fills a triangle in one call,
and `draw.sprite` can texture one by passing destination vertices `x2:`, `y2:`,
`x3:`, `y3:` (source vertices default to the texture's rectangle, or pass
`source_x2:`/`source_y2:`/`source_x3:`/`source_y3:`). `draw.polygon` fills any
closed polygon — convex, concave or self-crossing (even-odd) — with an
anti-aliased edge:

```ruby
draw.polygon [[x0, y0], [x1, y1], [x2, y2]], :accent
draw.polygon star_points, :accent2, 200
```

The points are `[x, y]` pairs in screen coordinates (camera transform
applies). The coverage mask is rasterised once per shape with 8-subrow scanline
sampling into a cached white texture and tinted through the sprite, so repeat
draws are one cached sprite instead of a triangle fan with hard edges.
Shapes whose longest side is over 512px are rasterised downscaled and drawn
back with linear sampling; the call returns the bounding rect, or `nil` when
fewer than three points are given. `draw.circle` and
`draw.ellipse` draw an anti-aliased tinted disc from a cached generated
texture: `x:`/`y:` is the centre, the radius comes from `r:`/`radius:`,
`rx:`/`ry:` or a bounding `w:`/`h:`/`place:`. `draw.ring` draws an
anti-aliased hollow circle from a cached annulus texture — `r:`/`radius:` is the
outer radius and `thickness:` (alias `t:`, default 2px) is the band width,
centred on `x:`/`y:` or `cx:`/`cy:`. `draw.radial_gradient` draws a
radial falloff with no asset file -- pass a `to` colour, or `nil`/`:transparent`
to fade alpha to zero. `vgradient` and `hgradient` remain band stacks.

**Glow.** `draw.glow_line` draws a translucent halo that falls off from the
centre line, with a bright core on top (`width:` halo, `alpha:` its peak,
`core:`/`core_color:` the centre line), so a beam or a tracer is one call
instead of a hand-stacked pile of `draw.line`s -- a plain line has no alpha of
its own. `draw.glow_circle` draws a radial falloff sized by `r:`. Both are
cheap to animate: each falloff is a runtime-generated texture cached by its
colours and **shape**, and `alpha:` is a tint on the sprite, so a pulsing glow
allocates nothing.

**The console's own backdrop.** `Console.tick` paints a backdrop before
anything a cart draws: a vertical gradient from `:dark` up to `:panel_d`, two
soft radial glows that breathe slowly, and a scatter of twinkling specks whose
positions come from an index rather than `rand`, so two captures of the same
frame are the same picture. A cart with no backdrop code therefore never gets
a flat single-colour screen. Calling `background` (or
`Console.draw_background`) means the cart is painting its own, so the console
stops; `backdrop false` / `backdrop true` turns it off and on explicitly.

**Rounded panels.** A rounded `draw.panel` is one call and a cached 9-slice
surface (at most nine sprites): fill, border and top highlight are baked in,
`elevation:` (`:low`/`:mid`/`:high`) drops a matching shadow first, and
`outline: true` (or `fill: false`) draws the rounded stroke alone with no
square hairline behind it. `radius: 0` keeps the sharp path.

**Text alignment, scale and measurement.** `align:` is `:left`, `:center` or
`:right` and moves only the horizontal anchor, so a centred or right-aligned
string never jumps vertically; it behaves the same for `draw.tracked`. An
explicit `anchor_x:` wins over `align:`, and `anchor_y:` is independent.
`scale:` multiplies the chosen size (role or `size_px:`) and its tracking.
`draw.measure_text(str, spec)` returns `[w, h]` exactly as `draw.text` would
draw it (roles, track, scale included), and `draw.text_rect` returns the same
as `{ w:, h: }`.

**Raw primitives.** `draw.raw` emits an already-built primitive into the same
ordered list. A `path:` is resolved like `draw.sprite`'s: a String is
cart-relative, a registered sprite name becomes its path, and a missing asset
logs a warning through `Console.warn` and is skipped rather than rendered as
the engine's red missing-texture box. `primitive_marker` is inferred when
absent (`text:` -> `:label`, `path:` -> `:sprite`, `x2:`/`y2:` -> `:line`,
else `:solid`).

`tracked` draws one glyph at a time, which is what letter-spaced capitals are:
they read as furniture rather than as a list of strings.

Every method returns the rect it drew, so calls compose and can be hit-tested
without recomputing geometry.

**Sprite sheets.** Three helpers crop one tile out of a sheet, and each draws
it at the tile's own size unless `w:`/`h:` say otherwise:

```ruby
# A grid-packed sheet, addressed by tile index (left to right, top to bottom).
draw.sprite_tile path: 'tiles.png', index: 7,
                 tile_w: 16, tile_h: 16, cols: 8

# A horizontal strip, addressed by frame index.
draw.sprite_sheet_frame path: 'explosion.png', frame_w: 32, frame_h: 32,
                         frame_index: 1

# Any crop, by absolute source coordinates (bottom-left origin).
draw.sprite_frame path: 'tiles.png', source: { x: 32, y: 0, w: 16, h: 16 }
```

`source:` crops use DragonRuby's bottom-left origin, like every other
coordinate in the console. `sprite_tile` reads the grid from the *top* left,
the way a tileset is drawn, because that is how tile 0 is numbered.

**Two coordinate systems.** Top-level `x:`/`y:` are absolute pixels, with `y:`
measured from the *bottom* (DragonRuby's origin). `place:` positions and sizes
everything as a *fraction* of the current bounds:

```ruby
draw.within ui.panel(x: 0, top: 80, w: 400, h: 200) do
  draw.text 'centred', place: { x: 0.5, y: 0.5, anchor_x: 0.5, anchor_y: 0.5 }
end
```

Inside `place:`, `x`, `y`, `w` and `h` are all fractions. A top-level `w:`/`h:`
overrides with absolute pixels, which is what sprites and text want.

**Top-down layout.** Counting up from the bottom edge is nobody's mental model
for a menu, so widgets and draw calls accept `top:` (pixels below the top of the
screen) as an alternative to `y:`:

```ruby
ui.panel x: 40, top: 96, w: 420, h: 230     # top edge is 96px from the top
draw.within strip(0, 56) { ... }             # a 56px bar across the top
row_at 96, 2, 200, 20                        # the third row of a list
```

### Theming and type

Colours, geometry and the type ramp live in `Console::Style`, and every draw
helper reads its defaults from there. Text asks for a **role**, not a pixel
size:

```ruby
draw.text 'PAUSED', x: 640, y: 400, role: :display, align: :center
draw.text 'hull',   x: 40,  top: 28, role: :caption, color: :muted
ui.label   text: 'Wave 3', x: 40, top: 28, role: :title
```

| role | px | tracking | weight | use |
|---|---|---|---|---|
| `:display` | 104 | 3 | bold | title screens, a score that *is* the screen |
| `:title` | 64 | 1 | bold | screen and dialog headings |
| `:heading` | 42 | 1 | bold | panel titles, section breaks |
| `:body` | 26 | 0 | regular | the default: anything a player reads |
| `:small` | 21 | 0 | regular | secondary readouts, table cells |
| `:caption` | 17 | 2 | regular | tracked capitals, labelling a value |

At 1280x720 that is body text at **2.03%** of the screen width and a wordmark
at **8.13%** -- the sizes a desktop game is read at, rather than the 1.56% /
5.0% the console used to ship.

`role:` supplies `size_px:`, letter spacing and the **weight**; an explicit
`size_px:`, `size_enum:` or `track:` still wins over it. The console ships a
proportional pair -- Roboto Regular (`font.ttf`) and Roboto Bold
(`font-bold.ttf`) -- and the role picks the face: `:display`, `:title` and
`:heading` are bold, everything else is regular. Text that names neither a
role nor a size is body text, so a cart cannot fall through to DragonRuby's
default face by accident.

A face is named by token (`font: :regular`, `:bold`, `:mono`, `:cjk`), by
`mono: true`, or by path:

```ruby
draw.text '0:00.00', x: 40, top: 28, role: :small, mono: true
draw.text 'スコア',  x: 40, top: 60, role: :heading, font: :cjk
Style.set :font_cjk, 'mygame/fonts/NotoSansJP.ttf'    # or ship your own
```

`Style.get(:font_mono)` is `tiny.ttf`, for columns of numbers.
`Style.get(:font_cjk)` is Migu 1M (`font-migu.ttf`), an **opt-in** face for CJK
carts: DragonRuby has no font fallback, so a cart that draws Japanese or
Chinese text has to name a face that has the glyphs. Both licences ship with
the console: `OFL-roboto.txt` (SIL OFL 1.1) and `IPA-migu.txt` (IPA Font
License v1.0).

Change one token, several, or the whole look:

```ruby
Style.set :accent, :accent2                     # one token
Style.configure radius: 10, surface: :panel_hi  # several, plus the ramp
Style.theme :paper                              # a named look
Style.set_type :title, px: 44, track: 1          # one step of the ramp

# Scoped: the tokens are restored afterwards, even if the block raises.
Style.with(surface: :panel_hi, radius: 0) do
  draw.panel x: 24, y: 24, w: 320, h: 120
end
```

`Style.reset!` runs at every boot, so a cart cannot leak tokens (or a theme)
into the next one. Three themes ship: `:default`, `:paper` (a light surface
with dark ink, same geometry) and `:compact` (one step down the ramp, tighter
targets).

Surfaces are filled, rounded and elevated rather than outlined:

```ruby
draw.panel x: 32, y: 32, w: 384, h: 240,
           color: Style.get(:surface_raised),
           radius: Style.get(:radius),   # 6
           elevation: :mid               # 2 / 6 / 12, from :elevation
```

The dark surfaces are a real ladder. `:dark` -> `:panel` -> `:panel_hi` ->
`:border` steps at least 1.6:1 apart (1.69 / 1.76 / 1.78, measured with
`Console::Palette.contrast`), which is what makes a panel read as sitting on
the backdrop instead of being a rectangle drawn on it. `:panel_d` is the inset
tint used *inside* a surface -- a chip, a bar track, a title plate.

Tokens: `surface`, `surface_raised`, `on_surface`, `radius`, `elevation`
(`{ low: 2, mid: 6, high: 12 }`), `target` (`{ pointer: 40, primary: 52 }`),
`font`, `font_bold`, `font_mono`, `font_cjk`, `ui_sounds`, `pad`, `row_h`,
`row_gap`, and the colour names the
widgets already used (`panel`, `panel_d`, `panel_hi`, `border`, `edge`,
`selection`, `accent`, `accent2`, `text`, `muted`, `shadow`).

[`CART_STYLE.md`](CART_STYLE.md) turns those tokens into rules: type roles,
target sizes, surface rules, a banned list, and the checklist `./bin/look`
prints for every scene it captures.

### UI

Every widget takes **one options hash** and returns a Hash describing what
happened.

```ruby
ui.label    x: 0, top: 20, text: 'SCORE 100'
ui.chip     x: 0, top: 20, text: 'hp 3'
ui.panel    x: 0, top: 80, w: 400, h: 200, title: 'STATS'
ui.bar      x: 0, top: 300, w: 200, value: hp, max: max_hp
ui.pips     x: 0, top: 340, w: 200, value: 3, max: 5
ui.slider   x: 0, top: 380, w: 200, key: 'volume'
ui.button   x: 0, top: 420, w: 160, text: 'START'
ui.checkbox x: 0, top: 470, key: 'grid', text: 'grid'
ui.menu     x: 0, top: 510, w: 300, items: %w[PLAY QUIT], key: 'main'
ui.card     w: 520, h: 300          # centred modal, dims the screen
ui.hud                           # the debug overlay
ui.tracked   x: 0, top: 20, text: 'STATUS'
ui.stat_row  x: 0, top: 60, w: 200, text: 'Strength', value: 50, max: 100
ui.status_bar items: [['Week', '1'], ['Turn', '0']], money: 2500
ui.vignette                        # darkens the edges of the screen
ui.scrim     x: 0, y: 0, w: 800, h: 720   # a wash that fades out
```

**Widgets ship with a restrained depth pass by default.** Panels and buttons
cast a subtle offset shadow, panels get a hairline top highlight, titled panels a
side accent strip, and buttons move through resting, hover, focus and click
states on their own. A button can still carry a value on the right and a
second line underneath, which is what turns a list of rows into something
you can click:

```ruby
ui.panel x: 40, top: 80, w: 400, h: 200, title: 'STATS',
          accent: :accent

ui.button x: 40, top: 300, w: 400, h: 48, text: 'Assemble Frames',
           value: '120c', active_color: :good
```

The defaults are all overridable:

- `shadow:` (on `ui.panel`, `ui.button` and `ui.card`) is **on** by default;
  pass `shadow: false` for a flat surface. A fully transparent panel
  (`alpha: 0`) casts no shadow and draws no opaque decoration.
- `accent:` still draws the panel's top-left rule and recolors a titled
  panel's side strip; `accent: false` removes the accent decoration.
- Button colours resolve per state: `color:`/`hover_color:` for the resting
  and hover fills, `active_color:` for the clicked fill. The caption uses
  `text_color:` at rest and `active_text_color:` (default `:dark`) while
  clicked — `active_text_color:` wins over `text_color:` in that state, and
  `value_color:`/`sub_color:` override their own elements. `disabled: true`
  mutes all of it.
- `primary: true` (or `primary: :accent2`) makes a button **the** main
  action: an accent fill, dark ink in every state, a soft breathing glow
  behind the plate and no left accent bar. One per screen; the secondary
  buttons beside it keep the surface fill.
- Interface sounds are on by default. `ui.button` plays a built-in hover,
  press and confirm blip on state **edges** -- never on a held state, never on
  a widget's first frame. Pass `sound: false` on a button, or
  `Style.set(:ui_sounds, false)`, to silence them. No sound file and no audio
  call is needed from the cart.
- Geometry is unchanged: `w:`, `h:`, `pad:`, `title_h:` and the returned
  content `:rect` mean exactly what they did before, so an existing cart
  keeps its layout — only the surface gains the new defaults. The default
  `:dark` background is refreshed for scene carts too, before a scene's own
  `background` call can override it.

Buttons also carry runtime motion, not just state colours: hover lifts the
plate 2px, press pushes it down 2px, keyboard focus draws a 2px accent ring, and
the left accent bar grows with the state — all eased over about 8 ticks.
**Pressed is a held state** while the pointer is down on the button (or
`:accept` is held on a focused one) as well as the click frame. Hit testing
uses the resting rect, so the lifted plate stays under the pointer. The
returned hash also exposes `:pressed`, `:hover_t`, `:press_t` and
`:focus_t` for a cart that wants to drive its own decoration from the same
eased values.

Each returns `:rect` plus what matters:

```ruby
b = ui.button x: 0, y: 0, w: 160, h: 40, text: 'START'
goto :play if b[:clicked]                    # pointer or :accept while focused

m = ui.menu x: 0, y: 0, w: 300, items: items
goto :play if m[:clicked] == 'PLAY'          # also m[:index], m[:items]

s = ui.slider x: 0, y: 0, w: 200, key: 'volume', min: 0, max: 100
# s[:value] is persisted in ui_store under :key
```

**Widgets read `role:` and `Console::Style` tokens.** `ui.label`, `ui.chip`,
`ui.button`, `ui.checkbox`, `ui.menu`, `ui.bar`, `ui.slider`, `ui.panel` titles
and `ui.status_bar` all accept `role:` for their text, and geometry/colour
defaults come from `radius`, `surface`, `pad` and `target`. A scoped override
restyles a whole subtree without touching the cart's theme:

```ruby
Style.with(radius: 16, surface: :panel_hi) do
  ui.panel x: 40, top: 80, w: 320, h: 160, title: 'STATS', role: :heading
end
```

**Stacks.** `ui.stack` lays children out in flow instead of hand-computed
coordinates:

```ruby
ui.stack x: 40, top: 80, w: 320, gap: 12, padding: 16 do |s|
  s.label  text: 'SETTINGS', role: :heading
  s.button text: 'CONTINUE', id: 'continue', h: 44
  s.bar    value: hp, max: max_hp
  s.chip   text: 'ok'
end
```

Vertical is the default (top-down; row widgets and labels stretch to the inner
width, chips keep their intrinsic width unless `w:` is given).
`direction: :horizontal` runs left to right. `gap:` and `padding:` (alias
`pad:`) are pixels. Omit `h:` to let the stack size itself to its content
(place it with `top:`); `s.slot w:, h:` reserves an arbitrary rect and
`s.spacer n` leaves a gap. The convenience methods `label`, `tracked`,
`button`, `chip`, `checkbox`, `bar`, `pips`, `menu` and `panel` both place and
draw one widget. Returns `{ rect:, items:, direction:, gap:, padding: }` with
`items` in placement order.

Widgets are pointer- and keyboard/gamepad-navigable: hover a button or focus a
menu and `:accept` activates it; `:cancel` drops a button's or slider's focus.
A menu lists its items top-down (item 0 on top), and its `y:`/`top:` place the
bottom/top edge of the whole list.

### Input

One vocabulary across keyboard, gamepad and touch. A cart asks
`input.pressed?(:accept)` and never has to care which device the player is on.

```ruby
input.held?(:up)         # arrows + WASD + dpad + left analog
input.pressed?(:accept)  # space / enter / gamepad a (Switch Pro aware)
input.released?(:cancel)
input.axis_x              # -1.0 .. 1.0
input.pointer             # {x:, y:, down:, pressed:, released:}
input.clicked?(rect)      # went down inside rect
input.last_device         # :keyboard / :controller / :mouse
input.typed               # requires start_text_input
```

Actions: `:up :down :left :right :accept :cancel :pause :action_1 :action_2
:action_3 :action_4 :debug_toggle`. Add your own by extending
`Console::Input::ACTIONS`. On the keyboard `:action_1`/`:action_2` are Q/E
(kept clear of WASD, which already drives the directions); on a pad they are
L1/R1, and `:action_3`/`:action_4` are L2/R2.

#### Scripted input

`script_pointer` and `script_action` publish pointer and action state that
outranks the hardware for the next frames. Pointer position and `down:` are
sticky; `pressed:`/`released:` are one-frame edges, generated automatically
when `down:` changes state. Actions work the same way with `held:`.

```ruby
script_pointer x: 200, y: 300       # move the invisible pointer
script_pointer down: true           # one pressed frame, then held
script_pointer down: false          # one released frame
script_pointer x: 200, y: 300, pressed: true
script_action :accept, held: true   # one pressed frame, then held
script_action :accept, held: false
clear_script_pointer
clear_script_action :accept
clear_script_input                  # drop pointer and all scripted actions
```

This is what `bin/look` scripts drive, and a cart's own scripted intro can use
it to drive the same widgets a player would. `input.scripted_pointer?` reports
whether a scripted pointer is active.

### Entities

Entities are plain Hashes with a unique `id`, a `kind` tag and a rect — which
means they are already valid DragonRuby primitives.

```ruby
ship = spawn :ship, kind: :hero, x: 100, y: 100, w: 24, h: 24, sprite: :hero

each_entity(:enemy) { |e| move e, vx: e[:vx], vy: e[:vy] }
each_entity(:bullet) { |b| despawn b if b[:y] > 900 }   # despawning mid-loop is safe
toward ship, target, 4   # aim ship[:vx]/[:vy] at target, 4px per frame
entities_of(:bullet)
colliding(ship, :enemy).each { |e| despawn e }
despawn_if { |e| e[:y] > 900 }
entity_count(:enemy)

draw_entity e            # resolves animation, tint, alpha, flips

spawn :hero, x: 64, y: 200, body: { gravity: 0.4 }   # physics, stepped for you
spawn :crate, x: 96, y: 0, solid: true               # bodies collide with it
```

`body:` and `solid:` plug an entity into [Bodies](#bodies) with no second
collection to keep in sync: despawning the entity removes its body or its
collision too.

### Assets

```ruby
asset 'data/level.json'    # => 'carts/space/data/level.json'
assets_root                # => 'carts/space'
shared_assets              # => [] -- assets borrowed from the console root
```

The console resolves sprites, sounds, music, animation frames and maps for you;
`asset` is for everything else, such as `DR.read_file` on your own data files.
See [Paths are cart-relative](#paths-are-cart-relative).

### Animation

Sprite animations are discovered from the filesystem: an entity of `kind: :hero`
playing `:run` looks in `sprites/hero/run/*.png`, ordered by filename number.

```ruby
animate entity, :run                     # loops
animate entity, :hit, repeat: false      # one-shot
animate entity, :hit, repeat: false, on_finish: :idle   # one-shot, then idle
animate entity, :die, lock: 24           # uninterruptible for 24 ticks
animate entity, :walk, sheet: 'hero.png', frame_w: 16, frame_h: 20,
                 frames: 6               # a sprite sheet, cropped

animating?(entity, :run)
anim_done?(entity)
stop_anim(entity)
```

The `lock:` option is the piece samples otherwise hand-roll ~200 lines for: a
death animation cannot be cut short by a flinch.

### Sprites, and having no art yet

```ruby
sprite :hero                            # resolve a name
auto_sprite :crate, 24, 24, :warn, :frame  # generate it if there is no file
```

`auto_sprite` is the reason a cart is playable on day one. Patterns: `:solid`,
`:checker`, `:stripes`, `:frame`, `:circle`, `:ring`. Generated textures are real
textures, addressable by symbol.

`auto_sprite` makes a whole texture: it has no sheet or tile selector, and it
never overwrites a real file. A name that is *declared* as a tile in a sheet is
the exception — see
[Declaring a sprite that is a tile in a sheet](#declaring-a-sprite-that-is-a-tile-in-a-sheet).
To pull a tile out of a sheet at draw time instead, use `draw.sprite_tile` or
`draw.sprite_sheet_frame` — see [Drawing](#drawing).

Names come from the booted cart's own `sprites/` tree (indexed recursively at
boot, so `sprites/misc/star.png` is reachable as `:'misc/star'` and
`sprite(:star)`), plus anything registered through `self.assets`, plus the
console's starter art as a fallback.

### Audio

```ruby
sfx :shoot
sfx :hit, pitch: 0.8, gain: 0.5
music :title
music :level, gain: 0.6, crossfade: 0.8   # equal-power crossfade from :title
duck 0.35, duration: 2.8                  # dip music under a sting, then restore
unduck                                    # restore immediately (e.g. scene leave)
music_gain 0.4            # master volume: the playing track and every sfx
stop_music
mute
```

Music is tracked under one key, so calling `music` again swaps the track instead
of stacking loops. Repeated calls with the current track are a no-op (names are
compared as strings, so `:title` and `'title'` are the same track), so
`music :title` in a scene's `enter` is safe. Pass `crossfade:` in seconds to
fade the old track out while the new track fades in (also used as a fade-in on
the first track); without it the swap is immediate. The outgoing track's fade
channel is deleted from `args.audio` when the crossfade finishes (or as soon as
another switch replaces it), so a faded-out track actually stops.
`Console::Audio#update` runs every frame from `Console.tick`, so crossfades and
ducking advance even while a pause overlay freezes the scene.
`duck factor, duration:` (or
`duck factor: 0.35, duration: 2.8`) lowers the current track to `factor` of its
normal volume with a short attack and release, then restores it; `unduck`
cancels the dip at once. `track_gain` sets the track's own level and
`music_gain` scales everything. An unregistered sfx name plays the synth preset
of the same name if there is one (below), and is otherwise skipped rather than
crashing.

Every named sound owns one stable channel in `args.audio` (`sfx_<name>`), so
re-requesting a sound that is still playing replaces that copy instead of
stacking a second one: a long sting such as a level-complete jingle can never
pile up copies, while different sound names still play together. The engine
removes a finished non-looping entry from `args.audio` on its own; `stop_all`
clears any named channels still playing. Rapid repeats are also rate-limited:
`sfx` remembers the last play time per name and suppresses calls within 70ms
(`Console::Audio::SFX_GAP`). Different sounds never suppress each other. Set
`audio.sfx_gap = 0.12` to change the window globally, pass `gap: 0` to a single
`sfx` call to bypass it, or call `audio.reset_sfx_gap(:hit)` /
`audio.reset_sfx_gap` to forget the last play time. The synthesized fallback is
guarded and channelled the same way.

#### Synthesized sound

No sound files yet? `synth` builds retro sound effects from a waveform, so a
cart is audible before it has any audio, the way `auto_sprite` makes it
visible before it has art:

```ruby
synth :coin                                  # a preset
synth :jump, pitch: 1.2, gain: 0.5           # with playback options
synth :shoot, length: 0.3                    # a preset, overridden
synth wave: :sine, freq: 440, to: 880, length: 0.2   # from scratch
synth freq: [523, 659, 784]                  # notes played in turn
sfx :hit                                     # no hit.wav? plays the :hit preset
```

Options and defaults: `wave: :square` (`:square :sine :saw :triangle :noise`),
`freq: 440` (Hz, or a list of notes), `to:` (Hz to slide to), `length: 0.15`
(seconds), `attack: 0.005` (seconds), `volume: 0.4` and `duty: 0.5` (square
only). For `:noise`, `freq` is how often the noise changes, so lower is
rumblier.

Presets: `:blip :click :coin :jump :land :shoot :hit :hurt :explode :powerup
:gameover`. A cart can add or alias its own:
`Console::Synth::PRESETS[:zap] = { wave: :saw, freq: 2000, to: 100 }`.

Each sound is computed once and cached, then played as a sample array (the
engine's `input: [channels, rate, samples]` synthesis), so `mute` and
`music_gain` apply as they do to sfx. Calling `synth` directly rotates through
a small set of channels so synthesized layers can overlap; `sfx` always uses
the sound's named channel instead. Computing costs about 1ms per 20ms of
sound, paid on first play; to avoid a hitch from a long sound, warm it in
`setup` with `Console::Synth.samples(Console::Synth::PRESETS[:gameover])`.

### Pixel mode: art and music from code

One call in `setup` turns the whole cart into a deliberately low-resolution
pixel-art game, with no image file, no font file and no audio file. Nothing in
this section runs unless a cart asks for it: with pixel mode off, every helper
behaves exactly as it did before.

```ruby
pixel_mode 320, 180                    # 320x180 logical pixels, drawn 4x
pixel_mode 256, 144                    # 5x; 640x360 is 2x
pixel_mode?                            # true while pixel mode is on

pixel_palette swap: { accent: :gold }           # retarget a console colour token
pixel_palette colors: { gold: [255, 208, 64] }  # retune one of the sixteen

pixel_sprite :hero, grid, palette: { 'x' => :ink, 'o' => :sky }
pixel_sprite :hero_run, frames: [grid_a, grid_b], palette: { 'x' => :ink, 'o' => :sky }
pixel_sprite :hero_hurt, from: :hero, swap: { 'o' => :wine }   # by character
pixel_sprite :hero_gold, from: :hero, swap: { sky: :gold }     # by colour name
pixel_sprite? :hero                    # is this a grid sprite?
draw_sprite :hero_run, x: 40, y: 60, scale: 2, frame: 1

tune :overworld, bpm: 132,
     lead: 'e5:2 g5:2 e5:2 c5:2', bass: 'c3:4 g2:4', drums: 'k:4 h:4 s:4 h:4',
     loop: 16
render_tune :overworld                  # render now, not at first play
music :overworld, crossfade: 0.8        # the ordinary music path
```

#### Resolution

`pixel_mode` fixes a logical screen and draws it at the largest integer scale
that fits the window; what is left over is letterboxed and centred, and the fit
is recomputed every frame, so a resized window never leaves a stale border.

From then on every coordinate a cart writes is a logical pixel: draw calls, the
rects they return, the pointer, the camera, the UI layout and scene transitions.
Positions and sizes snap to whole logical pixels, and the one conversion to
screen pixels happens inside the draw layer, so a logical pixel is always a
square block of identical screen pixels.

#### Palette

Sixteen named colours, one shared table every helper reads: `ink night plum
wine rust gold lime forest teal sky sea rose sand bone steel slate`. The
console's own colour tokens (`:dark`, `:panel`, `:accent`, `:text` ...) are
aliased onto it, so `color: :accent` and `Style.get(:accent)` mean a palette
colour in pixel mode, and a cart's sprites, panels, particles and text cannot
drift apart.

`pixel_palette swap:` retargets a token, and it reaches the helpers that take
their default from that token -- a primary button's fill, a focus ring.
`pixel_palette colors:` retunes a colour. A colour the console blends itself (a
gradient band, a hover tint) snaps to the nearest of the sixteen, and a
control-state tint never snaps back to the colour it tints, so hover and pressed
are always a different swatch. Alpha still blends, and is the one documented way
to leave the palette; scene scrims and fades use it.

#### Sprites from a grid

A sprite is rows of characters plus a palette saying what each character is.
The first row is the TOP row; `.` and a space are transparent; a character with
no palette entry is transparent and warns once. The grid is rasterised once into
a real 1x texture and drawn at whole multiples with nearest-neighbour filtering,
so a 16x16 grid stays crisp at 4x. `scale:` is a whole multiple: a fractional
one is rounded to the nearest (1.6 draws at 2, 1.4 at 1), because a texture
pixel that is a fraction of a logical pixel smears the grid.

`frames:` gives one name several grids, drawn with `frame:`. `from:` plus
`swap:` makes a variant without redrawing the grid -- a red enemy and a green
one from one sprite. Colours are palette names, console tokens or an explicit
`[r, g, b]`. A swap by colour NAME is matched against what each palette entry
RESOLVES to, so `{ sky: :gold }` also finds a character painted `:accent` or
`[72, 176, 232]`; a swap that matches nothing warns instead of silently doing
nothing.

Rotation is deliberately not supported: a rotated pixel grid resamples into
mush, so `angle` is ignored for a pixel sprite. Flips are exact and stay crisp;
for turning, draw pre-drawn frames.

#### Text

In pixel mode every piece of text -- `draw.text`, `ui.button`, `ui.label`, the
HUD -- is drawn from the console's own 5x7 pixel face, authored as data in the
library, at a whole multiple of the glyph cell. Roles map to whole font scales:
`:body`, `:small` and `:caption` are 8px (one line), `:heading` 16, `:title` 24,
`:display` 32. Bold is drawn the way pixel artists draw it, the glyph twice one
pixel apart. The atlas is opaque white and the colour is applied exactly once,
as the sprite tint, so a glyph lands on the exact palette colour rather than on
that colour multiplied by itself. The face covers printable ASCII (32..126);
anything else is skipped,
with one warning per character. Outside pixel mode a single call can still ask
for the face with `pixel: true`, at the pixel ramp rather than the desktop type
scale.

#### Music from data

A tune is a tempo plus a few voices, each a string of notes, rendered once into a
mono sample array that the existing music path plays -- so looping, `crossfade:`,
`duck`, `music_gain` and `stop_music` work exactly as they do for a file.

A note is a name and octave (`c4`, `f#3`, `bb2`) or a frequency in Hz, with an
optional length in sixteenth-note steps (`e5:2`, `c3:4`); a rest is `r`, `.`, `-`
or `_`. The voices are `lead` (square), `arp`/`harmony` (thin square), `bass`
(triangle) and `drums` (`k` kick, `s` snare, `h`/`x` hat, `o` open hat), plus any
extra named voices under `voices:`. A voice is either its pattern or a hash that
tunes it: `{ pattern:, wave:, duty:, gain:, sustain: }`. `loop: <step>` plays
everything before that step once and repeats everything from it on; without it
the whole tune repeats. A `loop:` step at or past the last step would leave
nothing to repeat, so it is a whole-tune loop with no intro. `gain:` is the
master level.

Rendering is a per-sample loop, so a tune is rendered once -- at first play, or
ahead of time with `render_tune` -- and cached. A long tune costs a noticeable
moment the first time it is asked for. A registered audio file of the same name
wins over a tune.

#### What the helpers do in pixel mode

Panels are a flat fill and a whole-pixel border (no rounded skin, no shadow, no
translucent highlight), `glow_line` and `glow_circle` become hard-edged,
borders, focus rings and `draw.line` are whole logical pixels in an opaque
palette colour (alpha on them is ignored in pixel mode, so a fade is a scrim,
and a focus ring closes in on its plate as focus eases instead of fading),
`radial_gradient` and the console backdrop become flat fills, and a primary
button drops its soft glow. Everything else -- the widgets, their state motion,
scene transitions, particles, the camera -- is the same code, drawn on the
logical grid.

Behind these calls sit `Console::Pixel` (`rgb`, `nearest`, `tint`, `names`,
`colors`, `aliases`, `token`, `style`, `to_screen`, `to_logical`),
`Console::PixelSprite` (`names`, `texture`, `frame_count`, `size`,
`palette_of`), `Console::PixelFont` (`measure`, `glyph`, `covers?`) and
`Console::Tune` (`note_freq`, `parse`, `render`). `samples/lowres` is a whole
cart written this way: grid sprites, the palette, pixel text, two tunes and
`ui.button` controls.

### Camera

```ruby
camera.follow entity
camera.bounds = { x: 0, y: 0, w: 1600, h: 900 }
camera.shake 6, 12
camera.zoom = 1.5

camera.apply do
  each_entity { |e| draw_entity e }
end
```

Everything inside `apply` is world space; everything outside is screen space.
That is the usual split: world inside, HUD after.

A followed entity is tracked every frame without calling `camera.update`.
`camera.bounds` keeps the whole view (at the current zoom) inside the world, and
centres a world smaller than the screen. `camera.visible_rect` is the world
rect on screen, and the camera can be tweened like a hash
(`tween camera, :zoom, to: 2.0, in: 20`).

### Particles

```ruby
burst x: 100, y: 200                     # a shower of sparks
burst x: 100, y: 200, shake: 6           # ...with camera.shake 6
burst x: 100, y: 200, shake: [10, 16]    # ...with camera.shake 10, 16
burst x: 100, y: 200, color: :bad, count: 40, speed: 6, gravity: 0
burst :explosion, x: 100, y: 200         # a preset
burst :smoke, x: 100, y: 200, count: 4   # a preset, overridden

camera.apply do
  each_entity { |e| draw_entity e }
  draw_particles                         # not drawn unless you ask
end
```

Options and defaults: `count: 24`, `color: :warn`, `speed: 4`, `life: 30`
(ticks), `size: 3`, `gravity: 0.15`, `drag: 0.96`, `angle: 90` (degrees, up),
`spread: 360` (a narrower spread aims the burst), `grow: 0` (pixels per tick)
and `alpha: 255` (the starting alpha). `color:` may also be a list, such as
`%i[warn bad]`, picked per particle. Speed and life vary per particle; each
fades out as it dies. Particles step with the tweens, so they freeze under a
pausing overlay; `Console.particles.clear` drops them all.

| Preset | Looks like |
|---|---|
| `:sparks` | the defaults: a falling shower |
| `:explosion` | a big multicolour blast, with `camera.shake 8, 14` built in (`shake: nil` turns it off) |
| `:smoke` | slow grey puffs that rise and grow |
| `:dust` | a small low puff, for landings and footsteps |

A cart can add its own:
`Console::Particles::PRESETS[:confetti] = { color: %i[good bad accent], gravity: 0.05 }`.

Shockwave rings and sparkle flashes share the same pool and are drawn by the
same `draw_particles` call:

```ruby
ring x: 985, y: 281, max_r: 60, life: 22, thickness: 4, color: :accent2
ring x: 985, y: 281, max_r: 92, life: 26, delay: 5, color: :accent
sparkle x: 985, y: 281, size: 46, life: 18, color: :white
```

`ring` options: `x:`, `y:`, `r:` (start radius, 0), `max_r:` (80), `life:`
(24), `thickness:` (3), `color:` (`:white`), `alpha:` (220), `delay:` (0),
`ease:` (`:out_cubic`). `sparkle` takes `x:`, `y:`, `size:` (28, final ring
radius), `life:` (18), `thickness:` (2), `color:`, `alpha:` (255), `delay:`
and `ease:`, and draws an expanding ring plus a fading core. Both step with the
tweens, so they freeze under a pausing overlay. Effects draw in the order rings
→ sparkles → particles through the ordered primitives, so calling
`draw_particles` before a HUD keeps the HUD above them.
`Console.particles.clear` drops particles, rings and sparkles;
`Console.particles.effect_count` counts all three while `count` counts
particles only.

### Levels (LDTK)

[LDTK](https://ldtk.io) is supported natively. Point the console at an `.ldtk`
export and it spawns the entities and hands you the collision rects:

```ruby
map = load_map 'maps/Level_0.ldtk'
spawn_level map                       # every entity, by kind; map.solids become world solids
attach_body @ship, gravity: 0.4       # the console steps it against them

def update
  @ship.body.vx = input.axis_x * 4
  @ship.body.jump 9 if input.pressed?(:accept) && @ship.body.grounded?
end
```

Entities need no registration. The LDTK `__identifier` becomes the console
`kind`, and its fields become attributes:

```ruby
map.entities_of('Enemy').first
# { kind: :enemy, x: 64.0, y: 80.0, w: 16.0, h: 16.0,
#   health: 3,          # an Int arrives as an Integer, not "3"
#   label: 'boss',
#   home_point: { x: 96.0, y: 112.0 },   # a Point field becomes x/y
#   one_way: false }
```

Field identifiers are snake_cased, so LDTK's `MaxSpeed` becomes `:max_speed`.
Both the 1.x payload key (`value`) and the current one (`__value`) are read, so
old and new exports load the same way.

| Layer type | Becomes |
|---|---|
| `Entities` | entities in `map.entities` — unless they declare themselves solid, in which case a collision rect in `map.solids` instead |
| `IntGrid` | collision rects in `map.solids` (any non-zero cell) |
| `Tiles` / `AutoLayer` | tile records in `map.tiles` (data only, not yet drawn) |

An entity becomes collision when the **map** says so, not when the cart lists it,
so a level never has to be mirrored in console code:

| Marker | Where it is set |
|---|---|
| truthy `Solid` bool field | on the entity, or defaulted once on the entity *type* in LDTK |
| truthy `OneWay` bool field | same — a pass-through platform is still a platform, so one-way implies solid |
| `solid_entities: ['Platform']` | on the `load_map` call, naming LDTK identifiers outright |

LDTK bakes an entity type's field defaults into every placed copy, so ticking
`Solid` once on a `Platform` type in the editor marks every `Platform` in the
level. Both field markers and `solid_entities:` also compose: the option is the
escape hatch for an entity type that carries neither field.

Options: `level:` picks a level by identifier, `flip_y: false` keeps raw LDTK
coordinates, and `one_way_value: 2` marks pass-through cells.

Two things this handles that a naive loader gets wrong:

- **Coordinates.** LDTK is top-left with y growing *down*; the console is
  bottom-left with y growing *up*. Positions are flipped on load, so a platform
  near the top of the level ends up at a high `y`.
- **Point fields.** A Point stores `cx`/`cy` and has *no* `value` key at all.
  In mruby a missing key raises when chained into rather than returning nil, so
  every field is read by branching on `__type`.

### Bodies

`Console::Body` is a kinematic platformer body — deliberately not a physics
engine. There is no solver and no rigid bodies, because the games that want one
need gravity, a floor and a wall, and that is a state machine.

Attach a body to an entity and the console steps it every frame, against the
world solids plus every entity spawned with `solid: true`:

```ruby
world_solids [floor, left_wall]      # static rects; spawn_level sets map.solids
@hero = spawn :hero, x: 64, y: 400, w: 16, h: 24,
              body: { gravity: 0.4 } # or body: true for the defaults
spawn :plank, x: 120, y: 0, w: 28, h: 40, solid: true, one_way: true
attach_body @ship, gravity: 0.4      # an entity that already exists

def update
  b = @hero.body                     # also @hero[:body]
  b.vx = input.axis_x * 4
  b.jump 12 if input.pressed?(:accept) && b.grounded?
end
```

- Bodies move after tweens and animations and **before** `update`, so `update`
  reads this frame's `grounded?` / `landed?`, and the `vx` or `jump` it sets
  takes effect next frame. Like tweens, bodies freeze under a pausing overlay.
- Solid entities are read fresh every frame: tween one's `h` and its collision
  grows with its sprite; set `solid: false` or despawn it and it stops blocking.
- A body moved from outside (a tween, `@hero[:x] = 0`, `b.x = 0`) keeps the
  new position. The body's `w`/`h` default to the entity's but may be set
  separately, for a hitbox smaller than the sprite.
- A body that is also `solid:` is a crate other bodies can stand on; it never
  collides with itself. A class's `defaults` may declare `body:` too.
- `world_solids` survives `Console.entities.clear`, because level geometry
  outlives entities; `spawn_level` replaces it.

A free-standing body is stepped by hand instead:

```ruby
b = body x: 64, y: 400, w: 16, h: 24, gravity: 0.4

b.grounded?        # standing on something right now
b.landed?          # true on exactly ONE frame, the landing itself
b.wall?            # touching a wall
b.ceiling?         # head hit something
b.wall_dir         # :left / :right, the side that stopped it
b.floor            # the solid being stood on (for riding a moving platform)
b.fall_distance    # how far it has fallen since leaving the ground
b.jump 12          # set upward velocity; check grounded? yourself

b.vx = input.axis_x * 4
b.update map.solids
```

The queries above work the same on an attached body. Don't also call `update`
on one: the console already stepped it this frame.

`gravity:` is a positive magnitude that pulls *down*, even though DragonRuby's
bottom-left origin makes falling a negative `vy`.

Solids are `{ x:, y:, w:, h: }` plus an optional `one_way:` flag. A solid may
move between frames, but a body standing on it is not carried along — riding a
moving platform is left to the cart (`b.floor` names the solid underfoot). A
one-way solid only catches a
body falling onto it from above; it never blocks rising or sideways motion.

Three details do the real work:

- **Substepping.** A body falling for two seconds accumulates enough velocity to
  cross a platform in one frame, where a single-frame overlap test reports no
  collision and the body drops through the floor. Every move is split into steps
  of at most 8px and each is fully resolved.
- **Axis separation.** A wall clears `vx` but leaves `vy`, so the body slides
  down the wall instead of sticking to it.
- **Step-up.** `step_height: 16` lets the body walk over a low ledge instead of
  stopping dead at it. Off by default, because auto-stepping lets a cart walk up
  a wall it meant to be blocked by.

### Tweens and scheduling

```ruby
tween entity, :x, to: 400, in: 30
tween entity, :alpha, to: 0, in: 30, ease: :out
tween_all entity, %i[x y], from: [0, 0], to: [100, 100], in: 60

after(30) { spawn Enemy, x: 100, y: 100 }
every(60, immediate: true) { next_wave }
```

Easings: `:linear :in :out :in_out :smooth :in_cubic :out_cubic :in_out_cubic
:out_back :elastic :bounce`. `:out_back` overshoots past its target and settles
back. `Console::Tween.ease(:out_cubic, 0.5)` evaluates a named curve directly
for motion that is not a property tween. `loops: n` replays the tween n times;
add `yoyo: true` to alternate direction instead.

`stagger` tweens the same property on each target, starting each one
`stagger:` ticks after the last (default 4), with an optional base `delay:`:

```ruby
stagger cards, :x, from: 0, to: 400, in: 20, stagger: 6
stagger cards, %i[x y], to: [100, 100], in: 20, delay: 4
```

Passing an array of properties tweens each target's properties together (the
same as `tween_all`). It returns the list of created tween handles.

Timers and tweens run on the console's own clock, which stops while a pausing
`push_scene` overlay is up: a pause freezes them rather than letting them
fire the moment play resumes. A `pause: false` overlay leaves them running.

### Geometry

```ruby
center(rect)          # geometric centre (not the anchor point)
overlaps?(a, b)
inside?(rect, x, y)
percent(value, max)
columns(rect, 8, 4)
inset(rect, 10)
clamp_inside(rect, bounds)
```

### Random

```ruby
rand_int(1, 6)
rand_between(-1.5, 1.5)
pick(array)
chance(0.3)
oscillate(0.4)        # a looping 0.0..1.0 ramp
sine(1.0, 0, 20)      # centred oscillation
```

---

## Talking to a backend

The console ships a client for the **Forge** backend: player identity, an
inventory, currencies, weighted pulls, quests, achievements, leaderboards and
a turn-based arena. It speaks the JSON API under `/api/games/:game_key`, and
it is written so a cart never has to think about HTTP.

Three files make it up, and each is useful on its own:

| File | What it is |
|---|---|
| `app/console/json.rb` | `Console::JSON` — a JSON generator, written from scratch because mruby has none, and a parser around `DR.parse_json` |
| `app/console/http.rb` | `Console::Http` — the transport: header building, the poll-based deadline, the retry policy, and the `Op` handle |
| `app/console/net.rb` | `Console::Net` — configuration, the session, the endpoints, storage, error mapping |

### Nothing blocks

DragonRuby has no threads and no callbacks into user code at an arbitrary
moment, so **every call answers a handle and returns immediately**:

```ruby
net_config base_url: 'https://forge.jleb.dev', game_key: 'ember_gacha'

net_sign_in_guest(display_name: 'Ember').on_complete do |result|
  if result.succeeded?
    puts "signed in as #{result.json['player']['display_name']}"
    load_catalogue
  else
    warn "sign-in failed: #{result.error['message']}"
  end
end

def load_catalogue
  net_catalog(kind: 'drop_tables').on_complete do |result|
    @drop_tables = result.json['drop_tables'] if result.succeeded?
  end
end
```

The handle is a `Console::Http::Op`:

```ruby
op.complete?      # settled, one way or the other
op.succeeded?     # settled with a 2xx
op.failed?        # settled with anything else
op.status         # the HTTP status, or 0 for a transport failure
op.body           # the raw response body
op.json           # the parsed body, or nil
op.error          # { 'code' =>, 'message' =>, 'details' => }, or nil
```

A failed request never raises into the cart. Only a missing configuration
raises, and it raises from the method you called, so the mistake shows up
while you are making it.

### Configuration

```ruby
net_config base_url: 'https://forge.jleb.dev',   # the origin, without /api
            game_key: 'ember_gacha',             # the slug in the games table
            timeout_polls: 300,                  # the deadline, in frames
            storage_path: 'forge/player.json',   # where the session is kept
            auto_poll: true                      # the console polls for you
```

`timeout_polls` is a deadline in **polls**, not seconds, because DragonRuby
has no timeout parameter: 300 polls is 5 seconds at 60 fps.

`storage_path` holds the device id, the device secret and the token. Keep it
out of the cart's own directory — a published cart ships its directory, and
the file would ship with it.

### The methods

Session:

```ruby
net_session                      # what the client knows, without the network
net_sign_in_guest(display_name: 'Ember')
net_sign_in_account(email: 'player@example.com', password: '...', bind_device: true)
net_sign_in_web(device_id: 'dev_...')   # web builds only
net_link_account(device_id: 'dev_...', device_secret: '...')
net_sign_out
net_refresh_session
```

Reads:

```ruby
net_me
net_catalog(kind: 'items' | 'drop_tables' | 'achievements' | 'quests' |
                   'leaderboards' | 'progressions', cursor: nil, limit: nil)
net_drop_table(drop_table: 'standard_summon')
net_inventory(cursor: nil, limit: nil, item_key: nil)
net_currencies
net_currency(currency: 'shards')
net_quests(cursor: nil, limit: nil)
net_achievements(cursor: nil, limit: nil)
net_leaderboard(board: 'roster_power', limit: nil, after: nil, scope: nil)
net_leaderboard_me(board: 'roster_power')
net_matches(cursor: nil, limit: nil, status: nil)
net_match(match: '9a3c...', since_version: nil)
```

Mutations:

```ruby
net_pull(drop_table: 'standard_summon', count: 10)
net_grant(items: [['ember_mage', 1]], reason: 'quest_reward')
net_consume(items: [['ember_mage', 1]], reason: 'team_setup')
net_spend_currency(currency: 'shards', quantity: 100, reason: 'pull')
net_earn_currency(currency: 'shards', quantity: 100, reason: 'quest_reward')
net_quest_progress(quest: 'first_pull', amount: 1, metadata: {})
net_unlock_achievement(achievement: 'first_ten', proof: { matches: 3 })
net_run_start(board: 'roster_power', seed: nil, deterministic: false)
net_run_finish(run: 'b1f0...', score: 4820, tick_count: 3600, input_log: '', metadata: {})
net_submit_score(board: 'roster_power', score: 4820, metadata: {})
net_match_create(mode: 'arena_ghost', opponent_type: 'stored_team', opponent_uid: 'K3F9QX2ZB7')
net_match_join(match: '9a3c...')
net_match_move(match: '9a3c...', move: { action: 'attack' }, expected_state_version: 4)
net_match_forfeit(match: '9a3c...', reason: 'player_quit')
net_save_team(characters: ['ember_mage', 'cinder_squire', 'ash_drake'])
```

And an escape hatch, for an endpoint the client does not know yet:

```ruby
net_request(method: 'POST', path: '/players/me/thing', body: {}, idempotent: false)
```

### Retries, deadlines and idempotency

The client is careful about the things that bite:

- **A retry reuses the idempotency key.** A pull that fails on the way back
  is retried with the *same* key, so the server replays the first answer
  instead of charging twice.
- **A transport failure or a 5xx is retried** on a backoff of 30, 90 and 270
  polls: tried once, then retried up to three times.
- **A 429 waits.** The client waits for `Retry-After` (converted to polls at
  60 fps, 300 polls when the header is missing) and retries once.
- **A 4xx is never retried.** It is an answer, not a hiccup.
- **A roster has its own write.** `net_grant` hands out items; it
  cannot say *which* three characters a player picked for the arena, because
  its shape is a list of item keys and quantities. `net_save_team` posts the
  three keys to the team endpoint instead, and the server answers with the
  roster it stored.
- **A body says what it is.** A JSON post carries
  `Content-Type: application/json` and a form post carries
  `Content-Type: application/x-www-form-urlencoded`, unless the caller
  set the content type itself. A server that cannot tell what a body is
  cannot parse it, and answers 400 for a field the request did carry.
- **The token never reaches a log line.** The `Authorization` header and the
  device secret are redacted from anything the client prints.

### The web and the desktop are different

| | Desktop | Web |
|---|---|---|
| How you sign in | `net_sign_in_guest` (a device credential) or `net_sign_in_account` | `net_sign_in_web`, which reads the site's session cookie |
| The cookie | none | the browser sends it, because the game is served from the same origin as the API |
| `base_url` | any origin | **must be the origin the game was served from**: a web build cannot make a cross-origin request at all, and the client warns loudly when it can tell that the two differ |

The web flow mints a short-lived token from the cookie; the desktop flow
proves who you are with a device secret, or with an email and a password. A
desktop guest that later signs in with an account can hand its progress over
with `net_link_account`.

### The frame order changed

The network poll runs at **step 0** of `Console.tick`, before the input
snapshot, so a response that lands this frame is visible to this frame's
scene update. The frame order at the top of `app/console/core.rb` says so.

---

## Samples included

These live in `samples/`, and are the carts the console ships with.

| Cart | What it shows |
|---|---|
| `hello` | the smallest interesting cart; no assets, generated textures |
| `starter` | the tracked starter template: two scenes, runtime button states/motion, fade + slide transitions, rings/sparkles/bursts under the UI, and a `look.script` capture sequence |
| `arcade` | a playable MVP: scenes, waves, shooting, camera, shake, tweens, pause overlay, game over |
| `widgets` | every UI widget, laid out as a live reference |
| `ldtk` | LDTK end to end: loads a real `.ldtk` from its own `maps/`, spawns its entities, runs a body on its solids |
| `selftest` | the console's own test suite, with its fixtures |
| `lowres` | pixel mode end to end: grid sprites, the sixteen-colour palette, pixel text and two tunes, with no image or audio file |

Each one owns the files it uses — `samples/arcade/sprites/`, `samples/ldtk/maps/`,
`samples/selftest/fixtures/` — which is what makes them independent. A one-off
screenshot comes from `--shot`; `./bin/look <cart>` writes one per scene into
`shots/look/<cart>/` and prints the checklist to score them against (see
[CART_STYLE.md](CART_STYLE.md)).

They are samples, not your work: copy one into `carts/` to start from it
rather than editing it where it lives — `./bin/new-cart <name>` does exactly
that with `samples/starter/`, renaming the class and title and copying its
`look.script`.

---

## Tests

```sh
./bin/run-test
```

525 tests / 4198 assertions, executed **inside the real DragonRuby runtime** —
against the real renderer, the real output collections and the real mruby build,
not a stand-in. The suite covers geometry, strings, palettes, the style tokens
and type ramp, asset scoping and cart isolation, the sprite index and procedural
generation, drawing and coordinate systems (including rounded and elevated
surfaces and rings), tweens and easing (including cubic, out-back and stagger),
particles/rings/sparkles and their ordering under the UI, scenes and declarative
transitions, entities, animation, the camera, widgets and their runtime state
motion, input and scripted input, cart selection and pinning, the `--look`
capture loop and look scripts, CLI key normalization, the sfx rate guard, the
starter template, LDTK loading, platformer collision, pixel mode (resolution,
palette swaps and state tints), grid sprites, the pixel face, tunes rendered to
samples, the runtime wiring, and the backend client (JSON generation, the
polling transport, retries, idempotency, storage and error mapping).

It prints a machine-readable summary:

```
CONSOLE_TEST_STATUS=PASS TESTS=525 ASSERTIONS=4198 FAILURES=0
```

`./bin/smoke` additionally boots every cart headlessly and fails if any raises.
On Windows `dragonruby.exe` is a GUI program whose stdout cannot be captured, so
`run-test.bat` and `smoke.bat` read the engine's `..\logs\console.log` instead.

---

## Notes on mruby

DragonRuby embeds **mruby 3.0**, which is not Ruby. The console is written
against what mruby actually provides, and a few things are worth knowing because
they shaped the design:

- **No `Regexp`.** All string handling goes through `Console::Str`.
- **`/` is always float division.** `181 / 20` is `9.05`, not `9` as in CRuby.
  Any index or grid maths needs an explicit `.to_i`, or a level's tiles end up
  each at a slightly different position.
- **`outputs.solids` is deprecated.** Fills are emitted as sprites with
  `path: :solid`, which shares the sprite pipeline's texture caching.
- **A trailing `key: value` list binds to the *first* optional parameter**, not
  the last. Every widget and draw helper therefore takes exactly one options
  hash — otherwise `ui.panel x: 0, y: 0, w: 200, h: 200` silently puts the whole
  hash into `x`.
- **The origin is bottom-left**, so `y:` counts up from the bottom. Widgets and
  draw calls take `top:` to avoid the mental arithmetic.
- **`DR.list_files` is not recursive**, so the sprite index walks directories
  itself using `DR.stat_file`.
- **`controller_one.key_down?(:accept)` raises** — `accept`/`cancel` are
  top-level properties, not valid dynamic key lookups. The console resolves the
  physical button and swaps it on a Switch Pro pad.
- **DragonRuby owns the `--test` switch**, so the console's own runner is
  `--selftest`.

## License

The console is yours. DragonRuby itself is licensed by DragonRuby LLC; see
`../eula.txt`.

The bundled fonts keep their own licences, and both texts ship beside them:
Roboto Regular and Roboto Bold under the SIL Open Font License 1.1
(`OFL-roboto.txt`), and Migu 1M under the IPA Font License v1.0
(`IPA-migu.txt`).