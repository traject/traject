require 'test_helper'

describe "Traject::Indexer#settings" do
  before do
    @indexer = Traject::Indexer.new
  end

  it "starts out a Hash, that uses it's defaults" do
    assert_kind_of Hash, @indexer.settings

    Traject::Indexer.default_settings.each_pair do |key, value|
      assert_equal value, @indexer.settings[key]
    end
  end

  it "can fill_in_defaults!" do
    @indexer.settings.fill_in_defaults!

    assert_equal Traject::Indexer.default_settings, @indexer.settings
  end

  it "can instantiate default writer" do
    @indexer.settings["solr.url"] = "http://example.com/solr"
    @indexer.writer!
  end

  it "doesn't overwrite with fill_in_defaults!" do
    key = Traject::Indexer.default_settings.keys.first
    @indexer.settings[ key  ] = "MINE KEEP IT"

    assert_equal "MINE KEEP IT", @indexer.settings[key]

    @indexer.settings.fill_in_defaults!

    assert_equal "MINE KEEP IT", @indexer.settings[key]
  end

  it "can take argument to set" do
    @indexer.settings("foo" => "foo", "bar" => "bar")

    assert_equal "foo", @indexer.settings["foo"]
    assert_equal "bar", @indexer.settings["bar"]
  end

  it "has settings DSL to set" do
    @indexer.configure do
      settings do
        store "foo", "foo"
      end
    end

    assert_equal "foo", @indexer.settings["foo"]
  end

  it "merges new values, not completely replaces" do
    @indexer.settings("one" => "original", "two" => "original", "three" => "original", "four" => "original")

    @indexer.settings do
      store "two", "second"
      store "three", "second"
    end

    @indexer.settings do
      store "three", "third"
    end

    @indexer.settings("four" => "fourth")

    {"one" => "original", "two" => "second", "three" => "third", "four" => "fourth"}.each_pair do |key, value|
      assert_equal value, @indexer.settings[key]
    end
  end

  it "is indifferent between string and symbol" do
    @indexer.settings[:foo] = "foo 1"
    @indexer.settings["foo"] = "foo 2"

    assert_equal "foo 2", @indexer.settings[:foo]

    @indexer.settings do
      store "foo", "foo 3"
      store :foo, "foo 4"
    end

    assert_equal "foo 4", @indexer.settings["foo"]
  end

  it "implements #provide as cautious setter" do
    @indexer.settings[:a] = "original"

    @indexer.settings do
      provide :a, "new"
      provide :b, "new"
    end

    assert_equal "original", @indexer.settings[:a]
    assert_equal "new", @indexer.settings[:b]
  end

  it "has reverse_merge" do
    settings = Traject::Indexer::Settings.new("a" => "original", "b" => "original")

    new_settings = settings.reverse_merge(:a => "new",  :c => "new")

    assert_kind_of Traject::Indexer::Settings, new_settings

    assert_equal "original", new_settings["a"]
    assert_equal "original", new_settings["b"]
    assert_equal "new", new_settings["c"]
  end

  it "has reverse_merge!" do
    settings = Traject::Indexer::Settings.new("a" => "original", "b" => "original")

    settings.reverse_merge!(:a => "new",  :c => "new")

    assert_kind_of Traject::Indexer::Settings, settings

    assert_equal "original", settings["a"]
    assert_equal "original", settings["b"]
    assert_equal "new", settings["c"]
  end

  describe "defaults" do
    let(:settings) do
      Traject::Indexer::Settings.new(:a => "a").with_defaults(:dflt => "default value", "other" => "other default")
    end

    it "reads defaults with string or symbol, whichever they were defined with" do
      assert_equal ["default value", "default value"], [settings[:dflt], settings["dflt"]]
      assert_equal ["other default", "other default"], [settings[:other], settings["other"]]
    end

    it "includes defaults in keys" do
      assert_equal ["a", "dflt", "other"], settings.keys.sort
    end

    it "merge returns a Settings that still has defaults, without changing the receiver" do
      merged = settings.merge(:a => "merged", :b => "new")

      assert_kind_of Traject::Indexer::Settings, merged
      assert_equal ["merged", "new", "default value"], [merged[:a], merged[:b], merged[:dflt]]
      assert_equal "a", settings[:a]
      refute settings.key?(:b)
    end

    it "replace keeps its own defaults, and doesn't take on the other hash's" do
      other = Traject::Indexer::Settings.new(:b => "b").with_defaults(:other_default => "from other")
      settings.replace(other)

      assert_equal "b", settings[:b]
      assert_nil settings[:a]
      assert_equal "default value", settings[:dflt]
      assert_nil settings[:other_default]
    end
  end

  it "can be initialized from an empty array, for backwards compat" do
    assert_kind_of Traject::Indexer::Settings, Traject::Indexer::Settings.new([])
  end

  describe "nested hash values" do
    # as nokogiri.namespaces is used
    let(:settings) do
      Traject::Indexer::Settings.new("nokogiri.namespaces" => { :oai => "http://example.org/oai" })
    end

    it "can be read with string or symbol keys" do
      assert_equal "http://example.org/oai", settings["nokogiri.namespaces"]["oai"]
      assert_equal "http://example.org/oai", settings[:"nokogiri.namespaces"][:oai]
    end

    it "are plain Hash class, which nokogiri requires of its namespaces argument" do
      assert_equal Hash, settings["nokogiri.namespaces"].class
    end

    it "are still indifferent when merged" do
      merged = settings["nokogiri.namespaces"].merge("xsi" => "http://example.org/xsi", :other => "http://example.org/other")

      assert_equal "http://example.org/other", merged["other"]
      assert_equal "http://example.org/xsi", merged[:xsi]
    end
  end

  describe "inspect" do
    it "keeps keys ending in 'password' out of inspect" do
      settings = Traject::Indexer::Settings.new("a" => "a",
        "password" => "password", "some_password" => "password",
        "some.password" => "password")

      parsed = eval( settings.inspect )
      assert_equal( {"a" => "a", "password" => "[hidden]", "some_password" => "[hidden]", "some.password" => "[hidden]"}, parsed)
    end
  end

  describe "order of precedence" do
    it "args beat 'provides'" do
      # args come from command-line in typical use

      @indexer = Traject::Indexer.new(sample: "from args")
      @indexer.settings do
        provide :sample, "from config"
      end
      @indexer.settings.fill_in_defaults!

      assert_equal "from args", @indexer.settings["sample"]
    end

    it "args beat defaults" do
      key = Traject::Indexer.default_settings.keys.first
      @indexer = Traject::Indexer.new(key.to_sym => "from args")
      @indexer.settings.fill_in_defaults!

      assert_equal "from args", @indexer.settings[key]
    end

    it "provide beats defaults" do
      key = Traject::Indexer.default_settings.keys.first
      @indexer.settings do
        provide key, "from config"
      end
      @indexer.settings.fill_in_defaults!

      assert_equal "from config", @indexer.settings[key]
    end
  end

end
