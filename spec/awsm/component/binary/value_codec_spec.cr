require "../../../spec_helper"

private alias AST = Awsm::Component::AST
private alias T = Awsm::Component::Types
private alias Binary = Awsm::Component::Binary

private def list(*items) : AST::LiteralList
  values = [] of AST::Literal
  items.each { |item| values << item }
  AST::LiteralList.new(values)
end

private def round_trip(type : T::ValueType, value : AST::Literal, encoded : Bytes)
  Binary::ValueEncoder.encode(value, type).should eq encoded
  Binary::ValueEncoder.encode(Binary::ValueDecoder.decode(encoded, type), type).should eq encoded
end

describe "constants in value definitions" do
  it "round-trip" do
    round_trip(T::BOOL, true, Bytes[1])
    round_trip(T::S8, -1_i8, Bytes[0xff])
    round_trip(T::U16, 300_u16, Bytes[0xac, 0x02])
    round_trip(T::S32, -2, Bytes[0x7e])
    round_trip(T::S64, Int64::MIN, Bytes[0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x7f])
    round_trip(T::U64, 5_u64, Bytes[5])
    round_trip(T::F32, 1_f32, Bytes[0, 0, 0x80, 0x3f])
    round_trip(T::F64, Float64::NAN, Bytes[0, 0, 0, 0, 0, 0, 0xf8, 0x7f])
    round_trip(T::CHAR, 'é', Bytes[0xc3, 0xa9])
    round_trip(T::STRING, "ab", Bytes[2, 0x61, 0x62])
    round_trip(T::ListType.new(T::U8), list(7_u8, 8_u8), Bytes[2, 7, 8])
    round_trip(T::ListType.new(T::U8, 2_u32), list(7_u8, 8_u8), Bytes[7, 8])
    round_trip(T::MapType.new(T::U8, T::BOOL), list(list(7_u8, false)), Bytes[1, 7, 0])
    round_trip(T::TupleType.new([T::U8, T::BOOL] of T::ValueType), list(7_u8, false), Bytes[7, 0])
    round_trip(T::RecordType.new([T::Field.new("a", T::U8)]), list(7_u8), Bytes[7])
    round_trip(T::OptionType.new(T::U8), AST::LiteralCase.new(1_u32, 7_u8), Bytes[1, 7])
    round_trip(T::ResultType.new(nil, T::U8), AST::LiteralCase.new(0_u32, nil), Bytes[0])
    round_trip(T::VariantType.new([T::Case.new("a", T::U8)]), AST::LiteralCase.new(0_u32, 7_u8), Bytes[0, 7])
    round_trip(T::UnionType.new([T::Field.new("a", T::U8)]), AST::LiteralCase.new(0_u32, 7_u8), Bytes[0, 7])
    round_trip(T::EnumType.new(["a", "b"]), AST::LiteralCase.new(1_u32, nil), Bytes[1])
    round_trip(T::FlagsType.new(Array.new(9) { |i| "f#{i}" }), AST::LiteralFlags.new(0x101_u32), Bytes[1, 1])
  end

  it "are rejected if malformed" do
    { {T::BOOL, Bytes[2]}, {T::U8, Bytes[1, 2]}, {T::U8, Bytes.empty}, {T::EnumType.new(["a"]), Bytes[1]},
     {T::FlagsType.new(["a"]), Bytes[2]}, {T::F32, Bytes[1, 0, 0xc0, 0x7f]}, {T::CHAR, Bytes[0xff]} }.each do |type, encoded|
      expect_raises(Awsm::Error::ParseError) { Binary::ValueDecoder.decode(encoded, type) }
    end
    expect_raises(Awsm::Error::ValidationError) { Binary::ValueDecoder.decode(Bytes[0], T::ERROR_CONTEXT) }
    expect_raises(Awsm::Error::ValidationError) { Binary::ValueEncoder.encode(list(1_u8), T::U8) }
  end
end
