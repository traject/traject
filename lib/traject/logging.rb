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

    # Build a Logger.
    #
    # @param destination [String, IO] "STDERR", "STDOUT", an IO, or a file path (appended to)
    # @param level [String, Symbol, Integer] anything stdlib `Logger#level=` takes, eg "debug", :warn
    # @param formatter [#call] anything stdlib `Logger#formatter=` takes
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
          logger.level = level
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
