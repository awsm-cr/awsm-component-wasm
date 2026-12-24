# awsm-component-wasm

> [!WARNING]
> **Experimental.** It does **not** yet handle real Component Model binaries or run components end to end. It is being rebuilt against the official test corpus.

[![CI](https://github.com/awsm-cr/awsm-component-wasm/actions/workflows/ci.yml/badge.svg)](https://github.com/awsm-cr/awsm-component-wasm/actions/workflows/ci.yml)

Parsers, encoder and printer for the binary and text formats of the **WebAssembly Component Model** in pure Crystal.

```yaml
dependencies:
  awsm-component-wasm:
    github: awsm-cr/awsm-component-wasm
```

## Usage

```crystal
require "awsm-component-wasm"

component = Awsm::Component::Binary::Parser.parse(File.read("app.wasm").to_slice)
component.imports.map(&.name.name) # => ["wasi:cli/stdout@0.2.0", ...]

File.write("copy.wasm", Awsm::Component::Binary::Encoder.encode(component))

Awsm::Component::Binary::ComponentNames.of(component).try(&.name) # => "app"
```

The parser accepts what [Binary.md](https://github.com/WebAssembly/component-model/blob/5a1a972d35f3583bc818577cf787ecf21f8bc0a2/design/mvp/Binary.md) describes, including the emoji-gated parts, and raises `Awsm::Error::ParseError` for anything else. Whether a well-formed component is valid is for [`awsm-component-validator`](https://github.com/awsm-cr/awsm-component-validator) to say. Core modules inside a component are kept byte for byte.

### Text format

```crystal
component = Awsm::Component::Text::Parser.parse(%[(component (import "f" (func $f)) (export "g" (func $f)))])

puts Awsm::Component::Text::Printer.print(component)
# (component
#   (type (;0;) (func))
#   (import "f" (func (;0;) (type 0)))
#   (export (;1;) "g" (func 0)))
```

The parser reads what [Text.md](https://github.com/WebAssembly/component-model/blob/5a1a972d35f3583bc818577cf787ecf21f8bc0a2/design/mvp/Text.md) describes, with core modules handled by [`awsm-wat`](https://github.com/awsm-cr/awsm-wat). Malformed text raises `Awsm::Text::ParserError`, with the position. Names are resolved and dropped. Abbreviations become the definitions that they stand for, so the printer writes them out.

Constants of value definitions can only be written as `(binary "...")` if their type comes from an import or alias of another instance. Older spellings such as `float32` or `(memory (memory 0))` are not accepted.

Both formats are tested against the official test suite by the conformance gate of [`awsm-component-runtime`](https://github.com/awsm-cr/awsm-component-runtime/tree/main/conformance), which also compares with `wasm-tools`.

## Development

```bash
crystal spec
crystal spec -Dmt
crystal tool format --check
```

## License

MIT, see [LICENSE](LICENSE).
