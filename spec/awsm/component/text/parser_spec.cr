require "../../../spec_helper"

private alias AST = Awsm::Component::AST

private def parse(source : String) : AST::Component
  Awsm::Component::Text::Parser.parse(source)
end

private def encode(source : String) : Bytes
  Awsm::Component::Binary::Encoder.encode(parse(source))
end

# Expects that the first text abbreviates the second.
private def it_expands(what : String, abbreviated : String, full : String, file = __FILE__, line = __LINE__)
  it "expands #{what}", file, line do
    encode("(component #{abbreviated})").should eq(encode("(component #{full})")), file: file, line: line
  end
end

private def it_rejects(what : String, fields : String, message : String, error = Awsm::Text::ParserError, file = __FILE__, line = __LINE__)
  it "rejects #{what}", file, line do
    expect_raises(error, message, file: file, line: line) { parse("(component #{fields})") }
  end
end

# Seconds of the processor that the block takes.
private def effort(& : ->) : Float64
  before = Process.times.utime
  yield
  Process.times.utime - before
end

describe Awsm::Component::Text::Parser do
  it "produces the binary format that Binary.md describes" do
    encode(%[(component (import "f" (func (param "x" u32))) (export "g" (func 0)))]).should eq(
      "\0asm\r\0\1\0".to_slice +
      Bytes[7, 8, 1, 0x40, 1, 1, 0x78, 0x79, 1, 0] +
      Bytes[10, 6, 1, 0, 1, 0x66, 1, 0] +
      Bytes[11, 7, 1, 0, 1, 0x67, 1, 0, 0]
    )
  end

  it "reads the binary form of a component" do
    parse(%[(component $c binary "\\00asm" "\\0d\\00\\01\\00")]).definitions.should be_empty
  end

  it "reads a component within a larger text" do
    tokens = Awsm::Text::TokenStream.new(%[(component $x (type string)) next])
    tokens.open("component")
    Awsm::Component::Text::Parser.parse(tokens).definitions.size.should eq(1)
    tokens.close
    tokens.keyword.should eq("next")
  end

  it "ignores comments and unknown annotations" do
    encode("(component (@name \"x\") (; a ;) ;; b\n (@what (is) this))").should eq(encode("(component)"))
  end

  it "keeps custom sections" do
    parse(%[(component (@custom "a" "b" "c"))]).definitions.first.should eq(AST::CustomSection.new("a", "bc".to_slice))
  end

  describe "abbreviations" do
    it_expands "inline types of imports", %[(import "f" (func (result string)))], %[(type (func (result string))) (import "f" (func (type 0)))]
    it_expands "types within types", "(type (list (tuple u8 (option char))))",
      "(type (option char)) (type (tuple u8 0)) (type (list 1))"
    it_expands "inline exports",
      %[(type $t (export "t") (export "u") u32) (component $c (export "c"))],
      %[(type u32) (component) (export "t" (type 0)) (export "u" (type 0)) (export "c" (component 0))]
    it_expands "inline imports", %[(func $f (import "f") (param "x" u8)) (export "g" (func $f))],
      %[(type (func (param "x" u8))) (import "f" (func (type 0))) (export "g" (func 0))]
    it_expands "inline aliases of exports",
      %[(import "i" (instance $i (export "j" (instance (export "f" (func)))))) (export "f" (func $i "j" "f"))],
      %[(type (instance (type (instance (type (func)) (export "f" (func (type 0))))) (export "j" (instance (type 0)))))
        (import "i" (instance (type 0))) (alias export 0 "j" (instance)) (alias export 1 "f" (func)) (export "f" (func 0))]
    it_expands "implicit outer aliases",
      "(type $t string) (component (component (type (list $t))))",
      "(type string) (component (component (alias outer 2 0 (type)) (type (list 0))))"
    it_expands "outer aliases by name", "(component $c (core module $m) (component (alias outer $c $m (core module))))",
      "(component (core module) (component (alias outer 1 0 (core module))))"
    it_expands "inline lifted functions",
      %[(core module $m (func (export "f"))) (core instance $i (instantiate $m)) (func (export "f") (canon lift (core func $i "f")))],
      %[(core module (func (export "f"))) (core instance (instantiate 0)) (type (func)) (alias core export 0 "f" (core func))
        (canon lift (core func 0) (func (type 0))) (export "f" (func 0))]
    it_expands "inline core functions", "(core func (canon task.cancel))", "(canon task.cancel (core func))"
    it_expands "inline function aliases",
      %[(import "i" (instance $i (export "f" (func)))) (func $f (alias export $i "f")) (export "f" (func $f))],
      %[(import "i" (instance (export "f" (func)))) (alias export 0 "f" (func)) (export "f" (func 0))]
    it_expands "inline instances as arguments",
      %[(core module $m (import "a" "f" (func))) (core func $f (canon task.cancel)) (core instance (instantiate $m (with "a" (instance (export "f" (func $f))))))],
      %[(core module (import "a" "f" (func))) (canon task.cancel (core func)) (core instance (export "f" (func 0)))
        (core instance (instantiate 0 (with "a" (instance 0))))]
  end

  it "keeps the attributes of names" do
    import = parse(%[(component (import "a:b/c@1.2.3" (version-suffix ".3") (external-id "x") (instance)))]).imports.first
    import.name.version_suffix.should eq(".3")
    import.name.external_id.should eq("x")
    parse(%[(component (import "x" (implements "a:b/c") (instance)))]).imports.first.name.implements.should eq("a:b/c")
  end

  {
    "bool true"                                            => Bytes[1],
    "u8 255"                                               => Bytes[255],
    "s8 -1"                                                => Bytes[0xff],
    "s16 -129"                                             => Bytes[0xff, 0x7e],
    "u16 0x80"                                             => Bytes[0x80, 1],
    "s32 -1"                                               => Bytes[0x7f],
    "u32 1_000"                                            => Bytes[0xe8, 7],
    "s64 -9223372036854775808"                             => Bytes[0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x7f],
    "u64 18446744073709551615"                             => Bytes[0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 1],
    "f32 1"                                                => Bytes[0, 0, 0x80, 0x3f],
    "f64 nan"                                              => Bytes[0, 0, 0, 0, 0, 0, 0xf8, 0x7f],
    "char 'x'"                                             => Bytes[0x78],
    %[string "hé"]                                         => Bytes[3, 0x68, 0xc3, 0xa9],
    "(list u8) (list 1 2)"                                 => Bytes[2, 1, 2],
    "(list u8 2) (list 1 2)"                               => Bytes[1, 2],
    "(tuple u8 bool) (tuple 7 false)"                      => Bytes[7, 0],
    %[(record (field "a" u8) (field "b" u8)) (record 1 2)] => Bytes[1, 2],
    %[(variant (case "a") (case "b" u8)) (variant "b" 4)]  => Bytes[1, 4],
    %[(variant (case "a") (case "b" u8)) (variant "a")]    => Bytes[0],
    %[(enum "a" "b") (enum "b")]                           => Bytes[1],
    %[(flags "a" "b" "c") (flags "a" "c")]                 => Bytes[5],
    "(option u8) none"                                     => Bytes[0],
    "(option u8) (some 3)"                                 => Bytes[1, 3],
    "(result u8 (error string)) (ok 3)"                    => Bytes[0, 3],
    %[(result u8 (error string)) (error "x")]              => Bytes[1, 1, 0x78],
    "(result) ok"                                          => Bytes[0],
    "(result) error"                                       => Bytes[1],
    %[u32 (binary "\\80" "\\01")]                          => Bytes[0x80, 1],
  }.each do |text, bytes|
    it "encodes the constant #{text}" do
      value = parse("(component (value #{text}))").definitions.last.as(AST::ValueDef)
      value.encoded.should eq(bytes)
    end
  end

  it "reads value imports, exports and start functions" do
    component = parse(<<-WAT)
      (component
        (import "v" (value $v string))
        (import "f" (func $f (param "x" string) (result string)))
        (start $f (value $v) (result (value $r)))
        (export "r" (value $r)))
      WAT
    component.definitions.compact_map(&.as?(AST::Start)).should eq([AST::Start.new(0_u32, [0_u32], 1_u32)])
    component.exports.first.target.should eq(AST::SortIndex.new(AST::Sort::Value, 1_u32))
  end

  context "with errors" do
    it_rejects "constants out of range", "(value u8 256)", "does not fit", Awsm::Error::ValidationError
    it_rejects "constants below zero", "(value u8 -1)", "does not fit", Awsm::Error::ValidationError
    it_rejects "too large negative constants", "(value s8 -129)", "does not fit", Awsm::Error::ValidationError
    it_rejects "too large positive constants", "(value s8 128)", "does not fit", Awsm::Error::ValidationError
    it_rejects "constants of another type", "(value (list u8 1) (list 1 2))", "expected a constant of type", Awsm::Error::ValidationError
    it_rejects "unknown labels", %[(value (enum "a") (enum "b"))], "unknown label `b`", Awsm::Error::ValidationError
    it_rejects "NaN payloads", "(value f32 nan:0x1)", "only `nan`"
    it_rejects "constants without a type for it", "(value (result) (ok 1))", "expected a constant of type", Awsm::Error::ValidationError
    it_rejects "long characters", %[(value char "ab")], "expected a character"
    it_rejects "unknown names", "(export \"a\" (func $f))", "$f"
    it_rejects "names used before their definition", "(export \"a\" (type $t)) (type $t u8)", "$t", Awsm::Error::ValidationError
    it_rejects "duplicate names", "(type $t u8) (type $t u8)", "$t"
    it_rejects "implicit aliases of functions", %[(import "x" (func $x)) (component (export "x" (func $x)))], "$x"
    it_rejects "unknown definitions", "(what)", "unexpected token"
    it_rejects "unknown built-ins", "(core func (canon task.what))", "unexpected token"
    it_rejects "repeated options", %[(core func (canon error-context.new string-encoding=utf8 string-encoding=utf8))], "conflicting canonical options", Awsm::Error::ValidationError
    it_rejects "repeated async", %[(type (stream)) (core func (canon stream.read 0 async async))], "more than once", Awsm::Error::ValidationError
    it_rejects "repeated memory", %[(type (stream)) (core func (canon stream.read 0 (memory (core memory 0)) (memory (core memory 0))))], "more than once", Awsm::Error::ValidationError
    it_rejects "repeated attributes", %[(import "a" (external-id "x") (external-id "y") (func))], ""
    it_rejects "invalid UTF-8", %[(import "\\ff" (func))], "malformed UTF-8"

    it "says where the problem is" do
      expect_raises(Awsm::Text::ParserError, "app.wat:2:4") do
        Awsm::Component::Text::Parser.parse("(component\n  (what))", "app.wat")
      end
    end

    it "rejects text after the component" do
      expect_raises(Awsm::Text::ParserError, "unexpected token") { parse("(component) (component)") }
    end

    it "rejects every truncated text" do
      source = %[(component (type $t (record (field "a" u8))) (import "f" (func $f (param "x" $t))) (core module (func)) (value string "x"))]
      (0...source.size).each { |size| expect_raises(Awsm::Error::Base) { parse(source[0, size]) } }
    end

    it "bounds the nesting of inline types" do
      expect_raises(Awsm::Error::Base, "nest") { parse("(component (type " + "(list " * 100_000) }
    end

    {"(component ", "(type (component ", "(type (component (type (instance "}.each do |opening|
      it "bounds the nesting of #{opening}" do
        expect_raises(Awsm::Error::Base, "nest") { parse("(component " + opening * 100_000) }
      end
    end
  end
end

describe "Keywords of the component text format" do
  it "tells them from identifiers and strings with the same text" do
    {
      %[(component ($type (func)))],
      %[(component (type ($func)))],
      %[(component (import "i" ("func")))],
      %[(component (import "i" (instance $i (export "f" (func)))) (alias $export $i "f" (func)))],
      %[(component (core $module))],
      %[(component (import "a" ($version-suffix "1") (func)))],
    }.each do |source|
      expect_raises(Awsm::Text::ParserError) { Awsm::Component::Text::Parser.parse(source) }
    end
  end

  it "takes time in proportion to the number of labels" do
    labels = Array.new(20_000) { |index| "l#{index}" }
    text = String.build do |text|
      text << "(component (type (enum " << labels.map(&.inspect).join(' ') << ")) (type (variant"
      labels.each { |label| text << %[ (case "#{label}")] }
      text << ")) (type (list 0)) (type (list 1)) (value 2 (list"
      labels.each { |label| text << %[(enum "#{label}")] }
      text << ")) (value 3 (list"
      labels.each { |label| text << %[(variant "#{label}")] }
      text << ")))"
    end
    effort { parse(text) }.should be < 5
  end
end
