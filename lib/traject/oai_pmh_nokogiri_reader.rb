require 'uri'
require 'httpx'

module Traject
  # Reads an OAI feed via HTTP and feeds it directly to a traject pipeline. You don't HAVE to use
  # this to read oai-pmh, you might choose to fetch and store OAI-PMH responses to disk yourself,
  # and then process as ordinary XML.
  #
  # Example command line:
  #
  #         traject -i xml -r Traject::OaiPmhNokogiriReader -s oai_pmh.start_url="http://example.com/oai?verb=ListRecords&metadataPrefix=oai_dc" -c your_config.rb
  #
  # ## Settings
  #
  # * oai_pmh.start_url: Required, eg "http://example.com/oai?verb=ListRecords&metadataPrefix=oai_dc"
  # * oai_pmh.timeout: (default 10) timeout in seconds, used for both httpx connect_timeout
  #   and request_timeout. https://honeyryderchuck.gitlab.io/httpx/wiki/Timeouts
  # * oai_pmh.try_gzip: (default true). Ask server for gzip (or deflate) response if available
  # * oai_pmh.http_persistent: (default true). Use persistent HTTP connections.
  #
  # Each OAI-PMH response page is read entirely into memory before being parsed.
  #
  # ## TO DO
  #
  # This would be a lot more useful with some sort of built-in HTTP caching.
  class OaiPmhNokogiriReader
    include Enumerable

    attr_reader :settings, :input_stream

    def initialize(input_stream, settings)
      namespaces = (settings["nokogiri.namespaces"] || {}).merge(
        "oai" => "http://www.openarchives.org/OAI/2.0/"
      )


      @settings = Traject::Indexer::Settings.new(
          "nokogiri_reader.extra_xpath_hooks" => extra_xpath_hooks,
          "nokogiri.each_record_xpath" => "/oai:OAI-PMH/oai:ListRecords/oai:record",
          "nokogiri.namespaces" => namespaces
        ).with_defaults(
          "oai_pmh.timeout" => 10,
          "oai_pmh.try_gzip" => true,
          "oai_pmh.http_persistent" => true
        ).fill_in_defaults!.merge(settings)

      @input_stream = input_stream
    end

    def start_url
      settings["oai_pmh.start_url"] or raise ArgumentError.new("#{self.class.name} needs a setting 'oai_pmh.start_url'")
    end

    def start_url_verb
      @start_url_verb ||= URI.decode_www_form(URI.parse(start_url).query).to_h["verb"]
    end

    def extra_xpath_hooks
      @extra_xpath_hooks ||= {
        "//oai:resumptionToken" =>
          lambda do |doc, clipboard|
            token = doc.text
            if token && token != ""
              clipboard[:resumption_token] = token
            end
          end
      }
    end

    def each
      url = start_url

      resumption_token = nil
      last_resumption_token = nil
      pages_fetched = 0

      until url == nil
        resumption_token = read_and_parse_response(url) do |record|
          yield record
        end
        url = resumption_url(resumption_token)
        (last_resumption_token = resumption_token) if resumption_token
        pages_fetched += 1
      end

      logger.info("#{self.class.name}: fetched #{pages_fetched} pages; last resumptionToken found: #{last_resumption_token.inspect}")
    ensure
      # httpx persistent sessions are never GC'd, and leak open sockets, unless closed
      @http_client.close if @http_client
    end

    def resumption_url(resumption_token)
      return nil if resumption_token.nil? || resumption_token == ""

      # resumption URL is just original verb with resumption token, that seems to be
      # the oai-pmh spec.
      parsed_uri = URI.parse(start_url)
      parsed_uri.query = "verb=#{URI.encode_www_form_component start_url_verb}&resumptionToken=#{URI.encode_www_form_component resumption_token}"
      parsed_uri.to_s
    end

    def timeout
      settings["oai_pmh.timeout"]
    end

    def logger
      @logger ||= (@settings[:logger] || Traject::Logging.null_logger)
    end

    private

    # re-use an httpx session for subsequent requests, to get persistent connection re-use.
    #
    # @returns [HTTPX::Session]
    def http_client
      @http_client ||= begin
        client = HTTPX.with(timeout: { connect_timeout: timeout, request_timeout: timeout })

        # httpx by default asks for gzip/deflate and decodes the response transparently
        # https://honeyryderchuck.gitlab.io/httpx/wiki/Compression
        unless settings["oai_pmh.try_gzip"]
          client = client.with(headers: { "accept-encoding" => "identity" })
        end

        if settings["oai_pmh.http_persistent"]
          # https://honeyryderchuck.gitlab.io/httpx/wiki/Persistent
          client = client.plugin(:persistent)
        end

        client
      end
    end

    def read_and_parse_response(url)
      http_response = http_client.get(url)

      # httpx returns an HTTPX::ErrorResponse instead of raising on connection errors
      # and timeouts; raise its error, as http.rb would have.
      if http_response.is_a?(HTTPX::ErrorResponse)
        raise http_response.error
      end

      reader = Traject::NokogiriReader.new(http_response.body.to_s, settings)

      reader.each { |d| yield d }

      return reader.clipboard[:resumption_token]
    end

  end
end
