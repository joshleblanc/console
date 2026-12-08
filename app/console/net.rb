# Console::Net -- the game-facing surface of the Forge backend client.
#
# A cart configures the client once and then calls the endpoint methods bare:
#
#   net_config base_url: 'https://forge.jleb.dev', game_key: 'ember_gacha'
#
#   net_sign_in_guest(display_name: 'Ember').on_complete do |result|
#     load_catalogue if result.succeeded?
#   end
#
#   def load_catalogue
#     net_catalog(kind: 'drop_tables').on_complete do |result|
#       @drop_tables = result.json['drop_tables'] if result.succeeded?
#     end
#   end
#
# Every method answers a Console::Http::Op. Nothing blocks and nothing raises
# into the cart: a failed request is a failed Op. Only a missing
# configuration raises, and it raises immediately, from the calling method,
# so the mistake is obvious while it is being made.
#
module Console
  class Net
    # Where the device id, the device secret and the token are kept.
    #
    # This path is relative to the game's data directory, which is not
    # shipped when a cart is published. A cart that points it somewhere
    # inside its own directory would publish its own credentials.
    DEFAULT_STORAGE_PATH = 'forge/player.json'

    # The default deadline for one request, in polls.
    DEFAULT_TIMEOUT_POLLS = 300

    # The catalogue endpoints, and the path each one answers on.
    CATALOG_PATHS = {
      'items' => '/items',
      'drop_tables' => '/drop_tables',
      'achievements' => '/achievements',
      'quests' => '/quests',
      'leaderboards' => '/leaderboards',
      'progressions' => '/progressions'
    }

    # The shared client the console's net_* API talks to.
    def self.instance
      @instance ||= Console::Net.new
    end

    # Poll the shared client. Console.tick calls this at step 0, so a
    # response that lands this frame is usable this frame.
    def self.tick
      instance.tick if instance.auto_poll?
    end

    # The device id, the device secret and the token, in one file.
    class Storage
      # The default file backend: DragonRuby's sandboxed flat files.
      class Files
        def read(path)
          DR.read_file path
        rescue
          nil
        end

        def write(path, text)
          DR.write_file path, text
          true
        rescue
          false
        end
      end

      attr_accessor :path

      def initialize(path = DEFAULT_STORAGE_PATH, files = nil)
        @path = path || DEFAULT_STORAGE_PATH
        @files = files || Files.new
      end

      # The stored session, or nil when there is none: the file is missing,
      # torn, or not a JSON object.
      def read
        text = @files.read @path
        return nil if text.nil?
        data = Console::JSON.parse text
        return nil unless data.is_a?(Hash)
        data
      end

      def write(data)
        @files.write @path, Console::JSON.generate(data)
      end
    end

    attr_reader :config, :http, :storage
    attr_reader :token, :token_expires_at, :player, :player_uid
    attr_reader :device_id, :device_secret

    def initialize(options = {})
      @config = {
        base_url: nil,
        game_key: nil,
        timeout_polls: DEFAULT_TIMEOUT_POLLS,
        storage_path: DEFAULT_STORAGE_PATH,
        auto_poll: true,
        game_version: "console #{Console::Version::STRING}"
      }
      @http = Http.new(transport: options[:transport],
                       timeout_polls: @config[:timeout_polls])
      @storage = Storage.new @config[:storage_path], options[:files]
      @logger = options.key?(:logger) ? options[:logger] : default_logger
      @token = nil
      @token_expires_at = nil
      @player = nil
      @player_uid = nil
      @device_id = nil
      @device_secret = nil
      @loaded = false
      @configured_game_key = nil
    end

    # --- configuration ---------------------------------------------------

    # Apply the configuration. Called by net_config.
    def configure(options = {})
      if options[:base_url]
        @config[:base_url] = options[:base_url].to_s
      end
      if options[:game_key]
        key = options[:game_key].to_s
        # A different game means a different player, and the token of one
        # game is not valid in another.
        if @configured_game_key && @configured_game_key != key
          clear_session
        end
        @config[:game_key] = key
        @configured_game_key = key
      end
      @config[:timeout_polls] = options[:timeout_polls].to_i if options[:timeout_polls]
      @config[:storage_path] = options[:storage_path].to_s if options[:storage_path]
      @config[:auto_poll] = options[:auto_poll] unless options[:auto_poll].nil?
      @config[:game_version] = options[:game_version].to_s if options[:game_version]
      @http.timeout_polls = @config[:timeout_polls]
      @storage.path = @config[:storage_path]
      load_storage
      warn_if_cross_origin
      self
    end

    def configured?
      @config[:base_url].to_s.length > 0 && @config[:game_key].to_s.length > 0
    end

    def auto_poll?
      @config[:auto_poll] ? true : false
    end

    # --- session ---------------------------------------------------------

    # The current session, without touching the network.
    def session
      Http.resolved session_state
    end

    # What the client knows about the session right now.
    def session_state
      state = 'none'
      if @token
        kind = @player.nil? ? nil : @player['kind']
        state = if kind == 'account' then 'account'
                elsif kind == 'guest' then 'guest'
                else 'signed_in'
                end
      end
      {
        'state' => state,
        'player' => @player,
        'expires_at' => @token_expires_at
      }
    end

    # Register or resume a guest player (S1).
    def sign_in_guest(options = {})
      ensure_configured!
      @device_id ||= generate_device_id
      save_device
      body = { 'device_id' => @device_id }
      body['device_secret'] = @device_secret if @device_secret
      body['display_name'] = options[:display_name].to_s if options[:display_name]
      op = api_post '/sessions/guest', body, idempotent: false
      op.on_complete { |result| adopt_session result if result.succeeded? }
      op
    end

    # Sign in with a Forge account (S2).
    def sign_in_account(options = {})
      ensure_configured!
      email = options[:email].to_s
      password = options[:password].to_s
      if email.length == 0 || password.length == 0
        raise 'net_sign_in_account: email and password are both required'
      end
      @device_id ||= generate_device_id
      save_device
      body = { 'email' => email, 'password' => password }
      if options[:bind_device] != false
        body['device_id'] = @device_id
        body['device_secret'] = @device_secret if @device_secret
      end
      op = api_post '/sessions/account', body, idempotent: false
      op.on_complete { |result| adopt_session result if result.succeeded? }
      op
    end

    # Mint a play token from the website session cookie (S3).
    #
    # Same origin only: the browser sends the cookie because the game was
    # served from the same origin as the API.
    def sign_in_web(options = {})
      ensure_configured!
      unless web?
        Console.warn 'net_sign_in_web: the web flow needs the game to be served from the same origin as the API'
      end
      body = {}
      body['device_id'] = options[:device_id].to_s if options[:device_id]
      op = api_post '/sessions/web', body, idempotent: false
      op.on_complete { |result| adopt_session result if result.succeeded? }
      op
    end

    # Claim the guest player on this device into the account player (S6).
    def link_account(options = {})
      ensure_configured!
      device_id = options[:device_id].to_s
      secret = options[:device_secret].to_s
      if device_id.length == 0 || secret.length == 0
        raise 'net_link_account: device_id and device_secret are both required'
      end
      body = { 'device_id' => device_id, 'device_secret' => secret }
      op = api_post '/players/me/link_account', body
      op.on_complete { |result| adopt_session result if result.succeeded? }
      op
    end

    # Revoke the current token (S5) and forget it locally.
    def sign_out
      ensure_configured!
      op = api_post '/sessions/current/revoke', {}
      @token = nil
      @token_expires_at = nil
      save_storage
      op
    end

    # Re-mint a token with whatever credential is stored.
    def refresh_session(options = {})
      ensure_configured!
      if @device_id && @device_secret
        return sign_in_guest options
      end
      return sign_in_web options if web?
      Http.failed 'no_credentials',
                      'no stored device credential to refresh the session with'
    end

    # --- reads -----------------------------------------------------------

    # The player, with currencies, progressions and counts (P1).
    def me(options = {})
      api_get '/players/me'
    end

    # One of the catalogue lists (C1, C2, C4, C5, C6, C7).
    def catalog(options = {})
      kind = (options[:kind] || 'items').to_s
      path = CATALOG_PATHS[kind]
      raise "net_catalog: unknown kind #{kind}" if path.nil?
      api_get path, page_query(options)
    end

    # One drop table, with its entries and their weights (C3).
    def drop_table(options = {})
      key = options[:drop_table].to_s
      raise 'net_drop_table: drop_table is required' if key.length == 0
      api_get "/drop_tables/#{Http.url_encode(key)}"
    end

    # What the player owns (P2).
    def inventory(options = {})
      query = page_query options
      query['item_key'] = options[:item_key].to_s if options[:item_key]
      api_get '/players/me/inventory', query
    end

    # Every currency balance (P3).
    def currencies(options = {})
      api_get '/players/me/currencies'
    end

    # One currency balance (P4).
    def currency(options = {})
      key = options[:currency].to_s
      raise 'net_currency: currency is required' if key.length == 0
      api_get "/players/me/currencies/#{Http.url_encode(key)}"
    end

    # The player's quests (P8).
    def quests(options = {})
      api_get '/players/me/quests', page_query(options)
    end

    # The player's achievements (P10).
    def achievements(options = {})
      api_get '/players/me/achievements', page_query(options)
    end

    # A leaderboard (L3).
    def leaderboard(options = {})
      board = options[:board].to_s
      raise 'net_leaderboard: board is required' if board.length == 0
      query = {}
      query['limit'] = options[:limit] if options[:limit]
      query['after'] = options[:after] if options[:after]
      query['scope'] = options[:scope].to_s if options[:scope]
      api_get "/leaderboards/#{Http.url_encode(board)}/entries", query
    end

    # The player's own entry on a leaderboard (L4).
    def leaderboard_me(options = {})
      board = options[:board].to_s
      raise 'net_leaderboard_me: board is required' if board.length == 0
      api_get "/leaderboards/#{Http.url_encode(board)}/entries/me"
    end

    # The player's matches (M2).
    def matches(options = {})
      query = page_query options
      query['status'] = options[:status].to_s if options[:status]
      api_get '/matches', query
    end

    # One match (M3).
    def match(options = {})
      key = options[:match].to_s
      raise 'net_match: match is required' if key.length == 0
      query = {}
      query['since_version'] = options[:since_version] if options[:since_version]
      api_get "/matches/#{Http.url_encode(key)}", query
    end

    # --- mutations -------------------------------------------------------

    # A pull. The server draws (G1).
    def pull(options = {})
      key = options[:drop_table].to_s
      raise 'net_pull: drop_table is required' if key.length == 0
      body = { 'drop_table_key' => key, 'count' => (options[:count] || 1).to_i }
      api_post '/players/me/pulls', body
    end

    # Grant items (P5).
    def grant(options = {})
      body = { 'items' => item_pairs(options[:items]) }
      body['reason'] = options[:reason].to_s if options[:reason]
      api_post '/players/me/inventory/grants', body
    end

    # Remove items (P6).
    def consume(options = {})
      body = { 'items' => item_pairs(options[:items]) }
      body['reason'] = options[:reason].to_s if options[:reason]
      api_post '/players/me/inventory/consumptions', body
    end

    # Spend currency (P7). The quantity is negative.
    def spend_currency(options = {})
      currency_transaction options, -quantity_of(options)
    end

    # Earn currency (P7). The quantity is positive.
    def earn_currency(options = {})
      currency_transaction options, quantity_of(options)
    end

    # Report progress on a client-reported quest (P9).
    def quest_progress(options = {})
      key = options[:quest].to_s
      raise 'net_quest_progress: quest is required' if key.length == 0
      body = { 'amount' => (options[:amount] || 0).to_i }
      body['metadata'] = options[:metadata] if options[:metadata]
      api_post "/players/me/quests/#{Http.url_encode(key)}/progress", body
    end

    # Unlock a client-verifiable achievement (P11).
    def unlock_achievement(options = {})
      key = options[:achievement].to_s
      raise 'net_unlock_achievement: achievement is required' if key.length == 0
      body = {}
      body['proof'] = options[:proof] if options[:proof]
      api_post "/players/me/achievements/#{Http.url_encode(key)}/unlock", body
    end

    # Start a scoreable run (L1).
    def run_start(options = {})
      board = options[:board].to_s
      raise 'net_run_start: board is required' if board.length == 0
      body = { 'board_key' => board }
      body['seed'] = options[:seed].to_s if options[:seed]
      body['deterministic'] = options[:deterministic] ? true : false
      api_post '/runs', body
    end

    # Finish a run and submit its score (L2).
    def run_finish(options = {})
      key = options[:run].to_s
      raise 'net_run_finish: run is required' if key.length == 0
      body = { 'score' => options[:score] }
      body['tick_count'] = options[:tick_count].to_i if options[:tick_count]
      body['input_log'] = options[:input_log].to_s if options[:input_log]
      body['metadata'] = options[:metadata] if options[:metadata]
      api_post "/runs/#{Http.url_encode(key)}/finish", body
    end

    # Submit a score without a run (L5).
    def submit_score(options = {})
      board = options[:board].to_s
      raise 'net_submit_score: board is required' if board.length == 0
      body = { 'score' => options[:score] }
      body['metadata'] = options[:metadata] if options[:metadata]
      api_post "/leaderboards/#{Http.url_encode(board)}/entries", body
    end

    # Create a match (M1).
    def match_create(options = {})
      mode = options[:mode].to_s
      raise 'net_match_create: mode is required' if mode.length == 0
      opponent = { 'type' => (options[:opponent_type] || 'stored_team').to_s }
      opponent['player_public_uid'] = options[:opponent_uid].to_s if options[:opponent_uid]
      body = { 'mode' => mode, 'opponent' => opponent }
      body['seed'] = options[:seed].to_s if options[:seed]
      api_post '/matches', body
    end

    # Take an open match (M6).
    def match_join(options = {})
      key = options[:match].to_s
      raise 'net_match_join: match is required' if key.length == 0
      api_post "/matches/#{Http.url_encode(key)}/join", {}
    end

    # Submit a move (M4).
    def match_move(options = {})
      key = options[:match].to_s
      raise 'net_match_move: match is required' if key.length == 0
      body = { 'move' => options[:move] || {} }
      unless options[:expected_state_version].nil?
        body['expected_state_version'] = options[:expected_state_version]
      end
      api_post "/matches/#{Http.url_encode(key)}/moves", body
    end

    # Give up a match (M5).
    def match_forfeit(options = {})
      key = options[:match].to_s
      raise 'net_match_forfeit: match is required' if key.length == 0
      body = { 'reason' => options[:reason].to_s }
      api_post "/matches/#{Http.url_encode(key)}/forfeit", body
    end

    # Save the arena team: the three characters the player picked (P12).
    #
    # The grant endpoint (P5) hands out items but cannot name which three
    # characters the player chose, so the roster has its own write.
    def save_team(options = {})
      characters = options[:characters]
      raise 'net_save_team: characters is required' if characters.nil?
      keys = []
      characters.each { |key| keys << key.to_s }
      body = { 'characters' => keys }
      api_post '/players/me/team', body
    end

    # A request the contract does not name, for an endpoint added later.
    def request(options = {})
      ensure_configured!
      method = (options[:method] || 'GET').to_s.upcase
      path = options[:path].to_s
      raise 'net_request: path is required' if path.length == 0
      if method == 'GET'
        api_get path, options[:query] || {}
      else
        api_post path, options[:body], idempotent: options[:idempotent] == true
      end
    end

    # --- polling ---------------------------------------------------------

    # Poll every pending request once.
    def tick
      @http.tick
    end

    # --- internals -------------------------------------------------------

    # A missing configuration is a programmer error: it raises here, from the
    # method the cart called, rather than failing quietly later.
    def ensure_configured!
      unless configured?
        raise 'net_config: base_url and game_key are required before the net client is used'
      end
      load_storage unless @loaded
      true
    end

    def api_get(path, query = {})
      ensure_configured!
      op = @http.get url_for(path, query), headers: request_headers
      log_request op, path
      op
    end

    def api_post(path, body = nil, options = {})
      ensure_configured!
      op = @http.post_json url_for(path),
                           headers: request_headers,
                           body: body.nil? ? nil : Console::JSON.generate(body),
                           idempotent: options[:idempotent] != false
      log_request op, path
      op
    end

    # The URL of an endpoint under this game.
    def url_for(path, query = {})
      base = @config[:base_url].to_s
      base = base[0, base.length - 1] while base.end_with?('/') && base.length > 1
      rest = path.to_s
      rest = "/#{rest}" unless rest.start_with?('/')
      url = "#{base}/api/games/#{@config[:game_key]}#{rest}"
      q = build_query query
      url += "?#{q}" if q.length > 0
      url
    end

    # A query string, skipping the values that were not given.
    def build_query(query)
      parts = []
      return '' if query.nil?
      query.each do |key, value|
        next if value.nil?
        parts << "#{Http.url_encode(key.to_s)}=#{Http.url_encode(value.to_s)}"
      end
      parts.join '&'
    end

    # The cursor and the limit, which most of the lists take.
    def page_query(options)
      query = {}
      query['cursor'] = options[:cursor] if options[:cursor]
      query['limit'] = options[:limit] if options[:limit]
      query
    end

    # The headers every request carries.
    def request_headers
      headers = { 'Accept' => 'application/json' }
      headers['Authorization'] = "Bearer #{@token}" if @token
      version = @config[:game_version]
      headers['X-Game-Version'] = version if version && version.length > 0
      headers
    end

    # Items as the API wants them: a list of { item_key, quantity }.
    #
    # The method list spells them as [[key, quantity], ...], but a hash per
    # item is accepted too.
    def item_pairs(items)
      out = []
      return out if items.nil?
      items.each do |entry|
        if entry.is_a?(Array)
          out << { 'item_key' => entry[0].to_s, 'quantity' => entry[1].to_i }
        elsif entry.is_a?(Hash)
          out << entry
        end
      end
      out
    end

    def quantity_of(options)
      value = options[:quantity]
      return 0 if value.nil?
      value.to_i
    end

    def currency_transaction(options, quantity)
      key = options[:currency].to_s
      if key.length == 0
        raise 'net_spend_currency: currency is required'
      end
      body = { 'quantity' => quantity }
      body['reason'] = options[:reason].to_s if options[:reason]
      api_post "/players/me/currencies/#{Http.url_encode(key)}/transactions", body
    end

    # Take a successful session response and remember it.
    def adopt_session(result)
      data = result.json
      return nil unless data.is_a?(Hash)
      session = data['session'].is_a?(Hash) ? data['session'] : nil
      player = data['player'].is_a?(Hash) ? data['player'] : nil
      @token = session['token'] if session && session['token']
      @token_expires_at = session['expires_at'] if session && session['expires_at']
      @player = player if player
      @player_uid = player['public_uid'] if player && player['public_uid']
      @device_secret = data['device_secret'] if data['device_secret']
      save_storage
      @token
    end

    # Read the stored session.
    #
    # A torn or unparseable file is "no session": the client starts over
    # rather than refusing to run.
    def load_storage
      @loaded = true
      data = @storage.read
      return nil if data.nil?
      return nil unless data['game_key'].to_s == @config[:game_key].to_s
      @device_id = data['device_id'] if data['device_id']
      @device_secret = data['device_secret'] if data['device_secret']
      stored = data['token']
      expires = data['token_expires_at']
      if stored && !token_expired?(expires)
        @token = stored
        @token_expires_at = expires
        @player_uid = data['player_uid']
        @player = { 'public_uid' => data['player_uid'] } if data['player_uid']
      end
      @token
    end

    # Write the session out.
    def save_storage
      data = {
        'version' => 1,
        'game_key' => @config[:game_key].to_s,
        'device_id' => @device_id,
        'device_secret' => @device_secret,
        'token' => @token,
        'token_expires_at' => @token_expires_at,
        'player_uid' => @player_uid
      }
      @storage.write data
    end

    # Remember the device id before the first sign-in, so a sign-in that
    # fails on the way back does not orphan the player the server created.
    def save_device
      return nil if @device_id.nil?
      data = @storage.read || {}
      data['version'] = 1
      data['game_key'] = @config[:game_key].to_s
      data['device_id'] = @device_id
      @storage.write data
    end

    def clear_session
      @token = nil
      @token_expires_at = nil
      @player = nil
      @player_uid = nil
    end

    # True when an ISO8601 timestamp is in the past. An unknown timestamp is
    # treated as "not expired": the server is the one that knows.
    def token_expired?(iso)
      epoch = parse_iso8601 iso
      return false if epoch.nil?
      epoch <= Time.now.to_i
    end

    # Parse "2026-12-09T14:54:00Z" into an epoch second.
    #
    # mruby has no Date and no Regexp, so the parts are split by hand and
    # the day count comes from the civil calendar algorithm.
    def parse_iso8601(text)
      str = text.to_s
      return nil if str.length < 19
      year = str[0, 4].to_i
      month = str[5, 2].to_i
      day = str[8, 2].to_i
      hour = str[11, 2].to_i
      minute = str[14, 2].to_i
      second = str[17, 2].to_i
      return nil if month < 1 || month > 12 || day < 1 || day > 31
      days = days_from_civil year, month, day
      (days * 86400) + (hour * 3600) + (minute * 60) + second
    end

    # Days since 1970-01-01.
    def days_from_civil(y, m, d)
      y -= (m <= 2 ? 1 : 0)
      era = floor_div(y, 400)
      yoe = y - (era * 400)
      mp = (m + 9) % 12
      doy = (((153 * mp) + 2) / 5).to_i + d - 1
      doe = (yoe * 365) + (yoe / 4).to_i - (yoe / 100).to_i + doy
      (era * 146097) + doe - 719468
    end

    # Integer division that rounds down, because mruby's '/' is always a
    # float division and its '/' truncates towards zero.
    def floor_div(a, b)
      q = (a / b).to_i
      r = a % b
      if r != 0 && (a < 0) != (b < 0)
        q - 1
      else
        q
      end
    end

    # A fresh device id.
    #
    # The id is public. The device secret is what proves a later request is
    # the same device.
    def generate_device_id
      out = 'dev_'
      4.times do
        part = (rand(0x10000)).to_s(16)
        part = ('0' * (4 - part.length)) + part if part.length < 4
        out += part
      end
      out
    end

    def web?
      return false unless DR.respond_to?(:platform?)
      DR.platform? :web
    end

    # The host the game was served from, when the platform can tell us.
    def origin_host
      return nil unless DR.respond_to?(:web_url)
      host_of DR.web_url.to_s
    rescue
      nil
    end

    # The host part of a URL.
    def host_of(url)
      text = url.to_s
      at = text.index '://'
      text = Console::Str.after_at(text, at + 3) unless at.nil?
      slash = text.index '/'
      text = text[0, slash] unless slash.nil?
      colon = text.index ':'
      text = text[0, colon] unless colon.nil?
      return nil if text.length == 0
      text
    end

    # A web build cannot make a cross-origin request at all: the engine
    # blocks it. Say so loudly rather than letting it look like a network
    # fault.
    def warn_if_cross_origin
      return nil unless web?
      here = origin_host
      there = host_of @config[:base_url].to_s
      return nil if here.nil? || there.nil?
      return nil if here == there
      Console.warn "net_config: base_url #{@config[:base_url]} is not this page's origin (#{here}); a web build cannot make cross-origin requests"
      nil
    end

    # --- logging ---------------------------------------------------------

    def default_logger
      lambda { |line| Console.debug line }
    end

    # One line per settled request. The token and the device secret never
    # appear in it.
    def log_request(op, path)
      return nil if @logger.nil?
      line = "net #{op.method.to_s.upcase} #{path} -> #{op.status}"
      line += " #{op.error['code']}" if op.failed? && op.error
      @logger.call Http.redact(line, secrets)
      nil
    end

    # The strings that must never reach a log line.
    def secrets
      list = []
      list << @token if @token
      list << @device_secret if @device_secret
      list
    end
  end
end
