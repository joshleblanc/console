# Console::Look -- capture every scene of a cart in one headless run.
#
#   ./bin/look arcade            one PNG per scene, into shots/look/arcade/
#   ./bin/look widgets --dwell 90
#
# This is the render half of the render-and-critique loop in CART_STYLE.md:
# boot the cart once, let each scene settle for a fixed number of frames,
# capture it, move to the next scene, and quit when the list runs out. The
# PNGs are what a reviewer scores against CART_STYLE.md -- a cart is not done
# until every capture passes.
#
# It is built from what was already here rather than from a new harness:
# scenes come from Console.scenes, navigation is the same goto that `--scene`
# uses, and the images come out of the same screenshot path as `--shot`. So a
# look capture is the renderer a player sees, not a mock of it.
#
# Scenes are captured standalone: each one is entered from a clean stack, so
# an overlay scene (a pause menu) is captured on its own rather than over the
# gameplay it normally sits on. That is a review of the overlay's own layout,
# which is what a checklist item like "nothing overlaps" is asking about.
module Console
  module Look
    extend self

    # Frames a scene gets to settle before it is captured. A scene that fades
    # in, tweens its title or starts moving looks wrong at frame 1 and right
    # here; 45 frames is under a second and keeps a whole cart quick.
    DWELL = 45

    # Frames between the last capture and the quit. The engine needs a frame
    # to encode a PNG, so quitting on the same tick loses the image.
    RUNWAY = 4

    def active?
      !@dir.nil?
    end

    def dir
      @dir
    end

    def names
      @names ||= []
    end

    def captured
      @captured ||= []
    end

    def done?
      @done ? true : false
    end

    # Start capturing into `path` (relative to the game directory).
    #
    # `dwell:` overrides DWELL. A cart with no scenes is a single capture of
    # the cart itself, so look is not only for scene carts.
    def start(path, options = {})
      @dir = Console::Str.chomp_slash path.to_s
      @dwell = options[:dwell].nil? ? DWELL : options[:dwell].to_i
      @dwell = 1 if @dwell < 1
      @names = Console.scenes.names
      @names = [] unless @names.size > 0
      @index = 0
      @since = 0
      @captured = []
      @done = false
      if @names.size > 0
        # Start from a known scene: a cart's setup may have left the stack
        # somewhere else, and a capture that depends on that is not
        # repeatable.
        Console.scenes.goto @names[0]
      end
      Console.debug "look: #{capture_count} capture(s) into #{@dir}, #{@dwell} frames each"
      self
    end

    def capture_count
      @names.size > 0 ? @names.size : 1
    end

    # The scene name a given capture stands for. A cart without scenes is
    # captured under its own name.
    def scene_name(index)
      return Console.cart_name if @names.size == 0
      @names[index]
    end

    # where a capture is written: shots/look/arcade/01-title.png
    def capture_path(index)
      n = index + 1
      number = n < 10 ? "0#{n}" : n.to_s
      "#{@dir}/#{number}-#{scene_slug(scene_name(index))}.png"
    end

    def scene_slug(name)
      name.to_s
    end

    # One frame of the capture schedule. Called by Console.tick.
    def tick
      return unless active?
      return if @done
      @since += 1
      return if @since < @dwell

      path = capture_path(@index)
      Console.screenshot path
      captured << path
      Console.debug "look: captured #{path}"

      @index += 1
      @since = 0
      if @index < @names.size
        Console.scenes.goto @names[@index]
      else
        @done = true
        # Runway before the quit, so the last PNG is actually encoded.
        Console.quit_after = Kernel.tick_count + RUNWAY
      end
      nil
    end
  end
end
