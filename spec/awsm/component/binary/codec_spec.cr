require "../../../spec_helper"

private alias AST = Awsm::Component::AST
private alias Binary = Awsm::Component::Binary
private alias Core = Awsm::Types::ValueType

private EMPTY_MODULE = Bytes[0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00]

private def component(*definitions) : AST::Component
  definitions.reduce(AST::Component.new) { |component, definition| component << definition }
end

private def options
  AST::CanonOptions.new(string_encoding: :latin1_utf16, memory: 0_u32, realloc: 1_u32, post_return: 2_u32, async: true, callback: 3_u32)
end

private def bytes(sections : String) : Bytes
  io = IO::Memory.new
  io.write(Binary::PREAMBLE)
  io.write(sections.delete(' ').hexbytes)
  io.to_slice
end

private def leb(io : IO, value : Int32) : Nil
  while value > 0x7f
    io.write_byte((value & 0x7f | 0x80).to_u8)
    value >>= 7
  end
  io.write_byte(value.to_u8)
end

private EXAMPLES = {
  "a custom section"  => component(AST::CustomSection.new("note", Bytes[1, 2])),
  "nested components" => component(component(component(AST::CustomSection.new("deep", Bytes.empty)))),
  "core instances"    => component(
    AST::CoreInstantiate.new(0_u32, [AST::CoreInstantiateArg.new("a", 1_u32)]),
    AST::CoreInlineInstance.new([AST::CoreInlineExport.new("b", AST::CoreSortIndex.new(:tag, 200_u32))])),
  "instances" => component(
    AST::Instantiate.new(0_u32, [AST::InstantiateArg.new("a", AST::SortIndex.new(AST::Sort::Type, 1_u32))]),
    AST::InlineInstance.new([AST::InlineExport.new(AST::ExternName.new("b"), AST::SortIndex.new(AST::CoreSort::Module, 2_u32))])),
  "aliases" => component(
    AST::ExportAlias.new(AST::Sort::Func, 1_u32, "f"),
    AST::CoreExportAlias.new(AST::CoreSort::Memory, 2_u32, "m"),
    AST::OuterAlias.new(AST::CoreSort::Type, 1_u32, 3_u32)),
  "value types" => component(*{
    AST::Primitive::ErrorContext,
    AST::RecordDef.new([AST::Field.new("a", AST::Primitive::U8), AST::Field.new("b", 7_u32)]),
    AST::VariantDef.new([AST::Case.new("a", nil), AST::Case.new("b", AST::Primitive::Char)]),
    AST::ListDef.new(AST::Primitive::F32),
    AST::ListDef.new(AST::Primitive::F64, 300_u32),
    AST::TupleDef.new([AST::Primitive::S64] of AST::ValType),
    AST::FlagsDef.new(["a", "b"]),
    AST::EnumDef.new(["a"]),
    AST::OptionDef.new(100_u32),
    AST::ResultDef.new(nil, AST::Primitive::String),
    AST::OwnDef.new(1_u32),
    AST::BorrowDef.new(1_u32),
    AST::StreamDef.new(nil),
    AST::FutureDef.new(AST::Primitive::Bool),
    AST::MapDef.new(AST::Primitive::String, 2_u32),
  }.map { |type| AST::TypeDef.new(type) }),
  "function and resource types" => component(
    AST::TypeDef.new(AST::FuncTypeDef.new([AST::Field.new("a", AST::Primitive::U8)], nil, true)),
    AST::TypeDef.new(AST::FuncTypeDef.new([] of AST::Field, 3_u32)),
    AST::TypeDef.new(AST::ResourceTypeDef.new(Core::I32, 4_u32))),
  "canonical definitions" => component(
    AST::CanonLift.new(1_u32, options, 2_u32),
    AST::CanonLower.new(1_u32, AST::CanonOptions.new),
    AST::CanonTaskReturn.new(AST::Primitive::U8, options),
    AST::CanonSimple.new(:waitable_join),
    AST::CanonThread.new(:yield_then_promote),
    AST::CanonTyped.new(:future_forward, 1_u32),
    AST::CanonCopy.new(:stream_write, 1_u32, options),
    AST::CanonCancel.new(:future_cancel_read, 1_u32, true),
    AST::CanonErrorContext.new(:debug_message, options),
    AST::CanonWaitableSet.new(:poll, 1_u32),
    AST::CanonSubtaskCancel.new(true),
    AST::CanonContext.new(true, Core::I64, 1_u32),
    AST::CanonThreadNewIndirect.new(1_u32, 2_u32)),
  "imports and exports" => component(
    AST::Import.new(AST::ExternName.new("a:b/c@0.2", version_suffix: ".1"), AST::InstanceExtern.new(0_u32)),
    AST::Import.new(AST::ExternName.new("r"), AST::TypeExtern.new(AST::TypeBound.new(nil))),
    AST::Import.new(AST::ExternName.new("i", implements: "a:b/c"), AST::InstanceExtern.new(0_u32)),
    AST::Export.new(AST::ExternName.new("f", external_id: "x"), AST::SortIndex.new(AST::Sort::Func, 1_u32), AST::FuncExtern.new(2_u32)),
    AST::Export.new(AST::ExternName.new("t"), AST::SortIndex.new(AST::Sort::Type, 1_u32), nil)),
  "values and a start function" => component(
    AST::ValueDef.new(AST::Primitive::U8, Bytes[5]),
    AST::Start.new(0_u32, [0_u32, 1_u32], 2_u32)),
}

