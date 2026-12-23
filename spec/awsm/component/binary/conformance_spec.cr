require "../../../spec_helper"

describe "Component Model Binary Format Conformance" do
  it "rejects invalid component magic, version, and core module layer" do
    # Bad magic
    expect_raises(Awsm::Error::InvalidMagic) do
      Awsm::Component::Binary::Parser.new(Bytes[0x00, 0x00, 0x00, 0x00, 0x0d, 0x00, 0x01, 0x00]).parse
    end

    # Core module preamble (version=1, layer=0) rejected by component parser
    expect_raises(Exception) do
      Awsm::Component::Binary::Parser.new(Bytes[0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]).parse
    end
  end

  it "roundtrips an empty component binary" do
    # Valid component preamble: \0asm + version 0x0d (u16 LE) + layer 0x01 (u16 LE)
    comp = Awsm::Component::ComponentAST::Component.new
    encoded = Awsm::Component::Binary::Encoder.encode(comp)
    decoded = Awsm::Component::Binary::Parser.new(encoded).parse
    decoded.core_modules.should be_empty
    decoded.exports.should be_empty
  end
end
