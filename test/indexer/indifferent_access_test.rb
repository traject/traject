require 'test_helper'

describe "Traject::Indexer::IndifferentAccess" do
  # Test the module on its own, on a bare Hash subclass, so failures can't be from Settings.
  let(:hash_class) { Class.new(Hash) { include Traject::Indexer::IndifferentAccess } }

  let(:indifferent) do
    hash_class.new(
      :a => 1, "b" => 2, :nested => { :x => { :y => 1 } }, :list => [{ :z => 1 }, [{ :deep => 1 }], 5]
    )
  end

  describe "initialize" do
    it "can be created with no args" do
      assert_equal({}, hash_class.new)
    end

    it "converts keys of initial hash" do
      assert_equal ["a", "b", "nested", "list"], indifferent.keys
    end

    it "tolerates an empty array, for backwards compat" do
      assert_equal({}, hash_class.new([]))
    end
  end

  describe "reading" do
    it "reads with string or symbol" do
      assert_equal [1, 1, 2, 2], [indifferent[:a], indifferent["a"], indifferent[:b], indifferent["b"]]
    end

    it "returns nil for missing" do
      assert_nil indifferent[:missing]
      assert_nil indifferent["missing"]
    end

    it "converts other key types to strings" do
      indifferent[1] = "one"
      assert_equal ["one", "one"], [indifferent[1], indifferent["1"]]
    end

    it "honors a default_proc, which is passed the string key" do
      indifferent.default_proc = ->(_hash, key) { "proc #{key.class} #{key}" }
      assert_equal "proc String zzz", indifferent[:zzz]
    end
  end

  describe "writing" do
    it "[]= stores keys as strings" do
      indifferent[:c] = 3
      assert_includes indifferent.keys, "c"
      refute_includes indifferent.keys, :c
    end

    it "store stores keys as strings" do
      indifferent.store(:d, 4)
      assert_includes indifferent.keys, "d"
      refute_includes indifferent.keys, :d
    end

    it "overwrites the same entry whichever type of key" do
      indifferent[:a] = "new"
      assert_equal "new", indifferent["a"]
      assert_equal indifferent.keys.uniq, indifferent.keys
    end
  end

  describe "key?, has_key?, include?, member?" do
    %i[key? has_key? include? member?].each do |method|
      it "#{method} works with string or symbol" do
        assert indifferent.public_send(method, :a)
        assert indifferent.public_send(method, "a")
        assert indifferent.public_send(method, :b)
        refute indifferent.public_send(method, :missing)
      end
    end
  end

  describe "fetch" do
    it "fetches with string or symbol" do
      assert_equal [1, 2], [indifferent.fetch(:a), indifferent.fetch("b")]
    end

    it "takes a default" do
      assert_equal 9, indifferent.fetch(:nope, 9)
    end

    it "takes a block" do
      assert_equal "blk", indifferent.fetch(:nope) { "blk" }
    end

    it "raises KeyError for missing" do
      assert_raises(KeyError) { indifferent.fetch(:nope) }
    end
  end

  describe "dig" do
    it "digs with string or symbol at any level" do
      assert_equal 1, indifferent.dig(:nested, :x, :y)
      assert_equal 1, indifferent.dig("nested", "x", "y")
      assert_equal 1, indifferent.dig(:list, 0, "z")
    end

    it "returns nil for missing" do
      assert_nil indifferent.dig(:nope, :x)
    end
  end

  describe "values_at" do
    it "takes string or symbol, nil for missing" do
      assert_equal [1, 2, nil], indifferent.values_at(:a, "b", :nope)
    end
  end

  describe "slice" do
    it "takes string or symbol" do
      assert_equal({ "a" => 1, "b" => 2 }, indifferent.slice(:a, "b", :nope))
    end
  end

  describe "except" do
    it "takes string or symbol" do
      assert_equal ["a"], indifferent.except(:b, :nested, "list").keys
    end
  end

  describe "delete" do
    it "deletes with string or symbol, returning value" do
      assert_equal 1, indifferent.delete(:a)
      assert_equal 2, indifferent.delete("b")
      refute indifferent.key?("a")
      refute indifferent.key?("b")
    end

    it "returns nil for missing" do
      assert_nil indifferent.delete(:nope)
    end

    it "takes a block, passed the converted key" do
      assert_equal "no nope", indifferent.delete(:nope) { |key| "no #{key}" }
    end
  end

  describe "default" do
    it "returns value of existing key given as symbol" do
      assert_equal 1, indifferent.default(:a)
    end

    it "is the Hash default for a missing key, or no key" do
      assert_nil indifferent.default(:nope)
      assert_nil indifferent.default
    end

    it "raises on wrong number of arguments, like Hash" do
      assert_raises(ArgumentError) { indifferent.default(:a, "b") }
    end

    it "supports lookups implemented in C that bypass [], like to_proc" do
      assert_equal [1, 2, nil], [:a, "b", :nope].map(&indifferent)
    end
  end

  describe "nested values" do
    it "makes nested hashes indifferent" do
      assert_equal 1, indifferent["nested"]["x"]["y"]
      assert_equal 1, indifferent[:nested][:x][:y]
      assert_equal 1, indifferent[:nested]["x"][:y]
    end

    it "makes hashes nested in arrays indifferent, at any depth" do
      assert_equal 1, indifferent[:list][0]["z"]
      assert_equal 1, indifferent[:list][1][0]["deep"]
      assert_equal 5, indifferent[:list][2]
    end

    it "makes nested hashes indifferent when set later" do
      indifferent[:later] = { :a => { :b => 1 } }
      assert_equal 1, indifferent["later"][:a]["b"]
      assert_equal 1, indifferent[:later]["a"][:b]
    end

    it "keeps nested hashes indifferent for writing" do
      indifferent[:nested][:k] = 1
      assert_equal 1, indifferent["nested"]["k"]
      assert_equal ["x", "k"], indifferent[:nested].keys
    end

    it "nested hashes are plain Hash class, since nokogiri checks exact class of its namespaces arg" do
      assert_equal Hash, indifferent[:nested].class
      assert_equal Hash, indifferent[:nested][:x].class
    end

    it "doesn't modify the indifferent passed in" do
      original = { :x => { :y => 1 } }
      indifferent[:orig] = original

      assert_equal({ :x => { :y => 1 } }, original)
      assert_nil original["x"]
      assert_equal 1, indifferent[:orig]["x"]["y"]
    end

    it "keeps an already indifferent value as it is" do
      inner = hash_class.new(:a => 1)
      indifferent[:inner] = inner
      assert_same inner, indifferent[:inner]
    end
  end

  describe "merge" do
    it "converts keys, and nested values" do
      merged = indifferent.merge(:a => 9, "new" => { :q => 1 })

      assert_equal 9, merged["a"]
      assert_equal 1, merged[:new][:q]
      assert_equal ["a", "b", "nested", "list", "new"], merged.keys
    end

    it "returns the same class" do
      assert_instance_of hash_class, indifferent.merge(:a => 9)
    end

    it "doesn't modify the receiver" do
      indifferent.merge(:a => 9, :c => 1)

      assert_equal 1, indifferent[:a]
      refute indifferent.key?(:c)
    end

    it "takes multiple hashes" do
      merged = indifferent.merge({ :c => 1 }, { "d" => 2 })
      assert_equal [1, 2], [merged["c"], merged[:d]]
    end

    it "takes a block for conflicts, whichever type of key" do
      merged = indifferent.merge({ :a => 5 }, { "a" => 6 }) { |_key, old, new| old + new }
      assert_equal 12, merged[:a]
    end

    it "works on a frozen indifferent, with an unfrozen result" do
      merged = indifferent.freeze.merge(:a => 9)

      assert_equal 9, merged[:a]
      refute merged.frozen?
    end

    it "is still indifferent when called on a nested hash" do
      merged = indifferent[:nested].merge(:b => 2, "c" => 3)

      assert_equal Hash, merged.class
      assert_equal ["x", "b", "c"], merged.keys
      assert_equal [2, 3, 2, 3], [merged[:b], merged["c"], merged["b"], merged[:c]]
      refute indifferent[:nested].key?("b")
    end
  end

  describe "merge! and update" do
    %i[merge! update].each do |method|
      it "#{method} converts keys and nested values, and returns self" do
        result = indifferent.public_send(method, :a => 7, "new" => { :q => 1 })

        assert_same indifferent, result
        assert_equal 7, indifferent["a"]
        assert_equal 1, indifferent[:new][:q]
        assert_equal ["a", "b", "nested", "list", "new"], indifferent.keys
      end

      it "#{method} takes multiple hashes and a conflict block" do
        indifferent.public_send(method, { :a => 5 }, { "a" => 6 }) { |_key, old, new| old + new }
        assert_equal 12, indifferent[:a]
      end
    end
  end

  describe "replace" do
    it "replaces contents, converting keys, and returns self" do
      assert_same indifferent, indifferent.replace(:only => { :nested => 1 })

      assert_equal ["only"], indifferent.keys
      assert_equal 1, indifferent[:only]["nested"]
    end

    it "can replace with itself" do
      expected = indifferent.to_h
      indifferent.replace(indifferent)

      assert_equal expected, indifferent.to_h
    end

    it "does not take on the default of the other hash" do
      other = Hash.new("other default")
      other[:k] = 1
      indifferent.replace(other)

      assert_equal 1, indifferent["k"]
      assert_nil indifferent[:missing]
    end
  end

  describe "to_h" do
    it "returns a plain Hash copy with string keys" do
      copy = indifferent.to_h

      assert_equal Hash, copy.class
      refute_same indifferent, copy
      assert_equal ["a", "b", "nested", "list"], copy.keys
    end

    it "is not changed by changes to the copy" do
      indifferent.to_h["added"] = true
      refute indifferent.key?("added")
    end
  end

  # Settings is where this is used, make sure it works with Settings' own
  # default handling.
  describe "in Traject::Indexer::Settings" do
    let(:settings) do
      Traject::Indexer::Settings.new(:a => 1, "b" => 2, "nokogiri.namespaces" => { :oai => "http://example.org/oai" })
        .with_defaults(:dflt => "default value")
    end

    it "reads with string or symbol, including defaults" do
      assert_equal [1, 2, "default value", "default value"], [settings[:a], settings["b"], settings[:dflt], settings["dflt"]]
    end

    it "has nested indifferent values readable as eg nokogiri namespaces are" do
      assert_equal "http://example.org/oai", settings["nokogiri.namespaces"]["oai"]
      assert_equal Hash, settings["nokogiri.namespaces"].class
    end

    it "merge returns a Settings that still has defaults" do
      merged = settings.merge(:a => 9)

      assert_kind_of Traject::Indexer::Settings, merged
      assert_equal [9, 1], [merged[:a], settings[:a]]
      assert_equal "default value", merged[:dflt]
    end

    it "replace does not take over defaults from the other hash" do
      settings.replace(:only => 1)

      assert_equal 1, settings[:only]
      assert_nil settings[:a]
      assert_equal "default value", settings[:dflt]
    end

    it "can be initialized from an empty array, for backwards compat" do
      assert_kind_of Traject::Indexer::Settings, Traject::Indexer::Settings.new([])
    end
  end
end
