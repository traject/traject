require 'test_helper'

require 'stringio'
require 'tempfile'

describe "Traject logging" do
  describe Traject::Logging do
    describe "Traject::Logging::DEFAULT_FORMATTER" do
      let(:log_time) { Time.utc(2020, 1, 2, 3, 4, 5) }

      def format(severity: "INFO", msg: "hello", progname: nil)
        Traject::Logging::DEFAULT_FORMATTER.call(severity, log_time, progname, msg)
      end

      it "formats timestamp, right-aligned level, and message" do
        assert_equal "2020-01-02T03:04:05Z  INFO hello\n", format
        assert_equal "2020-01-02T03:04:05Z ERROR hello\n", format(severity: "ERROR")
      end

      it "formats exceptions and non-strings" do
        assert_match(/\A2020-01-02T03:04:05Z ERROR boom \(RuntimeError\)\n\z/, format(severity: "ERROR", msg: RuntimeError.new("boom")))
        assert_equal "2020-01-02T03:04:05Z  INFO [1, 2]\n", format(msg: [1, 2])
      end
    end

    describe ".build_logger" do
      it "appends to a file without a logfile header" do
        file = Tempfile.new("log")
        file.close
        File.write(file.path, "existing\n")

        logger = Traject::Logging.build_logger(file.path, level: "info", formatter: proc { |sev, _t, _p, msg| "#{sev} #{msg}\n" })
        logger.info "one"
        logger.debug "ignored"
        logger.close

        assert_equal "existing\nINFO one\n", File.read(file.path)
      ensure
        file.unlink
      end

      it "writes to named standard streams" do
        formatter = proc { |_sev, _t, _p, msg| "#{msg}\n" }
        out, err = capture_io do
          Traject::Logging.build_logger("STDOUT", formatter: formatter).info("to out")
          Traject::Logging.build_logger("STDERR", formatter: formatter).info("to err")
        end
        assert_equal "to out\n", out
        assert_equal "to err\n", err
      end

      it "accepts level names, symbols, and integers" do
        assert_equal Logger::DEBUG, Traject::Logging.build_logger(StringIO.new, level: "debug").level
        assert_equal Logger::WARN,  Traject::Logging.build_logger(StringIO.new, level: :warn).level
        assert_equal Logger::ERROR, Traject::Logging.build_logger(StringIO.new, level: Logger::ERROR).level
      end

      it "raises on unrecognized level, including yell-style lt. and lte." do
        ["chatty", "lt.error", "lte.warn", "gt.chatty"].each do |bad_level|
          error = assert_raises(ArgumentError) { Traject::Logging.build_logger(StringIO.new, level: bad_level) }
          assert_includes error.message, bad_level.inspect
        end
      end

      it "converts deprecated yell-style gt. and gte. levels, with warning" do
        {
          "gte.error"   => Logger::ERROR,
          "gte.DEBUG"   => Logger::DEBUG,
          "gt.error"    => Logger::FATAL,
          "gt.fatal"    => Logger::UNKNOWN,
          "gt.unknown"  => Logger::UNKNOWN + 1, # nothing logs
        }.each do |old_level, expected|
          logger = nil
          _out, err = capture_io { logger = Traject::Logging.build_logger(StringIO.new, level: old_level) }

          assert_equal expected, logger.level, "#{old_level} should convert to #{expected}"
          assert_includes err, "DEPRECATION"
          assert_includes err, old_level.inspect
        end
      end

      it "does not warn for plain levels" do
        _out, err = capture_io { Traject::Logging.build_logger(StringIO.new, level: "warn") }
        assert_equal "", err
      end
    end

    it "null_logger logs nothing and does not raise" do
      logger = Traject::Logging.null_logger
      logger.fatal("nothing")
      assert_kind_of Logger, logger
    end
  end

  describe "Indexer#create_logger" do
    before do
      @logfile   = Tempfile.new("traject_log")
      @errorfile = Tempfile.new("traject_error_log")
    end

    after do
      [@logfile, @errorfile].each { |f| f.close; f.unlink }
    end

    def indexer_with(settings)
      Traject::Indexer.new({ "log.formatter" => proc { |sev, _t, _p, msg| "#{sev} #{msg}\n" } }.merge(settings))
    end

    it "uses a provided logger as is" do
      logger = Logger.new(nil)
      assert_same logger, Traject::Indexer.new("logger" => logger).logger
    end

    it "logs to log.file at log.level" do
      indexer = indexer_with("log.file" => @logfile.path, "log.level" => "warn")
      indexer.logger.info "nope"
      indexer.logger.warn "yes"

      assert_equal "WARN yes\n", File.read(@logfile.path)
      assert_kind_of Logger, indexer.logger
      refute_kind_of Traject::TeeLogger, indexer.logger
    end

    it "additionally logs errors to log.error_file" do
      indexer = indexer_with("log.file" => @logfile.path, "log.level" => "info", "log.error_file" => @errorfile.path)
      indexer.logger.info "info msg"
      indexer.logger.error "error msg"

      assert_kind_of Traject::TeeLogger, indexer.logger
      assert_equal "INFO info msg\nERROR error msg\n", File.read(@logfile.path)
      assert_equal "ERROR error msg\n", File.read(@errorfile.path)
    end

    it "converts deprecated yell-style log.level, with warning" do
      indexer = indexer_with("log.file" => @logfile.path, "log.level" => "gt.fatal")

      # logger is created lazily on first use, which is when the warning happens
      _out, err = capture_io { indexer.logger.fatal "not logged, gt.fatal is above fatal" }

      assert_includes err, "DEPRECATION"
      assert_includes err, '"gt.fatal"'
      assert_equal "", File.read(@logfile.path)
    end

    it "raises helpful error rather than ignoring old log.format setting" do
      ["%d %5L %m", "false"].each do |old_format|
        indexer = indexer_with("log.file" => @logfile.path, "log.format" => old_format)
        error = assert_raises(ArgumentError) { indexer.logger }
        assert_includes error.message, "log.format"
        assert_includes error.message, "log.formatter"
      end
    end

    it "uses default formatter without log.formatter" do
      indexer = Traject::Indexer.new("log.file" => @logfile.path, "log.level" => "info")
      indexer.logger.info "hello"
      assert_match(/\A\d{4}-\d\d-\d\dT\S+  INFO hello\n\z/, File.read(@logfile.path))
    end

    it "does not complain about log.format if given own logger" do
      logger = Logger.new(nil)
      assert_same logger, Traject::Indexer.new("logger" => logger, "log.format" => "%m").logger
    end
  end
end
