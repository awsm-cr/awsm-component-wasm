require "../../../spec_helper"

private def print(source : String) : String
  Awsm::Component::Text::Printer.print(Awsm::Component::Text::Parser.parse(source))
end

private def encode(source : String) : Bytes
  Awsm::Component::Binary::Encoder.encode(Awsm::Component::Text::Parser.parse(source))
end

describe Awsm::Component::Text::Printer do
  it "writes one definition per line" do
    print(<<-WAT).should eq(<<-TEXT)
      (component
        (import "a:b/c@1.0.0" (external-id "x\\n") (instance $i (export "f" (func (param "x" u32) (result string)))))
        (component $c (type (export "r") (record (field "a" u8) (field "b" (list char))))
        (core module (func (export "\\00") (nop))))
        (export "c" (component $c))
      )
      WAT
      (component
        (type (;0;) (instance
          (type (;0;) (func (param "x" u32) (result string)))
          (export "f" (func (;0;) (type 0)))))
        (import "a:b/c@1.0.0" (external-id "x\\0a") (instance (;0;) (type 0)))
        (component (;0;)
          (type (;0;) (list char))
          (type (;1;) (record (field "a" u8) (field "b" 0)))
          (core module (;0;)
            (type (;0;) (func))
            (func (;0;) (type 0)
              nop)
            (export "\\00" (func 0)))
          (export (;2;) "r" (type 1)))
        (export (;1;) "c" (component 0)))
      TEXT
  end

  it "can write to an IO with another indentation" do
    text = String.build do |io|
      Awsm::Component::Text::Printer.new(io, "\t").print(Awsm::Component::Text::Parser.parse("(component (type u8))"))
    end
    text.should eq("(component\n\t(type (;0;) u8))")
  end

  {
    "types" => <<-WAT,
    (type (variant (case "a") (case "b" u8))) (type (union (case "a" u8))) (type (flags "a" "b")) (type (enum "x"))
    (type (result)) (type (result u8 (error string))) (type (result (error u8))) (type (map string u8)) (type (list u8 4))
    (type (stream)) (type (stream u8)) (type (future)) (type (future string)) (type (tuple u8 u16 u32 u64 s8 s16 s32 s64 f32 f64 bool char))
    (type (func async (param "e" error-context)))
    (type $r (resource (rep i32))) (type (own $r)) (type (borrow $r))
    (type (component (import "r" (type $r (sub resource))) (export "s" (type (eq $r))) (import "v" (value u8)) (import "m" (core module))))
    WAT
    "core types" => <<-WAT,
      (core type $f (func (param i32) (result i64)))
      (core rec (type $a (sub (struct (field (ref null $b))))) (type $b (array (mut i8))))
      (core type (module (type (func)) (alias outer 1 $f (type)) (import "a" "f" (func (type 1))) (import "a" "t" (tag (type 0)))
        (export "m" (memory 1 2)) (export "t" (table 1 funcref)) (export "g" (global (mut i32)))))
      WAT
    "aliases and instances" => <<-WAT,
      (type $t u8)
      (core module $m (memory (export "m") 1))
      (core instance $i (instantiate $m))
      (core instance (export "x" (memory $i "m")))
      (component $c (alias outer 1 $t (type)) (import "t" (type (eq $t))))
      (instance $j (instantiate $c (with "t" (type $t))))
      (instance (export "a" (type $t)) (export "j" (instance $j)))
      WAT
    "values"            => %[(value u8 1) (import "f" (func (param "x" u8))) (start 0 (value 0)) (@custom "a \\"b" "\\00")],
    "canon definitions" => <<-WAT,
      (core module $m (memory (export "m") 1) (table (export "t") 1 funcref) (func (export "f") (param i32 i32 i32 i32) (result i32) unreachable))
      (core instance $i (instantiate $m))
      (alias core export $i "m" (core memory $m)) (alias core export $i "t" (core table $t)) (alias core export $i "f" (core func $f))
      (core type $start (func (param i32)))
      (type $s (stream u8)) (type $fu (future u8)) (type $r (resource (rep i32) (dtor (core func $f))))
      (import "f" (func $h))
      (canon lift (core func $f) string-encoding=latin1+utf16 (memory $m) (realloc (core func $f)) (post-return (core func $f)) (func))
      (canon lift (core func $f) async (callback (core func $f)) (func))
      (canon lower (func $h) string-encoding=utf16 async (core func))
      (core func (canon resource.new $r)) (core func (canon resource.drop $r)) (core func (canon resource.rep $r))
      (core func (canon task.return (result string) string-encoding=utf8 (memory $m))) (core func (canon task.cancel))
      (core func (canon backpressure.inc)) (core func (canon backpressure.dec))
      (core func (canon context.get i32 0)) (core func (canon context.set i32 1))
      (core func (canon subtask.cancel async)) (core func (canon subtask.cancel)) (core func (canon subtask.drop))
      (core func (canon stream.new $s)) (core func (canon stream.read $s async (memory $m))) (core func (canon stream.write $s (memory $m)))
      (core func (canon stream.cancel-read $s async)) (core func (canon stream.cancel-write $s))
      (core func (canon stream.drop-readable $s)) (core func (canon stream.drop-writable $s))
      (core func (canon future.new $fu)) (core func (canon future.read $fu async (memory $m))) (core func (canon future.write $fu (memory $m)))
      (core func (canon future.cancel-read $fu)) (core func (canon future.cancel-write $fu async))
      (core func (canon future.drop-readable $fu)) (core func (canon future.drop-writable $fu))
      (core func (canon error-context.new string-encoding=utf8 (memory $m))) (core func (canon error-context.debug-message (memory $m)))
      (core func (canon error-context.drop))
      (core func (canon waitable-set.new)) (core func (canon waitable-set.wait (memory $m))) (core func (canon waitable-set.poll (memory $m)))
      (core func (canon waitable-set.drop)) (core func (canon waitable.join))
      (core func (canon thread.index)) (core func (canon thread.new-indirect $start (core table $t))) (core func (canon thread.suspend))
      (core func (canon thread.resume-later)) (core func (canon thread.suspend-then-resume)) (core func (canon thread.yield))
      (core func (canon thread.spawn-ref shared $start)) (core func (canon thread.spawn-indirect shared $start (core table $t)))
      (core func (canon thread.available-parallelism shared))
      WAT
  }.each do |what, fields|
    it "writes #{what} that parse as the same component" do
      source = "(component #{fields})"
      text = print(source)
      encode(text).should eq(encode(source))
      print(text).should eq(text)
    end
  end
end