describe Awsm::Component::Binary do
  EXAMPLES.each do |description, component|
    it "round-trips #{description}" do
      encoded = Binary::Encoder.encode(component)
      parsed = Binary::Parser.parse(IO::Memory.new(encoded))
      parsed.definitions.size.should eq component.definitions.size
      parsed.definitions.zip(component.definitions) { |actual, expected| actual.should eq expected unless expected.is_a?(AST::Component) }
      Binary::Encoder.encode(parsed).should eq encoded
    end
  end

  it "keeps the bytes of core modules" do
    parsed = Binary::Parser.parse(Binary::Encoder.encode(component(AST::CoreModule.new(EMPTY_MODULE, Awsm::Binary::Parser.parse(EMPTY_MODULE)))))
    parsed.definitions[0].as(AST::CoreModule).bytes.should eq EMPTY_MODULE
  end

  it "tells components from core modules" do
    Binary.component?(Binary::PREAMBLE).should be_true
    Binary.component?(EMPTY_MODULE).should be_false
    Binary.component?(Bytes[0]).should be_false
  end

  {
    "a truncated section"        => "0705 01",
    "trailing data"              => "0702 00 00",
    "an unknown section"         => "0d00",
    "an oversized vector"        => "0706 01 72 ffffffff",
    "an overlong number"         => "0706 01 70 808080808000",
    "an unknown type"            => "0702 01 3f",
    "invalid UTF-8"              => "0705 01 6e 01 01 ff",
    "an unknown canon"           => "0802 01 ff",
    "a huge number of instances" => "0505 ffffffff0f",
  }.each do |description, sections|
    it "rejects #{description}" do
      expect_raises(Awsm::Error::ParseError) { Binary::Parser.parse(bytes(sections)) }
    end
  end

  it "rejects other binaries and components nested too deeply" do
    expect_raises(Awsm::Error::ParseError) { Binary::Parser.parse(EMPTY_MODULE) }
    expect_raises(Awsm::Error::ParseError) { Binary::Parser.parse(Bytes.empty) }
    nested = (0..Binary::Parser::MAX_DEPTH).reduce(AST::Component.new) { |inner, _| component(inner) }
    encoded = Binary::Encoder.encode(nested)
    expect_raises(Awsm::Error::ParseError, "nested too deeply") { Binary::Parser.parse(encoded) }
  end

  it "never raises anything but its own errors for damaged input" do
    random = Random.new(1)
    EXAMPLES.each_value do |component|
      encoded = Binary::Encoder.encode(component)
      200.times do
        damaged = encoded.dup
        damaged[random.rand(8...damaged.size)] = random.rand(UInt8) if damaged.size > 8
        begin
          Binary::Parser.parse(damaged[0, random.rand(8..damaged.size)])
        rescue Awsm::Error::Base
        end
      end
    end
  end

  it "makes no room for elements that a nested sequence only claims to have" do
    content = Bytes.new(100_000)
    90.times do |depth|
      io = IO::Memory.new
      io.write_byte(0x41)
      leb(io, content.size)
      io.write_byte(1) unless depth == 0
      io.write(content)
      content = io.to_slice
    end
    io = IO::Memory.new
    io.write(Binary::PREAMBLE)
    io.write_byte(7)
    leb(io, content.size + 1)
    io.write_byte(1)
    io.write(content)
    before = GC.stats.total_bytes
    expect_raises(Awsm::Error::Base) { Binary::Parser.parse(io.to_slice) }
    (GC.stats.total_bytes - before).should be < 20_000_000
  end
end
