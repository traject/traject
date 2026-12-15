require 'test_helper'

require 'stringio'
require 'tempfile'
require 'traject/tee_logger'

describe Traject::TeeLogger do
  def logger_to(io, level)
    Logger.new(io).tap do |l|
      l.level = level
      l.formatter = proc { |severity, _time, _progname, msg| "#{severity}: #{msg}\n" }
    end
  end

  before do
    @all_io    = StringIO.new
    @errors_io = StringIO.new
    @tee = Traject::TeeLogger.new(logger_to(@all_io, Logger::INFO), logger_to(@errors_io, Logger::ERROR))
  end

  it "sends each message to targets whose level allows it" do
    @tee.debug "debug msg"
    @tee.info  "info msg"
    @tee.warn  "warn msg"
    @tee.error "error msg"
    @tee.fatal "fatal msg"

    assert_equal "INFO: info msg\nWARN: warn msg\nERROR: error msg\nFATAL: fatal msg\n", @all_io.string
    assert_equal "ERROR: error msg\nFATAL: fatal msg\n", @errors_io.string
  end

  it "supports add with progname" do
    @tee.add(Logger::ERROR, "message", "prog")
    assert_equal "ERROR: message\n", @errors_io.string
  end

  it "has level of lowest target, for level predicates" do
    assert_equal Logger::INFO, @tee.level
    assert @tee.info?
    refute @tee.debug?
  end

  it "supports <<" do
    @tee << "raw"
    assert_equal "raw", @all_io.string
    assert_equal "raw", @errors_io.string
  end

  it "closes all targets" do
    files = [Tempfile.new("a"), Tempfile.new("b")]
    tee = Traject::TeeLogger.new(*files.map { |f| Logger.new(f) })
    tee.close
    assert files.all?(&:closed?)
  ensure
    files.each(&:unlink)
  end

  it "returns true from logging methods like Logger" do
    assert_equal true, @tee.info("x")
  end

  # Regression: Logger#log is an alias bound to Logger's own `add` method, not ours, so
  # without re-aliasing it in TeeLogger, `tee.log(...)` silently dropped every message.
  describe "#log (alias of add)" do
    it "does not silently drop messages" do
      @tee.log(Logger::ERROR, "via log")

      assert_equal "ERROR: via log\n", @all_io.string
      assert_equal "ERROR: via log\n", @errors_io.string
    end

    it "respects target levels and block messages like add" do
      @tee.log(Logger::INFO) { "info via log block" }

      assert_equal "INFO: info via log block\n", @all_io.string
      assert_equal "", @errors_io.string
    end
  end

  # Regression: Logger#initialize calls our formatter= and progname= with defaults,
  # which must not be forwarded to (and wipe out) the targets' own settings.
  it "does not overwrite targets' formatters or prognames on construction" do
    formatter = proc { |_severity, _time, _progname, msg| "#{msg}\n" }
    target = Logger.new(StringIO.new)
    target.formatter = formatter
    target.progname = "mine"

    Traject::TeeLogger.new(target)

    assert_same formatter, target.formatter
    assert_equal "mine", target.progname
  end

  describe "forwarding" do
    it "formatter= sets formatter on all targets" do
      @tee.formatter = proc { |severity, _time, _progname, msg| "new #{severity} #{msg}\n" }
      @tee.error "msg"

      assert_equal "new ERROR msg\n", @all_io.string
      assert_equal "new ERROR msg\n", @errors_io.string
    end

    it "progname= sets progname on all targets" do
      formatter = proc { |_severity, _time, progname, msg| "#{progname}: #{msg}\n" }
      @tee.formatter = formatter
      @tee.progname = "myprog"
      @tee.error "msg"

      assert_equal "myprog", @tee.progname
      assert_equal "myprog: msg\n", @all_io.string
      assert_equal "myprog: msg\n", @errors_io.string
    end

    it "reopen reopens all targets, as for log rotation" do
      require 'tmpdir'

      Dir.mktmpdir do |dir|
        path = File.join(dir, "test.log")
        tee = Traject::TeeLogger.new(Logger.new(path))

        tee.error "before rotation"
        File.rename(path, path + ".1")
        tee.reopen
        tee.error "after rotation"
        tee.close

        assert_includes File.read(path + ".1"), "before rotation"
        refute_includes File.read(path + ".1"), "after rotation"
        assert_includes File.read(path), "after rotation"
      end
    end
  end

  describe "block messages" do
    it "evaluates block only once for multiple accepting targets" do
      calls = 0
      @tee.error { calls += 1; "from block" }

      assert_equal 1, calls
      assert_equal "ERROR: from block\n", @all_io.string
      assert_equal "ERROR: from block\n", @errors_io.string
    end

    it "does not evaluate block when master level is lowered but no target accepts" do
      @tee.level = Logger::DEBUG
      called = false
      @tee.debug { called = true; "never" }

      refute called
    end

    it "does not evaluate block when master level is raised above message" do
      @tee.level = Logger::ERROR
      called = false
      @tee.info { called = true; "never" }

      refute called
    end

    it "treats a block returning nil like stdlib Logger, not as progname" do
      @tee.error("prog") { nil }
      assert_equal "ERROR: \n", @errors_io.string
    end
  end

  describe "master level" do
    it "when raised, caps all targets" do
      @tee.level = Logger::WARN
      @tee.info  "info msg"
      @tee.warn  "warn msg"
      @tee.error "error msg"

      assert_equal "WARN: warn msg\nERROR: error msg\n", @all_io.string
      assert_equal "ERROR: error msg\n", @errors_io.string
      refute @tee.info?
      assert @tee.warn?
    end

    it "accepts level names like stdlib Logger" do
      @tee.level = :error
      @tee.warn "warn msg"
      @tee.error "error msg"
      assert_equal "ERROR: error msg\n", @all_io.string
    end

    it "when lowered, does not override targets' own levels" do
      @tee.level = Logger::DEBUG
      @tee.debug "debug msg"
      @tee.info  "info msg"

      assert_equal "INFO: info msg\n", @all_io.string
      assert_equal "", @errors_io.string
    end

    it "treats unknown severity as UNKNOWN" do
      @tee.add(nil, "no severity")
      assert_equal "ANY: no severity\n", @all_io.string
    end
  end
end
