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
#
# A cart with a look.script (in its root) or an explicit --look-script runs
# that instead: one command per frame drives scenes, transitions and scripted
# input, and captures named frames. See Look.parse_script for the grammar.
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
      @script = nil
      @script_index = 0
      @wait_ticks = 0

      script_path = find_script options[:script]
      if options.key?(:script) && !options[:script].nil? && script_path.nil?
        Console.warn "look: script not found: #{options[:script]}"
        @done = true
        Console.quit_after = Kernel.tick_count + RUNWAY
        return self
      end
      if script_path
        text = DR.read_file script_path
        @script = parse_script text
        @script_path = script_path
        Console.debug "look: script #{script_path} (#{@script.size} command(s)) into #{@dir}"
        return self
      end

      if @names.size > 0
        # Start from a known scene: a cart's setup may have left the stack
        # somewhere else, and a capture that depends on that is not
        # repeatable.
        Console.scenes.goto @names[0]
      end
      Console.debug "look: #{capture_count} capture(s) into #{@dir}, #{@dwell} frames each"
      self
    end

    def script_path
      @script_path
    end

    def scripted?
      !@script.nil?
    end

    # Find the capture script: an explicit path (console-relative, or relative
    # to the cart) wins; otherwise <cart root>/look.script if it exists.
    def find_script(explicit)
      if explicit && !explicit.to_s.empty?
        p = explicit.to_s
        return p if DR.stat_file p
        root = Console.assets_root
        if root
          alt = Console::Str.chomp_slash(root) + '/' + p
          return alt if DR.stat_file alt
        end
        return nil
      end
      root = Console.assets_root
      return nil unless root
      candidate = Console::Str.chomp_slash(root) + '/look.script'
      DR.stat_file(candidate) ? candidate : nil
    end

    # Parse a look script into commands. One command per line; # starts a
    # comment. The grammar is deliberately tiny:
    #
    #   wait 12                      let that many frames pass
    #   capture hover                shots/look/<cart>/hover.png
    #   pointer 200 300              scripted pointer position
    #   down | up                    scripted pointer press / release
    #   action accept down|up|press  scripted logical action
    #   scene play transition slide duration 14
    #   goto title transition fade
    #   push pause transparent dim 160
    #   pop transition rise
    #   transition slide duration 14  set the default for later changes
    #   quit
    def parse_script(text)
      cmds = []
      Console::Str.lines(text).each do |line|
        code = line.to_s
        # A CRLF script (a Windows checkout or editor) must not leave a \r on
        # the last token: tokens are split on spaces, not whitespace.
        if code.length > 0 && code[code.length - 1] == "\r"
          code = code[0, code.length - 1]
        end
        at = code.index '#'
        code = code[0, at] if at
        code = code.strip
        next if code.length == 0
        tokens = code.split(' ')
        next if tokens.size == 0
        cmd = tokens[0]
        case cmd
        when 'wait'
          cmds << { cmd: :wait, ticks: (tokens[1] || '1').to_i }
        when 'capture'
          name = tokens[1] || "capture-#{cmds.size + 1}"
          cmds << { cmd: :capture, name: name }
        when 'scene', 'goto'
          opts = parse_flags tokens, 2
          cmds << { cmd: :goto, name: tokens[1], options: opts }
        when 'push'
          opts = parse_flags tokens, 2
          cmds << { cmd: :push, name: tokens[1], options: opts }
        when 'pop'
          cmds << { cmd: :pop, options: parse_flags(tokens, 1) }
        when 'transition'
          cmds << { cmd: :transition, type: tokens[1].to_sym,
                    options: parse_flags(tokens, 2) }
        when 'pointer'
          cmds << { cmd: :pointer, x: (tokens[1] || '0').to_f,
                    y: (tokens[2] || '0').to_f }
        when 'down'
          cmds << { cmd: :down }
        when 'up'
          cmds << { cmd: :up }
        when 'action'
          cmds << { cmd: :action, action: tokens[1].to_sym,
                    state: (tokens[2] || 'press') }
        when 'quit'
          cmds << { cmd: :quit }
        else
          Console.warn "look script: unknown command '#{cmd}'"
          cmds << { cmd: :noop, raw: code }
        end
      end
      cmds
    end

    # Parse transition modifiers from tokens[start..]: transition TYPE,
    # duration N, distance N, transparent, dim N.
    def parse_flags(tokens, start)
      opts = {}
      i = start
      while i < tokens.size
        t = tokens[i]
        if t == 'transition' && tokens[i + 1]
          opts[:transition] = tokens[i + 1].to_sym
          i += 2
        elsif t == 'duration' && tokens[i + 1]
          opts[:duration] = tokens[i + 1].to_i
          i += 2
        elsif t == 'distance' && tokens[i + 1]
          opts[:distance] = tokens[i + 1].to_i
          i += 2
        elsif t == 'transparent'
          opts[:transparent] = true
          i += 1
        elsif t == 'dim' && tokens[i + 1]
          opts[:dim] = tokens[i + 1].to_i
          i += 2
        else
          i += 1
        end
      end
      opts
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
      return tick_script if @script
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

    def tick_script
      if @wait_ticks > 0
        @wait_ticks -= 1
        return nil
      end
      if @script_index >= @script.size
        finish_script
        return nil
      end
      cmd = @script[@script_index]
      @script_index += 1
      run_command cmd
      @done = true if cmd[:cmd] == :quit
      if !@done && @script_index >= @script.size && @wait_ticks <= 0
        finish_script
      end
      nil
    end

    def finish_script
      @done = true
      Console.quit_after = Kernel.tick_count + RUNWAY
      nil
    end

    def run_command(cmd)
      case cmd[:cmd]
      when :wait
        @wait_ticks = cmd[:ticks].to_i
      when :capture
        name = cmd[:name].to_s
        name = name + '.png' unless name.end_with?('.png')
        path = "#{@dir}/#{name}"
        Console.screenshot path
        captured << path
        Console.debug "look: captured #{path}"
      when :goto
        Console.scenes.goto cmd[:name].to_sym, cmd[:options]
      when :push
        Console.scenes.push cmd[:name].to_sym, cmd[:options]
      when :pop
        Console.scenes.pop cmd[:options]
      when :transition
        Console.scenes.transition cmd[:type], cmd[:options]
      when :pointer
        Console.input.script_pointer x: cmd[:x], y: cmd[:y]
      when :down
        Console.input.script_pointer down: true
      when :up
        Console.input.script_pointer down: false
      when :action
        apply_script_action cmd[:action], cmd[:state].to_s
      when :quit
        finish_script
      else
        nil
      end
    end

    def apply_script_action(action, state)
      if state == 'down'
        Console.input.script_action action, held: true
      elsif state == 'up'
        Console.input.script_action action, held: false
      elsif state == 'release'
        Console.input.script_action action, released: true
      else
        Console.input.script_action action, pressed: true
      end
    end
  end
end
