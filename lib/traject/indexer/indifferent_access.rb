class Traject::Indexer
  # Mixed in to a Hash subclass to make it string/symbol indifferent: keys are
  # converted to Strings on the way in, and lookups convert the key you ask with,
  # so `h[:foo]` and `h["foo"]` are the same entry.
  #
  # This replaces the subset of Hashie::Extensions::IndifferentAccess and
  # Hashie::Extensions::MergeInitializer that Traject::Indexer::Settings relied on.
  #
  # Hash values nested inside values (including in Arrays) are made indifferent
  # too, so eg `settings["nokogiri.namespaces"]` can be given with symbol keys.
  module IndifferentAccess
    # Like Hashie::Extensions::MergeInitializer, can take an initial hash of
    # values.
    def initialize(initial = nil)
      super()

      initial.each { |key, value| self[key] = value } if initial # tolerates any enumerable of pairs
    end

    def [](key)
      super(convert_key(key))
    end

    def []=(key, value)
      super(convert_key(key), convert_value(value))
    end

    alias_method :store, :[]=

    # Hash methods implemented in C that look up keys without going through our
    # `[]` (like Hash#to_proc) fall back to calling `default(key)` on a miss, so
    # we catch the key there too, as Hashie did.
    def default(*args)
      return self[args.first] if args.size == 1 && key?(args.first)

      super
    end

    def key?(key)
      super(convert_key(key))
    end
    alias_method :has_key?, :key?
    alias_method :include?, :key?
    alias_method :member?, :key?

    def fetch(key, ...)
      super(convert_key(key), ...)
    end

    def dig(key, *rest)
      super(convert_key(key), *rest)
    end

    def delete(key, &block)
      super(convert_key(key), &block)
    end

    def values_at(*keys)
      super(*keys.map { |key| convert_key(key) })
    end

    def slice(*keys)
      super(*keys.map { |key| convert_key(key) })
    end

    def except(*keys)
      super(*keys.map { |key| convert_key(key) })
    end

    def merge!(*others, &block)
      super(*others.map { |other| convert_hash(other) }, &block)
    end
    alias_method :update, :merge!

    # Hash#merge copies the receiver (a Settings keeps its class, defaults, etc),
    # so we just merge! into a copy. Uses clone not dup, so a copy keeps being
    # indifferent when this module was added to just the instance (nested hashes).
    def merge(*others, &block)
      clone(freeze: false).merge!(*others, &block)
    end

    # Does NOT take on the default/default_proc of `other`, like Hash#replace
    # would. Replaces contents only.
    def replace(other)
      converted = convert_hash(other) # a copy, so ok if other is self
      clear
      converted.each { |key, value| self[key] = value }
      self
    end

    private

    def convert_key(key)
      key.is_a?(Symbol) ? key.name : key.to_s
    end

    def convert_hash(hash)
      hash.to_hash.to_h { |key, value| [convert_key(key), convert_value(value)] }
    end

    # Nested hashes (also in arrays) get an indifferent copy.
    def convert_value(value)
      case value
      when IndifferentAccess
        value
      when Hash
        indifferent_copy(value)
      when Array
        value.map { |v| convert_value(v) }
      else
        value
      end
    end

    # A copy that is still class Hash (important, nokogiri checks `param.class` for
    # its namespace arg), made indifferent by extending the instance.
    def indifferent_copy(hash)
      convert_hash(hash).extend(IndifferentAccess)
    end
  end
end
