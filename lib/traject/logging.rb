require 'logger'
require 'time'

module Traject
  # Small helpers on top of ruby stdlib Logger, used to create the default
  # logger for an Indexer from `log.*` settings.
  module Logging
    # Default log line format: ISO8601 timestamp, right-aligned level, message.
    #
    #     2020-01-02T03:04:05Z  INFO something happened
    #
    # An ordinary stdlib Logger formatter, the same kind of callable that can be given
    # as the `log.formatter` setting.
    DEFAULT_FORMATTER = proc do |severity, time, _progname, msg|
      msg = "#{msg.message} (#{msg.class})" if msg.is_a?(Exception)
      msg = msg.inspect unless msg.is_a?(String)

      "#{time.iso8601} #{severity.rjust(5)} #{msg}\n"
    end

    LEVEL_NAMES = %w{debug info warn error fatal unknown}.freeze

    # Deprecated: convert old yell-style levels "gte.error" => "error", and "gt.error" => "fatal"
    # (the next level up), with a deprecation warning. Other values are returned unchanged.
    # (Yell's "lt." and "lte." can't be converted, and will raise from `Logger#level=`.)
    def self.convert_yell_level(level)
      return level unless (match = /\A(gt|gte)\.(#{LEVEL_NAMES.join('|')})\z/i.match(level.to_s))

      index = LEVEL_NAMES.index(match[2].downcase) + (match[1].downcase == "gt" ? 1 : 0)
      converted = LEVEL_NAMES[index] || index # "gt.unknown" is past the last name, so integer: logs nothing

      warn "DEPRECATION WARNING: traject log level `#{level.inspect}` is deprecated yell-style which will be removed in future traject 5.0, use instead `#{converted.inspect}`"
      converted
    end

    # Build a Logger.
    #
    # @param destination [String, IO] "STDERR", "STDOUT", an IO, or a file path (appended to)
    # @param level [String, Symbol, Integer] anything stdlib `Logger#level=` takes, eg "debug", :warn.
    #   Deprecated yell-style "gt.fatal" and "gte.error" are converted, with a warning.
    # @param formatter [#call] anything stdlib `Logger#formatter=` takes
    #
    # @return [::Logger]
    #
    # @raise [ArgumentError] if level is not recognized
    def self.build_logger(destination, level: "info", formatter: DEFAULT_FORMATTER)
      io = case destination
           when "STDERR" then $stderr
           when "STDOUT" then $stdout
           when String   then File.open(destination, "a").tap { |f| f.sync = true } # not Logger.new(path), to avoid its header line
           else               destination
           end

      ::Logger.new(io, formatter: formatter).tap do |logger|
        begin
          logger.level = convert_yell_level(level)
        rescue ArgumentError
          raise ArgumentError, "Unrecognized log level #{level.inspect}. Use one of: debug, info, warn, error, fatal, unknown"
        end
      end
    end

    # A logger that discards everything. Used as fallback when no logger is configured.
    def self.null_logger
      ::Logger.new(nil)
    end
  end
end
