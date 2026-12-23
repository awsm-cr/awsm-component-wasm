# awsm-component-wasm

[![CI](https://github.com/awsm-cr/awsm-component-wasm/actions/workflows/ci.yml/badge.svg)](https://github.com/awsm-cr/awsm-component-wasm/actions/workflows/ci.yml)

WebAssembly Component Model binary format reader, writer, decoder, and encoder for Crystal.

Part of the [`awsm-cr`](https://github.com/awsm-cr) ecosystem.

## Installation

```yaml
dependencies:
  awsm-component-wasm:
    github: awsm-cr/awsm-component-wasm
```

## Usage

```crystal
require "awsm-component-wasm"

bytes = File.read("component.wasm").to_slice
component = Awsm::Component::Binary::Parser.new(bytes).parse
encoded = Awsm::Component::Binary::Encoder.encode(component)
```

## License

MIT — see [LICENSE](LICENSE).
