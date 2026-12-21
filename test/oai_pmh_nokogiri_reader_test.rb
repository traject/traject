require 'test_helper'
require 'traject/oai_pmh_nokogiri_reader'

describe "Traject::OaiPmhNokogiriReader" do

  it "smoke test" do
    @reader = Traject::OaiPmhNokogiriReader.new(nil,
      "oai_pmh.start_url" => "http://example.com/oai?verb=ListRecords&metadataPrefix=oai_dc"
    )

    fetched = @reader.to_a

    assert_length 2, fetched
  end

  describe "closing http client" do
    # httpx keeps persistent sessions in a store on each thread that used them, until closed
    def sessions_held_by_thread
      Thread.current.thread_variable_get(:httpx_persistent_selector_store)&.size.to_i
    end

    before do
      @original_count = sessions_held_by_thread
      @reader = Traject::OaiPmhNokogiriReader.new(nil,
        "oai_pmh.start_url" => "http://example.com/oai?verb=ListRecords&metadataPrefix=oai_dc"
      )
    end

    it "closes when done, and can be read again" do
      2.times do
        assert_length 2, @reader.to_a
        assert_equal @original_count, sessions_held_by_thread
      end
    end

    it "closes when caller stops early" do
      @reader.first
      assert_equal @original_count, sessions_held_by_thread
    end

    it "closes on error" do
      assert_raises(RuntimeError) do
        @reader.each { raise "expected" }
      end
      assert_equal @original_count, sessions_held_by_thread
    end
  end

  before do
    stub_request(:get, "http://example.com/oai?metadataPrefix=oai_dc&verb=ListRecords").
      to_return(status: 200, body: File.read(support_file_path("oai-pmh-one-record-first.xml")))

    stub_request(:get, "http://example.com/oai?resumptionToken=dummy_resumption&verb=ListRecords").
      to_return(status: 200, body: File.read(support_file_path("oai-pmh-one-record-2.xml")))
  end
end
