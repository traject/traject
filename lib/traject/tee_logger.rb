require 'logger'

module Traject
  # A logger that writes every message to several other loggers, each of
  # which may have its own destination, level, and formatter. Used for
  # `log.error_file`: log everything to one place, and ALSO errors and above to
  # another.
  #
  #     tee = Traject::TeeLogger.new(
  #       Logger.new($stderr),
  #       Logger.new("errors.log").tap { |l| l.level = Logger::ERROR }
  #     )
  #
  # Developed with reference to ActiveSupport::BroadcastLogger from Rails.
  #
  # Levels: each target applies its own level. The tee also has a "master" level,
  # settable with `level=` like any Logger, which is a cap in front of
  # the targets -- targets can still have more restrictive levels themselves,
  # which supports sending eg error and above to one destination but all logs
  # to another -- our main use case. (This func differs from ActiveSupport::BroadcastLogger)
  #
  # `formatter=`, `progname=`, `reopen` and `close` are forwarded to all targets.
  #
  class TeeLogger < ::Logger
    attr_reader :targets

    def initialize(*targets)
      # Logger#initialize calls our formatter= and progname=, which must not
      # forward its defaults to the targets, so they start with no targets.
      @targets = []
      super(nil)
      @targets = targets
      self.level = targets.map(&:level).min
    end

    def add(severity, message = nil, progname = nil, &block)
      severity ||= UNKNOWN
      return true if severity < level

      # Wrap a block message so it's evaluated lazily, at most once: by the first target
      # that will actually log the message, and never if none will.
      if message.nil? && block
        original_block = block
        called, value = false, nil
        block = proc { called ? value : (value = original_block.call; called = true; value) }
      end

      @targets.each { |target| target.add(severity, message, progname, &block) }
      true
    end

    # Logger#log is an alias bound to Logger's own `add`, so must be re-aliased
    # to ours, or it would silently drop messages.
    alias_method :log, :add

    # Like stdlib logger #<<, this skips level filtering
    def <<(msg)
      @targets.each { |target| target << msg }
      self
    end

    def close
      @targets.each(&:close)
    end

    # Reopen log files, eg after log rotation. Forwarded to all targets.
    def reopen(*args)
      @targets.each { |target| target.reopen(*args) }
      self
    end

    # Set formatter on all targets, replacing any individual formatters.
    def formatter=(formatter)
      @formatter = formatter
      @targets.each { |target| target.formatter = formatter }
    end

    # Set progname on all targets.
    def progname=(progname)
      @progname = progname
      @targets.each { |target| target.progname = progname }
    end
  end
end
